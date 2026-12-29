"""Read-only, optional split of local scheduled runs and composer turns.

Internal identifiers and recurrence strings stay here. Only a stable row UUID,
a filtered name, normalized times, frequency and activity categories reach the UI.
"""
from __future__ import annotations

from contextlib import closing
from dataclasses import dataclass, field
import re
import sqlite3
import uuid

import signals

_HISTORY = re.compile(r"thread_history_(\d{1,6})\.sqlite")
_LIMIT = 512


@dataclass
class Timer:
    id: str
    name: str
    frequency: str
    due: int | None
    last: int | None
    stamp: int
    activity: dict = field(default_factory=dict)


@dataclass
class Group:
    timers: list[Timer] = field(default_factory=list)
    manual: dict | None = None
    receipt: str | None = None
    partial: bool = True


def _read(path):
    if path.is_symlink() or not path.is_file():
        raise FileNotFoundError
    db = sqlite3.connect(path.as_uri() + "?mode=ro", uri=True, timeout=0.25)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA query_only=ON")
    db.execute("PRAGMA trusted_schema=OFF")
    db.execute("BEGIN")
    return db


def _seconds(value):
    if isinstance(value, int) and 0 < value < 253402214400000:
        return value // 1000 if value >= 10**11 else value
    return None


def _frequency(rule):
    if not isinstance(rule, str):
        return "scheduled"
    fields = dict(part.split("=", 1) for part in rule.upper().removeprefix("RRULE:").split(";") if "=" in part)
    if fields.get("COUNT") == "1":
        return "once"
    if any(key in fields for key in ("BYDAY", "BYMONTHDAY", "BYSETPOS")) or "," in rule:
        return "scheduled"
    if fields.get("INTERVAL", "1") != "1" or fields.get("FREQ") == "MINUTELY":
        return "interval"
    freq = fields.get("FREQ", "").lower()
    return freq if freq in {"hourly", "daily", "weekly", "monthly", "yearly"} else "scheduled"


def _definitions(db, catalog):
    columns = {row[1] for row in db.execute("PRAGMA table_info(automations)")}
    if not columns:
        return {}
    fields = ", ".join(c if c in columns else "NULL AS " + c for c in
                       ("next_run_at", "next_run_nominal_at", "last_run_at", "updated_at", "created_at"))
    rule = "substr(rrule, 1, 1024)" if "rrule" in columns else "NULL"
    query = f"""SELECT id, target_thread_id, substr(name,1,240) AS name, {rule} AS rule, {fields}
                FROM automations WHERE status='ACTIVE' AND kind='heartbeat'"""
    groups = {}
    for rec in db.execute(query):
        key, ident = rec["target_thread_id"], rec["id"]
        if key not in catalog or not isinstance(ident, str) or not ident:
            continue
        # Scheduler IDs can contain custom names. Do not send those IDs to clients.
        opaque = uuid.uuid5(uuid.NAMESPACE_URL, "pulse:timer:" + key + ":" + ident)
        title = rec["name"] if isinstance(rec["name"], str) else ""
        timer = Timer(str(opaque), title, _frequency(rec["rule"]),
                      _seconds(rec["next_run_nominal_at"]) or _seconds(rec["next_run_at"]),
                      _seconds(rec["last_run_at"]),
                      _seconds(rec["updated_at"]) or _seconds(rec["created_at"]) or 0)
        groups.setdefault(key, Group()).timers.append(timer)
    return groups


def _runs(db, groups):
    runs = {key: {} for key in groups}
    keys = list(groups)
    try:
        for i in range(0, len(keys), 200):
            batch = keys[i:i+200]
            slots = ",".join("?" for _ in batch)
            query = f"""SELECT thread_id, turn_id, substr(title,1,240)
                        FROM local_heartbeat_runs WHERE thread_id IN ({slots})"""
            for key, turn, name in db.execute(query, batch):
                runs[key][turn] = name if isinstance(name, str) else ""
    except sqlite3.Error:
        pass  # Older builds can still have precise trigger metadata in the log.
    return runs


