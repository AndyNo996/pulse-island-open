"""Read-only projection of local Codex threads for the Pulse Island clients.

A read receipt describes delivery and viewing, not the success of a task.
Neither opening Pulse nor reading its API writes to the Codex database.
"""
from __future__ import annotations

from contextlib import closing
from datetime import datetime
import json
import os
from pathlib import Path
import re
import sqlite3
import time

import signals
import schedules

_UUID = re.compile(r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}")
_STATE = re.compile(r"state_(\d{1,6})\.sqlite")
_HIDDEN = re.compile(
    r"(?i)(?:https?://|www\.|~?/[\w.-]+/|[a-z]:\\|[^ @]+@[\w.-]+\.|"
    r"(?:password|secret|token|authorization|api[_-]?key|密码|密钥|口令|令牌|验证码)\s*[:：=]|"
    r"(?:\+?\d[(). \-]*){9,}|(?:[a-z][a-z0-9+.-]*://)|"
    r"(?:sk-|gh[pousr]_|github_pat_|xox[baprs]-)\S{6,}|[A-Za-z0-9_=-]{32,})"
)


def _safe_name(value):
    if not isinstance(value, str):
        return ""
    value = " ".join(value.split())
    if _HIDDEN.search(value):
        return ""
    return "".join(c for c in value if c.isprintable())[:140]


def _fields(db, table):
    return {row[1] for row in db.execute("pragma table_info(" + table + ")")}


def _catalog(home):
    """Use a consistent SQLite view including committed WAL changes.

    Never fall back to a prompt, a generated preview, or a working directory.
    Older schemas may lack one or more of the optional columns.
    """
    paths = [(int(m[1]), f) for f in home.glob("state_*.sqlite")
             if (m := _STATE.fullmatch(f.name)) and not f.is_symlink() and f.is_file()]
    if not paths:
        raise FileNotFoundError
    path = max(paths, key=lambda p: p[0])[1]
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True, timeout=0.4)) as db:
        db.execute("PRAGMA query_only=ON")
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("BEGIN")
        fields = _fields(db, "threads")
        if not {"id", "archived"} <= fields:
            raise sqlite3.DatabaseError("Unknown thread schema")
        receipts = _fields(db, "thread_read_receipts")
        supported = {"thread_id", "first_unread_turn"} <= receipts
        filters = ["t.archived=0"]
        for field, clause in (
            ("thread_source", "t.thread_source='user'"),
            ("agent_role", "t.agent_role IS NULL"),
            ("attached_thread_parent_id", "t.attached_thread_parent_id IS NULL"),
            ("source", "COALESCE(t.source,'') NOT LIKE '%subagent%'"),
        ):
            if field in fields:
                filters.append(clause)
        date = next((f for f in ("updated_at", "updated_at_ms", "created_at") if f in fields), None)
        if date is None:
            raise sqlite3.DatabaseError("Missing activity date")
        cols = ["t.id", "substr(t.name,1,240)" if "name" in fields else "NULL",
                "t." + date, "t.rollout_path" if "rollout_path" in fields else "NULL"]
        join = ""
        if supported:
            join = " LEFT JOIN thread_read_receipts r ON t.id=r.thread_id"
            cols.extend(["r.thread_id IS NOT NULL", "r.first_unread_turn",
                         "r.last_published_turn" if "last_published_turn" in receipts else "NULL"])
        else:
            cols.extend(["0", "NULL", "NULL"])
        query = ("SELECT " + ", ".join(cols) + " FROM threads t" + join +
                 " WHERE " + " AND ".join(filters) + " ORDER BY 3 DESC, 1")
        result = {}
        for key, name, updated, log, present, first, published in db.execute(query):
            if not isinstance(key, str) or not _UUID.fullmatch(key):
                continue
            updated = updated if isinstance(updated, int) else 0
            if updated >= 10**12:
                updated //= 1000
            # An absent row is unknown, not an affirmative read receipt.
            unread = None
            if present and first is None:
                unread = False
            elif present and isinstance(first, str) and first.strip():
                unread = True
            result[key] = dict(title=_safe_name(name), updated=updated, first=first,
                               path=log, unread=unread, published=bool(published))
        return result, supported


def _index(home, wanted=None):
    """Optional bounded fallback for versions without a stored thread name."""
    path = home / "session_index.jsonl"
    if path.is_symlink() or not path.is_file():
        return {}
    latest = {}
    with path.open("rb") as file:
        size = file.seek(0, 2)
        file.seek(max(0, size - 8 * 1024 * 1024))
        if file.tell():
            file.readline()
        for line in file:
            if len(line) > 4096:
                continue
            try:
                item = json.loads(line)
                key = item["id"]
                if not _UUID.fullmatch(key) or (wanted is not None and key not in wanted):
                    continue
                name = _safe_name(item.get("thread_name"))
                ts = int(datetime.fromisoformat(item["updated_at"].replace("Z", "+00:00")).timestamp())
                if name and ts >= latest.get(key, {}).get("updated", 0):
                    latest[key] = dict(title=name, updated=ts, path=None, unread=None, published=False)
            except (ValueError, TypeError, AttributeError, KeyError, OSError, OverflowError, RecursionError):
                continue
    return latest


