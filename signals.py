"""A bounded, read-only monitor of local rollout headers.

Only known event categories, timestamps, and counts can leave this module.
Text payloads and tool arguments are not deserialized or retained. A missing
or unsupported log provides no signal. All I/O is relative to an open root
directory on systems supporting no-follow descriptor-relative access.
"""
from __future__ import annotations

from contextlib import ExitStack, contextmanager
from datetime import datetime
from itertools import islice
import os
from pathlib import Path
import re
import stat
import threading
import time

ROOT = Path.home() / ".codex" / "sessions"
_MAX_FILES = 64
_MAX_KEYS = 512
_MAX_AGE = 7 * 86400
_SILENCE = 600
_HOT = 1800
_TAIL = 4 * 1024 * 1024
_COLD_TAIL = 512 * 1024
_LOOKBACK = 32 * 1024 * 1024
_CHUNK = 1024 * 1024
_HEAD = 768
_LOCK = threading.Lock()
_CACHE = {}

_UUID = r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}"
_NAME = re.compile(
    r"rollout-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}-[0-9]{2}-[0-9]{2}-("
    + _UUID + r")(?:_" + _UUID + r")?\.jsonl"
)
_HEADER = re.compile(
    rb'^\{\s*"timestamp"\s*:\s*"([0-9T.:Z+-]{16,40})"\s*,\s*'
    rb'(?:"ordinal"\s*:\s*\d+\s*,\s*)?"type"\s*:\s*"event_msg"\s*,\s*'
    rb'"payload"\s*:\s*\{\s*"type"\s*:\s*"([a-z_]{1,60})"'
)
_ITEM = re.compile(rb'"item"\s*:\s*\{\s*"type"\s*:\s*"([A-Za-z]{1,60})"')
_TURN = re.compile(rb'"turn_id"\s*:\s*"([a-f0-9-]{1,64})"')
_OWNER = re.compile(rb'"thread_id"\s*:\s*"([^"]{1,64})"')
_CHILD = re.compile(rb'"(?:subagent"\s*:|turn_trigger"\s*:\s*"guardian_review")')
_START_TIME = re.compile(rb'"started_at"\s*:\s*(\d{10}|\d{13})\b')

_BOUNDARIES = {b"task_started": "start", b"task_complete": "end", b"turn_aborted": "abort"}
_ACTIONS = {
    b"CommandExecution": "command", b"FileChange": "edit", b"WebSearch": "search",
    b"ImageGeneration": "image", b"ImageView": "image", b"McpToolCall": "tool",
    b"CollabAgentToolCall": "agent", b"AgentMessage": "agent",
}
_REQUESTS = {
    b"request_user_input", b"exec_approval_request", b"apply_patch_approval_request",
    b"request_permissions", b"elicitation_request", b"approval_request",
}
_ANSWERS = {
    b"request_user_input_response", b"user_input_received", b"exec_approval_response",
    b"apply_patch_approval_response", b"request_permissions_response",
    b"elicitation_response", b"approval_resolved", b"approval_granted", b"approval_denied",
}
_PROMPTS = {b"RequestUserInput", b"RequestPermissions", b"ExecApprovalRequest",
            b"ApplyPatchApprovalRequest", b"ElicitationRequest"}


def _parts(key, filename, root):
    """Validate the lexical shape before touching any candidate file."""
    if not isinstance(key, str) or not re.fullmatch(_UUID, key):
        return None
    try:
        path = Path(filename)
        parts = path.relative_to(root).parts if path.is_absolute() else path.parts
    except (ValueError, TypeError, OSError):
        return None
    if len(parts) != 4 or not re.fullmatch(r"[0-9]{4}/[0-9]{2}/[0-9]{2}", "/".join(parts[:3])):
        return None
    name = _NAME.fullmatch(parts[-1])
    return parts if name and name[1] == key else None


@contextmanager
def _directory(root, parts):
    """Reject symlinks at every step below the caller-provided root."""
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    with ExitStack() as stack:
        directory = os.open(root, flags)
        stack.callback(os.close, directory)
        for part in parts[:-1]:
            directory = os.open(part, flags, dir_fd=directory)
            stack.callback(os.close, directory)
        yield directory


def _regular(info):
    return stat.S_ISREG(info.st_mode) and info.st_nlink == 1


def _files(keys, paths, root, now):
    found = {}
    for key in islice(keys, _MAX_KEYS):
        if not isinstance(key, str) or key in found:
            continue
        parts = _parts(key, paths.get(key), root)
        if not parts:
            continue
        try:
            with _directory(root, parts) as directory:
                info = os.stat(parts[-1], dir_fd=directory, follow_symlinks=False)
            if _regular(info) and 0 < info.st_size and now - info.st_mtime < _MAX_AGE:
                found[key] = (parts, info)
        except OSError:
            continue
    return sorted(found.items(), key=lambda pair: pair[1][1].st_mtime_ns, reverse=True)[:_MAX_FILES]


