"""A synthetic Codex home. Do not depend on a developer's installed Codex data."""
from contextlib import closing
import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import time
import unittest
from unittest.mock import patch
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import board


class Fixture(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.file = self.home / "state_5.sqlite"
        self.db = sqlite3.connect(self.file)
        self.addCleanup(self.db.close)
        self.db.executescript("""
            CREATE TABLE threads (
              id TEXT PRIMARY KEY, name TEXT, title TEXT, first_user_message TEXT, updated_at INTEGER,
              archived INTEGER DEFAULT 0, thread_source TEXT DEFAULT 'user', agent_role TEXT,
              attached_thread_parent_id TEXT, rollout_path TEXT, source TEXT DEFAULT 'cli');
            CREATE TABLE thread_read_receipts (
              thread_id TEXT PRIMARY KEY, first_unread_turn TEXT, last_published_turn TEXT);
        """)
        self.key = self.add_thread("A new nebula")
        self.set_read(False)

    def add_thread(self, title, age=0):
        key = str(uuid.uuid4())
        self.db.execute("""INSERT INTO threads(id,name,title,first_user_message,updated_at)
                           VALUES(?,?,'test prompt','full prompt',?)""",
                        (key, title, int(time.time()) - age))
        self.db.commit()
        return key

    def set_read(self, read, key=None):
        turn = str(uuid.uuid4())
        self.db.execute("INSERT OR REPLACE INTO thread_read_receipts VALUES(?,?,?)",
                        (key or self.key, None if read else turn, turn))
        self.db.commit()

    def get(self, **kw):
        return board.snapshot(self.home, **kw)


class TestBoard(Fixture):
    def test_unread_round_trip_wal_and_no_writes(self):
        self.db.execute("PRAGMA journal_mode=WAL")
        self.set_read(False)
        before = self.db.execute("SELECT * FROM thread_read_receipts").fetchall()
        for _ in range(2):
            state = self.get()
            self.assertTrue(state["readSupported"])
            self.assertIs(state["tasks"][0]["unread"], True)
            self.assertEqual(state["tasks"][0]["status"], "done")
        self.assertEqual(self.db.execute("SELECT * FROM thread_read_receipts").fetchall(), before)
        self.set_read(True)
        self.assertIs(self.get()["tasks"][0]["unread"], False)
        self.set_read(False)
        self.assertIs(self.get()["tasks"][0]["unread"], True)

    def test_unread_is_independent_of_execution_state(self):
        for state, expected in (("running", "run"), ("ask", "ask"), ("idle", "done"),
                                ("aborted", "open"), ("unknown", "open")):
            activity = {"state": state, "started": 888, "events": [{"text": "tool"}]}
            with patch.object(board.signals, "collect", return_value={self.key: activity}):
                task = self.get()["tasks"][0]
                self.assertEqual(task["status"], expected)
                self.assertIs(task["unread"], True)
                self.assertIsNone(task["percent"])

    def test_missing_register_cross_day_and_missing_receipts(self):
        other = self.add_thread(None, 259200)
        old = self.add_thread("A previous result", 864000)
        self.set_read(False, old)
        data = self.get()
        self.assertEqual(data["warning"], "")
        tasks = {t["id"]: t for t in data["tasks"]}
        self.assertIsNone(tasks[other]["unread"])
        self.assertEqual(tasks[other]["title"], "")
        self.assertTrue(tasks[old]["unread"])
        self.db.execute("DROP TABLE thread_read_receipts")
        self.db.commit()
        data = self.get()
        self.assertFalse(data["readSupported"])
        self.assertTrue(all(t["unread"] is None for t in data["tasks"]))

    def test_ignores_archives_children_and_other_sources(self):
        for clause in ("archived=1", "thread_source='subagent'", "source='subagent'",
                       "agent_role='helper'", "attached_thread_parent_id='parent'"):
            k = self.add_thread("Ignored")
            self.set_read(False, k)
            self.db.execute("UPDATE threads SET " + clause + " WHERE id=?", (k,))
        self.db.commit()
        self.assertEqual([t["id"] for t in self.get()["tasks"]], [self.key])

    def test_privacy_and_no_prompt_fallback(self):
        self.add_thread(None)
        self.add_thread("Visit https://example.invalid/private")
        self.add_thread("token=do-not-report")
        ordinary = json.dumps(self.get())
        self.assertIn("A new nebula", ordinary)
        self.assertNotIn("A new nebula", json.dumps(self.get(redact=True)))
        for value in ("prompt", "example.invalid", "do-not-report", str(self.home)):
            self.assertNotIn(value, ordinary)

    def test_no_database_or_unknown_schema(self):
        empty = self.home / "blank"
        data = board.snapshot(empty)
        self.assertEqual(data["tasks"], [])
        self.assertFalse(empty.exists())
        empty.mkdir()
        (empty / "session_index.jsonl").write_text(json.dumps({
            "id": self.key, "thread_name": "Test nebula", "updated_at": "2025-04-01T10:20:30Z"
        }) + "\n")
        with closing(sqlite3.connect(empty / "state_2.sqlite")) as old:
            old.execute("CREATE TABLE threads (id)")
        data = board.snapshot(empty)
        self.assertEqual(data["warning"], "partial")
        self.assertFalse(data["readSupported"])
        self.assertEqual(data["tasks"][0]["title"], "Test nebula")

    def test_legacy_columns_and_numeric_version_order(self):
        with closing(sqlite3.connect(self.home / "state_11.sqlite")) as db:
            db.execute("CREATE TABLE threads (id, name, updated_at_ms, archived)")
            db.execute("INSERT INTO threads VALUES(?,?,?,0)", (self.key, "Newest", 1760000000000))
            db.commit()
        t = self.get()["tasks"][0]
        self.assertEqual((t["title"], t["updated"], t["unread"]), ("Newest", 1760000000, None))

    def test_optional_action_tags(self):
        self.add_thread("[ask] Compare the options")
        self.add_thread("[wait] Check later")
        self.assertEqual({t["status"] for t in self.get()["tasks"]}, {"ask", "wait", "done"})


if __name__ == "__main__":
    unittest.main()