def _status(row, activity):
    signal = activity.get("state")
    if signal == "running":
        return "run"
    if signal == "ask":
        return "ask"
    if signal in ("aborted", "failed"):
        return "open"
    # Optional explicit markers suit users with their own naming convention.
    name = row["title"].lower()
    if name.startswith(("❓", "[ask]")):
        return "ask"
    if name.startswith(("⏳", "[wait]")):
        return "wait"
    if signal == "idle":
        return "done"
    if signal == "unknown" and activity.get("events"):
        return "open"
    if row["published"] or name.startswith(("✅", "[done]")):
        return "done"
    return "open"


def _project(key, row, activity, redact):
    current = activity.get("current", 0)
    total = activity.get("total", 0)
    percentage = round(current * 100 / total) if 0 <= current <= total and total > 0 else None
    return dict(id=key, title="" if redact else row["title"], state=activity.get("state", "unknown"),
                project="", next="", summary="", status=_status(row, activity),
                updated=max(row["updated"], activity.get("updated") or 0),
                unread=row["unread"], started=activity.get("started"),
                percent=percentage, current=current, total=total, unit="",
                minutes=activity.get("minutes", {}), events=activity.get("events", []))


def _split(key, row, live, group, redact):
    """Give each schedule a clock of its own. Keep one receipt per thread."""
    items = []
    hand = group.manual
    if hand:
        task = _project(key, row, hand, redact)
        task.update(kind="manual", threadId=key, updated=hand["updated"])
        # A thread-wide hourglass often describes the scheduled work. Explicit
        # [wait] and [ask] labels, approvals and interrupted runs retain priority.
        if hand["state"] == "idle" and task["status"] == "wait" and not row["title"].lower().startswith("[wait]"):
            task["status"] = "done"
        elif hand["state"] == "unknown" and task["status"] == "done":
            task["status"] = "open"
        items.append(task)
    else:
        explicit = row["title"].lower().startswith(("❓", "[ask]", "[wait]"))
        active_timer = any(timer.activity.get("state") in ("running", "ask") for timer in group.timers)
        if explicit or (group.partial and not active_timer):
            # A missing older composer header should not duplicate a known live
            # timer as a second running task on the original conversation.
            items.append(_project(key, row, {} if active_timer else live, redact))
    for timer in group.timers:
        activity = timer.activity
        state = activity.get("state")
        status = {"running": "run", "ask": "ask", "aborted": "open",
                  "failed": "open", "unknown": "open"}.get(state, "timer")
        timer_row = dict(title=_safe_name(timer.name), unread=None, published=False,
                         updated=activity.get("updated") or timer.last or timer.stamp)
        task = _project(timer.id, timer_row, activity, redact)
        task.update(kind="timer", threadId=key, status=status, frequency=timer.frequency,
                    nextRun=timer.due, lastRun=timer.last)
        items.append(task)
    # A single blue dot follows the first unread turn when it can be linked.
    # Otherwise prefer the main row. For timer-only threads use the latest run.
    owner = next((t for t in items if t["id"] == group.receipt), None)
    if owner is None:
        owner = items[0] if items[0]["id"] == key else max(items, key=lambda t: t["updated"])
    for task in items:
        task["unread"] = row["unread"] if task is owner or row["unread"] is False else None
        if redact and task.get("kind") == "timer":
            task.update(nextRun=None, lastRun=None, frequency="hidden", updated=0,
                        started=None, minutes={}, events=[])
    return items


def snapshot(home=None, *, redact=False):
    home = Path(home or os.getenv("CODEX_HOME") or Path.home() / ".codex").expanduser().absolute()
    now = int(time.time())
    supported = False
    warning = ""
    try:
        rows, supported = _catalog(home)
    except (sqlite3.Error, OSError):
        warning = "partial"
        try:
            rows = _index(home)
        except OSError:
            rows = {}
        if not rows:
            warning = "no_index" if not home.is_dir() else "unavailable"
    else:
        missing = {k for k, row in rows.items() if not row["title"]}
        if missing and not redact:
            try:
                for key, item in _index(home, missing).items():
                    rows[key]["title"] = item["title"]
            except OSError:
                pass
    paths = {k: row["path"] for k, row in rows.items() if row["path"]}
    live = signals.collect(paths.keys(), paths, root=home / "sessions")
    groups, partial = schedules.collect(home, rows, live, now) if not warning else ({}, False)
    if partial:
        warning = "partial"
    tasks = []
    for key, row in rows.items():
        activity = live.get(key, {})
        if key in groups:
            tasks.extend(_split(key, row, activity, groups[key], redact))
        else:
            tasks.append(_project(key, row, activity, redact))
    tasks.sort(key=lambda t: (-t["updated"], t["id"]))
    return dict(now=now, readSupported=supported, warning=warning, tasks=tasks)