@contextmanager
def _open(root, parts, expected):
    with _directory(root, parts) as directory:
        flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
        with os.fdopen(os.open(parts[-1], flags, dir_fd=directory), "rb") as file:
            info = os.fstat(file.fileno())
            if not _regular(info) or not os.path.samestat(info, expected):
                raise OSError("File changed during read")
            yield file


def timestamp_seconds(value):
    # Python 3.9 accepts only three or six fractional digits. Pulse tracks seconds.
    stamp = re.sub(r"(?<=:\d\d)\.\d{1,9}(?=Z$|[+-]\d\d:\d\d$|$)", "", value)
    return int(datetime.fromisoformat(stamp.replace("Z", "+00:00")).timestamp())


def _event(head, owner, boundaries_only=False):
    """Return internal metadata only. All display labels are constants."""
    match = _HEADER.match(head)
    if not match:
        return None
    timestamp, kind = match.groups()
    label = _BOUNDARIES.get(kind)
    if not label:
        if boundaries_only:
            return None
        if kind in _REQUESTS:
            label = "request"
        elif kind in _ANSWERS:
            label = "answer"
        elif kind in (b"item_started", b"item_completed"):
            item = _ITEM.search(head)
            if not item:
                return None
            if item[1] in _PROMPTS:
                label = "request" if kind == b"item_started" else "answer"
            elif kind == b"item_completed":
                label = _ACTIONS.get(item[1])
        elif kind == b"agent_message":
            label = "agent"
    if not label:
        return None
    fields = head.partition(b'"last_agent_message"')[0].partition(b'"item"')[0]
    thread = _OWNER.search(fields)
    if (thread and thread[1] != owner) or _CHILD.search(fields):
        return None
    try:
        ts = timestamp_seconds(timestamp.decode())
    except (ValueError, OverflowError, OSError):
        return None
    turn = _TURN.search(fields)
    start = _START_TIME.search(fields) if label in ("end", "abort") else None
    started = int(start[1][:10]) if start else None
    return ts, turn[1] if turn else None, label, started if started and started <= ts else None


@contextmanager
def indexed_log(root, key, filename):
    """Apply the same path and ownership checks to random-access turn headers."""
    parts = _parts(key, filename, root)
    if not parts or not hasattr(os, "O_NOFOLLOW") or not hasattr(os, "O_DIRECTORY"):
        yield None
        return
    with _directory(root, parts) as directory:
        info = os.stat(parts[-1], dir_fd=directory, follow_symlinks=False)
    if not _regular(info):
        yield None
        return
    with _open(root, parts, info) as file:
        meta = file.readline(4096)
        yield None if b'"session_meta"' in meta[:160] and _CHILD.search(meta) else file


_TRIGGER = re.compile(rb'"turn_trigger"\s*:\s*"(composer|automation_heartbeat_(?:scheduled|manual))"')


def trigger_at(file, key, turn, offset):
    """Only accept a matching task_started header at a record boundary."""
    if file is None or not isinstance(offset, int) or offset < 0:
        return None
    file.seek(max(0, offset - 1))
    if offset and file.read(1) != b"\n":
        return None
    head = file.readline(_HEAD)
    event = _event(head, key.encode(), boundaries_only=True)
    if not event or event[1] != turn.encode() or event[2] != "start":
        return None
    trigger = _TRIGGER.search(head)
    if trigger and b'"turn_attribution"' in head:
        return "manual" if trigger[1] == b"composer" else "timer"
    return None


def _markers(file, start, owner):
    """Look only for anchored turn markers before the ordinary tail."""
    leftmost = max(0, start - _LOOKBACK)
    cursor = start
    while cursor > leftmost:
        left = max(leftmost, cursor - _CHUNK)
        file.seek(max(0, left - 1))
        block = (b"" if left else b"\n") + file.read(cursor - left + _HEAD + 1)
        end = cursor - left
        while end > 0:
            pos = block.rfind(b"\n{", 0, end + 1)
            if pos < 0:
                break
            end = pos
            head = block[pos + 1:pos + 1 + _HEAD].partition(b"\n")[0]
            event = _event(head, owner, boundaries_only=True)
            if event:
                yield event
        cursor = left


