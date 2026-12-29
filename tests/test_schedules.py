"""Synthetic composer/heartbeat records. Tests never open the user's profile."""
from datetime import datetime, timezone
import json
import sqlite3
import time
import uuid

from test_board import Fixture


class TestSchedules(Fixture):
    def setUp(self):
        super().setUp()
        self.now = int(time.time())
        self.folder = self.home / "sessions" / "2025" / "01" / "10"
        self.folder.mkdir(parents=True)
        self.file = self.folder / ("rollout-2025-01-10T01-02-03-" + self.key + ".jsonl")
        self.file.touch()
        self.db.execute("UPDATE threads SET rollout_path=?, name=?", (str(self.file), "⏳ Observatory"))
        self.db.commit()
        (self.home / "sqlite").mkdir()
        self.local = sqlite3.connect(self.home / "sqlite" / "codex.db")
        self.history = sqlite3.connect(self.home / "thread_history_2.sqlite")
        self.addCleanup(self.history.close)
        self.addCleanup(self.local.close)
        self.local.executescript("""
            CREATE TABLE automations (
                id TEXT PRIMARY KEY, name TEXT, target_thread_id TEXT, kind TEXT, status TEXT,
                rrule TEXT, next_run_at INTEGER, next_run_nominal_at INTEGER, last_run_at INTEGER,
                created_at INTEGER, prompt TEXT);
            CREATE TABLE local_heartbeat_runs (thread_id TEXT, turn_id TEXT, title TEXT);
        """)
        self.history.execute("""CREATE TABLE thread_turns (
            thread_id TEXT, turn_id TEXT, status TEXT, started_at INTEGER, completed_at INTEGER,
            rollout_byte_offset INTEGER, rollout_ordinal INTEGER PRIMARY KEY)""")
        self.add_timer("internal-slug", "Watch the sky", self.now - 90)
        self.add_timer("once", "Monthly review", None)
        self.add_timer("past", "Paused task", None, status="PAUSED")
        self.add_timer("other", "Detached task", None, thread=str(uuid.uuid4()))

    def add_timer(self, ident, name, last, status="ACTIVE", thread=None):
        self.local.execute("INSERT INTO automations VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                           (ident, name, thread or self.key, "heartbeat", status,
                            "FREQ=HOURLY" if last else "FREQ=YEARLY;COUNT=1",
                            (self.now + 3490) * 1000, (self.now + 3600) * 1000,
                            last and last * 1000, (self.now - 86400) * 1000, "private-instruction"))
        self.local.commit()

    def turn(self, age=300, timer=False, status="completed", request=False, register=True):
        tid = str(uuid.uuid4())
        start = self.now - age
        end = None if status == "inProgress" else start + 4
        with self.file.open("ab") as file:
            offset = file.tell()

            def write(at, kind, **extra):
                payload = dict(type=kind, turn_id=tid, thread_id=self.key, **extra)
                timestamp = datetime.fromtimestamp(at, timezone.utc).isoformat()
                file.write(json.dumps(dict(timestamp=timestamp, type="event_msg",
                                           payload=payload)).encode() + b"\n")

            trigger = "automation_heartbeat_scheduled" if timer else "composer"
            write(start, "task_started", turn_attribution={"turn_trigger": trigger})
            write(start + 1, "agent_message", message="private-response")
            if request:
                write(start + 2, "request_user_input", questions=["private-question"])
            if end:
                write(end, "task_complete" if status == "completed" else "turn_aborted")
        self.history.execute("INSERT INTO thread_turns VALUES(?,?,?,?,?,?,NULL)",
                             (self.key, tid, status, start, end, offset))
        self.history.commit()
        if timer and register:
            self.local.execute("INSERT INTO local_heartbeat_runs VALUES (?,?,?)",
                               (self.key, tid, "Watch the sky"))
            self.local.commit()
        return tid

    def tasks(self, **kw):
        data = self.get(**kw)
        self.assertEqual(data["warning"], "")
        self.assertEqual(len(data["tasks"]), len({t["id"] for t in data["tasks"]}))
        for text in ("internal-slug", "private-instruction", "private-response", "private-question",
                     str(self.home), "Paused task", "Detached task", "FREQ="):
            self.assertNotIn(text, json.dumps(data))
        return data["tasks"]

    def test_independent_clocks_and_links(self):
        self.turn()
        self.turn(88, True)
        rows = self.tasks()
        self.assertEqual(len(rows), 3)
        self.assertTrue(all(t["threadId"] == self.key for t in rows))
        hand, = [t for t in rows if t["kind"] == "manual"]
        self.assertEqual((hand["id"], hand["status"], hand["updated"]), (self.key, "done", self.now-296))
        self.assertTrue(all(e["ts"] <= hand["updated"] for e in hand["events"]))
        self.assertIsNone(hand["percent"])
        hourly, = [t for t in rows if t.get("frequency") == "hourly"]
        self.assertEqual(hourly["nextRun"], self.now + 3600)
        self.assertEqual(hourly["lastRun"], self.now - 90)
        self.assertEqual(hourly["updated"], self.now - 84)
        self.assertEqual(hourly["status"], "timer")
        self.assertEqual(uuid.UUID(hourly["id"]).version, 5)
        review, = [t for t in rows if t.get("frequency") == "once"]
        self.assertIsNone(review["lastRun"])
        self.assertFalse(review["events"])

    def test_read_receipt_moves_once_and_is_never_written(self):
        manual = self.turn()
        timer = self.turn(88, True)
        for first, kind in ((manual, "manual"), (timer, "timer"), (None, None),
                            (str(uuid.uuid4()), "manual")):
            self.db.execute("UPDATE thread_read_receipts SET first_unread_turn=?", (first,))
            self.db.commit()
            for redact in (False, True):
                rows = self.tasks(redact=redact)
                self.assertEqual([t["kind"] for t in rows if t["unread"]], [kind] if kind else [])
                self.assertNotIn(timer, json.dumps(rows))
            self.assertEqual(self.db.execute("SELECT first_unread_turn FROM thread_read_receipts").fetchone()[0], first)

    def test_approval_on_timer_only(self):
        self.turn()
        self.turn(88, True, "inProgress", request=True)
        rows = self.tasks()
        current, = [t for t in rows if t["status"] == "ask"]
        self.assertEqual(current["title"], "Watch the sky")
        self.assertEqual(current["events"][0]["text"], "approval")
        self.assertEqual(sum(t["status"] == "done" for t in rows), 1)

    def test_active_timer_and_manual_resumption(self):
        self.turn(90000)
        self.turn(88, True, "inProgress")
        current, = [t for t in self.tasks() if t["status"] == "run"]
        self.assertEqual(current["kind"], "timer")
        self.history.execute("UPDATE thread_turns SET status='completed', completed_at=? WHERE status='inProgress'",
                             (self.now - 10,))
        self.turn(6, status="inProgress")
        current, = [t for t in self.tasks() if t["status"] == "run"]
        self.assertEqual(current["kind"], "manual")
        self.assertEqual(current["started"], self.now - 6)

    def test_no_ghost_row_or_fake_percentage(self):
        self.turn(88, True)
        rows = self.tasks()
        self.assertEqual(len(rows), 2)
        self.assertTrue(all(t["kind"] == "timer" and t["percent"] is None for t in rows))
        self.assertEqual(sum(bool(t["unread"]) for t in rows), 1)

    def test_uncertain_previous_turn_does_not_duplicate_live_timer(self):
        self.turn()
        self.history.execute("UPDATE thread_turns SET rollout_byte_offset=1")
        self.turn(88, True, "inProgress")
        snapshot = self.get()
        self.assertEqual(snapshot["warning"], "partial")
        self.assertEqual([t.get("kind") for t in snapshot["tasks"] if t["status"] == "run"], ["timer"])

    def test_explicit_responsibility_and_failure(self):
        self.turn()
        self.turn(88, True)
        for label, status in (("[ask]", "ask"), ("[wait]", "wait"), ("❓", "ask")):
            self.db.execute("UPDATE threads SET name=?", (label + " Calendar",))
            self.db.commit()
            hand, = [t for t in self.tasks() if t["kind"] == "manual"]
            self.assertEqual(hand["status"], status)
        self.turn(10, status="failed")
        hand, = [t for t in self.tasks() if t["kind"] == "manual"]
        self.assertEqual((hand["state"], hand["status"]), ("failed", "open"))

    def test_masking_and_stable_id_after_rename(self):
        self.turn()
        self.turn(88, True)
        visible = self.tasks()
        hidden = self.tasks(redact=True)
        self.assertEqual({t["id"] for t in visible}, {t["id"] for t in hidden})
        for t in hidden:
            self.assertFalse(t["title"] or t["summary"] or t["next"])
            self.assertIsNone(t.get("nextRun"))
            self.assertIsNone(t.get("lastRun"))
            if t["kind"] == "timer":
                self.assertEqual(t["frequency"], "hidden")
                self.assertFalse(t["events"] or t["minutes"] or t["started"] or t["updated"])
        for title in ("staff@example.invalid", "https://example.invalid/x", "123 456 789 012",
                      "api_key=synthetic", "验证码：123456", "/home/example/private"):
            self.local.execute("UPDATE automations SET name=? WHERE id='once'", (title,))
            self.local.commit()
            timer, = [t for t in self.tasks() if t.get("frequency") == "once"]
            self.assertEqual(timer["title"], "")
            self.assertIn(timer["id"], {t["id"] for t in visible})

    def test_header_only_fallback_and_ambiguous_timers(self):
        self.turn()
        self.turn(88, True, register=False)
        self.local.execute("DROP TABLE local_heartbeat_runs")
        self.local.commit()
        timer, = [t for t in self.tasks() if t.get("frequency") == "hourly"]
        self.assertEqual(timer["updated"], self.now - 84)
        self.add_timer("another", "Watch the sky", self.now - 90)
        self.assertFalse(any(t["events"] for t in self.tasks() if t["kind"] == "timer"))

    def test_unknown_source_keeps_thread_and_warns(self):
        self.turn()
        self.history.execute("UPDATE thread_turns SET rollout_byte_offset=1")
        self.history.commit()
        for _ in range(2):
            snapshot = self.get()
            self.assertEqual(snapshot["warning"], "partial")
            original, = [t for t in snapshot["tasks"] if t["id"] == self.key]
            self.assertNotIn("kind", original)
            self.history.execute("DROP TABLE IF EXISTS thread_turns")
            self.history.commit()

    def test_no_follow_and_no_optional_database(self):
        self.turn()
        other = self.home / "outside"
        self.file.rename(other)
        self.file.symlink_to(other)
        self.assertEqual(self.get()["warning"], "partial")
        self.local.close()
        path = self.home / "sqlite" / "codex.db"
        path.unlink()
        self.assertEqual(len(self.tasks()), 1)
        self.assertFalse(path.exists())