def _match(timers, name, start=None):
    matches = [timer for timer in timers if name and timer.name == name]
    if len(matches) == 1:
        return matches[0]
    if not start or (name and not matches):
        return None
    # With missing or duplicate titles require one unambiguous dispatch.
    near = [t for t in matches or timers if t.last and -2 <= start - t.last <= 30]
    return near[0] if len(near) == 1 else None


def _activity(turn, current, now):
    start, end = _seconds(turn["started_at"]), _seconds(turn["completed_at"])
    status = turn["status"]
    matched = current.get("started") == start and (not end or (current.get("updated") or 0) <= end)
    signal = current if matched else {}
    state = {"completed": "idle", "interrupted": "aborted", "failed": "failed"}.get(status)
    if not state:
        state = signal.get("state", "unknown")
        if not matched and status == "inProgress" and -60 <= now - start <= 600:
            state = "running"
    # Past turns can be gigabytes away from the tail. Use their indexed bounds,
    # never the contents or counts from a later turn.
    events = signal.get("events", [])
    if not events:
        events = [dict(ts=start, kind="start", text="start")]
        if end and state in ("idle", "failed", "aborted"):
            label = "end" if state == "idle" else "abort"
            events.insert(0, dict(ts=end, kind=label, text=label))
    return dict(state=state, started=start, updated=end or signal.get("updated") or start,
                minutes=signal.get("minutes", {}), events=events)


def _resolve(history, file, key, row, group, runs, live, now):
    first = row.get("first")
    if first in runs:
        owner = _match(group.timers, runs[first])
        if owner:
            group.receipt = owner.id
    query = """SELECT turn_id, status, started_at, completed_at, rollout_byte_offset
               FROM thread_turns WHERE thread_id=? ORDER BY rollout_ordinal DESC LIMIT ?"""
    seen = False
    for index, turn in enumerate(history.execute(query, (key, _LIMIT))):
        tid, start = turn["turn_id"], _seconds(turn["started_at"])
        if not isinstance(tid, str) or not start:
            return
        if index == 0 and live.get("state") in ("running", "ask") and (live.get("started") or 0) > start:
            return  # The log is newer than the index. Preserve the live thread.
        # Only the latest turn may inherit the live activity stream.
        signal = live if index == 0 else {}
        source = "timer" if tid in runs else signals.trigger_at(file, key, tid, turn["rollout_byte_offset"])
        if source == "manual":
            if group.manual is None:
                group.manual = _activity(turn, signal, now)
        elif source == "timer":
            timer = _match(group.timers, runs.get(tid), start)
            if timer:
                if tid == first:
                    group.receipt = timer.id
                if not timer.activity and (not timer.last or start >= timer.last - 2):
                    timer.activity = _activity(turn, signal, now)
            elif index == 0 and (turn["status"] == "inProgress" or live.get("state") == "ask"):
                return  # Never guess which timer owns a current request.
        elif not group.manual:
            return
        seen = True
        if group.manual and all(t.activity or not t.last or t.last > start for t in group.timers):
            break
    group.partial = not seen


def collect(home, catalog, live, now):
    """Return (per-thread groups, partial flag). Optional sources may be absent."""
    local = home / "sqlite" / "codex.db"
    if not catalog or local.parent.is_symlink() or not local.is_file():
        return {}, False
    try:
        with closing(_read(local)) as db:
            groups = _definitions(db, catalog)
            if not groups:
                return {}, False
            runs = _runs(db, groups)
    except (OSError, sqlite3.Error):
        return {}, True
    try:
        paths = [(int(m[1]), p) for p in home.glob("thread_history_*.sqlite")
                 if (m := _HISTORY.fullmatch(p.name)) and not p.is_symlink() and p.is_file()]
        if not paths:
            return groups, True
        with closing(_read(max(paths, key=lambda item: item[0])[1])) as history:
            for key, group in groups.items():
                try:
                    row = catalog[key]
                    with signals.indexed_log(home / "sessions", key, row["path"]) as file:
                        _resolve(history, file, key, row, group, runs[key], live.get(key, {}), now)
                except (OSError, ValueError, OverflowError):
                    continue
    except (OSError, sqlite3.Error):
        return groups, True
    return groups, any(g.partial for g in groups.values())