class _History:
    def __init__(self, info):
        self.identity = (info.st_dev, info.st_ino)
        self.size = self.offset = self.mtime = self.ctime = 0
        self.partial = False
        self.reset(None)

    def reset(self, turn):
        self.turn = turn
        self.state = "unknown"
        self.started = self.updated = None
        self.events = []
        self.minutes = {}

    def add(self, event):
        ts, turn, label, started = event
        if self.updated is not None and ts < self.updated:
            return
        foreign = turn and self.turn and self.turn != turn
        # Long-running commands may report back several turns later. Once
        # a turn is identified, only a new start can take ownership from it.
        if foreign and label != "start" and self.state != "unknown":
            return
        if label == "start" or foreign:
            self.reset(turn)
        elif self.state in ("idle", "aborted"):
            return
        self.turn = turn or self.turn
        self.updated = ts
        category = label if label in ("start", "end", "abort") else "action"
        if label == "start":
            self.state, self.started = "running", ts
        elif label in ("end", "abort"):
            self.state = "idle" if label == "end" else "aborted"
            self.started = self.started or started
        else:
            if label == "request":
                self.state = "ask"
            elif self.state == "ask" and label in ("answer", "command", "edit", "tool", "search", "image"):
                self.state = "running" if self.started is not None else "unknown"
            if label in ("request", "answer"):
                label = "approval"
            minute = ts // 60
            self.minutes[minute] = self.minutes.get(minute, 0) + 1
            if len(self.minutes) > 30:
                del self.minutes[min(self.minutes)]
        if self.events and self.events[0]["text"] == label:
            self.events.pop(0)
        self.events.insert(0, {"ts": ts, "kind": category, "text": label})
        del self.events[12:]

    def recover(self, file, start, owner):
        # Never join different turns or walk through an earlier terminal event.
        markers = _markers(file, start, owner)
        marker = next(markers, None)
        if not self.events and marker:
            self.add(marker)
            if self.started is not None:
                return
            marker = next(markers, None)
        if not marker or not self.turn or self.turn != marker[1] or marker[2] != "start":
            return
        ts = marker[0]
        if ts > self.events[-1]["ts"]:
            return
        self.started = ts
        if self.state == "unknown":
            self.state = "running"
        if len(self.events) < 12:
            self.events.append({"ts": ts, "kind": "start", "text": "start"})

    def snapshot(self, now):
        state = self.state
        if state == "running" and not -60 <= now - self.updated <= _SILENCE:
            state = "unknown"
        minute = int(now // 60)
        return {
            "state": state, "started": self.started, "updated": self.updated,
            "events": [event.copy() for event in self.events],
            "minutes": {m: n for m, n in self.minutes.items() if minute - 29 <= m <= minute},
        }


def _read(key, file, info, previous, now):
    age = now - info.st_mtime
    cap = _TAIL if age < _HOT else _COLD_TAIL
    if previous and previous.identity == (info.st_dev, info.st_ino):
        if (previous.size == info.st_size and previous.mtime == info.st_mtime_ns
                and previous.ctime == info.st_ctime_ns):
            return previous
        history = _History(info)
        if (previous.size < info.st_size and previous.mtime < info.st_mtime_ns
                and info.st_size - previous.offset <= cap and previous.offset > 0):
            # If a rollout was replaced in place, its old boundary may now be
            # inside a record. Do not splice the old turn into the new one.
            file.seek(previous.offset - 1)
            if file.read(1) == b"\n":
                history = previous
    else:
        history = _History(info)
    if not history.offset:
        file.seek(0)
        meta = file.readline(4096)
        if b'"session_meta"' in meta[:160] and _CHILD.search(meta):
            return None
    owner = key.encode()
    start = max(history.offset, info.st_size - cap)
    clipped = start > history.offset
    if clipped:
        file.seek(start - 1)
        history.partial = file.read(1) != b"\n"
    file.seek(start)
    data = file.read(info.st_size - start)
    pos = 0
    while True:
        end = data.find(b"\n", pos)
        if end < 0:
            break
        if history.partial:
            history.partial = False
        elif data.startswith(b"{", pos):
            event = _event(data[pos:min(end, pos + _HEAD)], owner)
            if event:
                history.add(event)
        pos = end + 1
    if clipped and not history.partial and history.started is None and age < _HOT:
        history.recover(file, start, owner)
    history.offset = start + pos
    history.mtime = info.st_mtime_ns
    history.ctime = info.st_ctime_ns
    history.size = info.st_size
    return history


def collect(keys, paths, root=ROOT) -> dict[str, dict]:
    """Read mapped UUIDs only. Timestamps are seconds; minute keys are Unix minutes."""
    if not paths or not hasattr(paths, "get") or not hasattr(os, "O_NOFOLLOW"):
        return {}
    try:
        root = Path(root).absolute()
    except (ValueError, TypeError, OSError):
        return {}
    with _LOCK:
        now = time.time()
        results, keep = {}, {}
        for key, (parts, info) in _files(keys, paths, root, now):
            try:
                with _open(root, parts, info) as file:
                    history = _read(key, file, info, _CACHE.get(key), now)
            except OSError:
                continue
            if history:
                keep[key] = history
                if history.events:
                    results[key] = history.snapshot(now)
        _CACHE.clear()
        _CACHE.update(keep)
        return results
