"""Synthetic event fixtures. No real sessions, credentials or tools required."""

from datetime import datetime, timezone
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from uuid import UUID

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import signals

NOW = 1_800_000_000
KEY, OTHER, TURN, NEXT = (str(UUID(int=n)) for n in range(1, 5))
DAY = datetime.fromtimestamp(NOW, timezone.utc)
SENTINEL = "sample-sensitive-field"


def event(kind, turn=TURN, ts=NOW, owner=KEY, **fields):
    payload = dict(type=kind, thread_id=owner, turn_id=turn, **fields)
    stamp = datetime.fromtimestamp(ts, timezone.utc).isoformat().replace("+00:00", "Z")
    row = dict(timestamp=stamp, ordinal=1, type="event_msg", payload=payload)
    return (json.dumps(row, separators=(",", ":")) + "\n").encode()


def item(kind, **fields):
    return event("item_completed", item={"type": kind, "content": SENTINEL}, **fields)


def filename(suffix=""):
    return DAY.strftime("rollout-%Y-%m-%dT%H-%M-%S-") + KEY + suffix + ".jsonl"


@unittest.skipUnless(hasattr(os, "O_NOFOLLOW"), "Requires no-follow file descriptors")
class SignalTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "sessions"
        self.folder = self.root / DAY.strftime("%Y/%m/%d")
        self.folder.mkdir(parents=True)
        self.log = self.folder / filename()
        self.tick = 0
        clock = patch("signals.time.time", return_value=NOW)
        self.addCleanup(clock.stop)
        clock.start()
        signals._CACHE.clear()
        self.addCleanup(signals._CACHE.clear)

    def write(self, data, append=False, age=0):
        with self.log.open("ab" if append else "wb") as file:
            file.write(data)
        self.tick += 1
        stamp = (NOW - age) * 1_000_000_000 + self.tick * 1_000_000
        os.utime(self.log, ns=(stamp, stamp))

    def collect(self, path=None, root=None):
        return signals.collect([KEY], {KEY: path or self.log}, root or self.root)

    def get(self):
        return self.collect()[KEY]

    def test_subsecond_precision(self):
        for places in range(1, 10):
            with self.subTest(places=places):
                stamp = "2025-01-01T01:00:00." + "1" * places
                self.assertEqual(signals.timestamp_seconds(stamp + "+01:00"), 1735689600)
                self.assertEqual(signals.timestamp_seconds(stamp + "Z"), 1735693200)
        with self.assertRaises(ValueError):
            signals.timestamp_seconds("2025-01-01T01:00:00.invalidZ")

    def test_enums_and_counts(self):
        self.write(
            event("task_started", ts=NOW-180)
            + event("user_message", message=SENTINEL)
            + event("item_completed", item={"type": "UserMessage", "content": SENTINEL})
            + event("item_completed", item={"type": "Other", "text": SENTINEL})
            + item("CommandExecution") * 20 + item("FileChange") + item("WebSearch")
            + item("AgentMessage") + item("ImageGeneration") + item("McpToolCall")
            + event("task_complete", last_agent_message=SENTINEL)
        )
        snapshot = self.get()
        self.assertEqual(snapshot["state"], "idle")
        self.assertEqual(snapshot["started"], NOW-180)
        self.assertEqual(snapshot["minutes"], {NOW // 60: 25})
        self.assertNotIn(SENTINEL, json.dumps(snapshot))
        self.assertEqual(
            [e["text"] for e in snapshot["events"]],
            ["end", "tool", "image", "agent", "search", "edit", "command", "start"],
        )
        for entry in snapshot["events"]:
            self.assertEqual(set(entry), {"ts", "text", "kind"})
            self.assertIn(entry["kind"], {"action", "start", "end", "abort"})
        snapshot["events"][0]["text"] = SENTINEL
        self.assertNotIn(SENTINEL, json.dumps(self.get()))
        self.assertNotIn("current", snapshot)
        self.assertNotIn("total", snapshot)

    def test_incremental_and_new_turn(self):
        fragment = item("FileChange")
        self.write(event("task_started") + fragment[:-3])
        self.assertEqual(self.get()["minutes"], {})
        self.write(fragment[-3:], append=True)
        with patch.object(signals, "_event", wraps=signals._event) as parse:
            self.assertEqual(self.get()["minutes"], {NOW // 60: 1})
            self.assertEqual(self.get()["minutes"], {NOW // 60: 1})
            self.assertEqual(parse.call_count, 1)
        self.write(event("turn_aborted"), append=True)
        self.assertEqual(self.get()["state"], "aborted")
        self.write(event("task_started", turn=NEXT), append=True)
        self.assertEqual(self.get()["state"], "running")
        self.assertEqual(self.get()["minutes"], {})
        self.write(event("task_complete", started_at=NOW-600))
        self.assertEqual(self.get()["state"], "idle")
        self.assertEqual(self.get()["started"], NOW-600)

    def test_explicit_approval_only(self):
        self.write(event("task_started") + event("agent_message", message="approval_request"))
        self.assertEqual(self.get()["state"], "running")
        self.write(event("exec_approval_request", command=SENTINEL), append=True)
        self.assertEqual(self.get()["state"], "ask")
        self.assertEqual(self.get()["events"][0]["text"], "approval")
        self.write(event("exec_approval_response"), append=True)
        self.assertEqual(self.get()["state"], "running")
        self.write(event("item_started", item={"type": "RequestUserInput"}), append=True)
        self.assertEqual(self.get()["state"], "ask")
        self.write(item("RequestUserInput"), append=True)
        self.assertEqual(self.get()["state"], "running")
        self.write(event("request_user_input", questions=[SENTINEL]), append=True)
        self.assertEqual(self.get()["state"], "ask")
        self.write(item("CommandExecution"), append=True)
        self.assertEqual(self.get()["state"], "running")
        self.write(event("request_permissions") + event("task_complete"), append=True)
        self.assertEqual(self.get()["state"], "idle")

    def test_late_command_from_an_earlier_turn(self):
        initial = (event("task_started", ts=NOW-900)
                   + event("task_complete", ts=NOW-500)
                   + event("task_started", turn=NEXT, ts=NOW-420)
                   + item("FileChange", turn=NEXT, ts=NOW-350))
        self.write(initial)
        self.assertEqual(self.get()["started"], NOW-420)
        self.write(item("CommandExecution", ts=NOW-120)
                   + event("task_complete", ts=NOW-100)
                   + item("McpToolCall", turn=NEXT, ts=NOW-80), append=True)
        for _ in range(2):
            snapshot = self.get()
            self.assertEqual(snapshot["state"], "running")
            self.assertEqual(snapshot["started"], NOW-420)
            self.assertEqual(snapshot["updated"], NOW-80)
            self.assertEqual([e["text"] for e in snapshot["events"]], ["tool", "edit", "start"])
            self.assertEqual(sum(snapshot["minutes"].values()), 2)
            signals._CACHE.clear()
        self.write(event("task_complete", turn=NEXT, ts=NOW-60)
                   + item("CommandExecution", ts=NOW), append=True)
        self.assertEqual(self.get()["state"], "idle")
        self.assertEqual(self.get()["updated"], NOW-60)

    def test_silence_and_age(self):
        self.write(event("task_started", ts=NOW-2300)
                   + item("FileChange", ts=NOW-1900) + item("FileChange", ts=NOW-601))
        self.assertEqual(self.get()["state"], "unknown")
        self.assertEqual(sum(self.get()["minutes"].values()), 1)
        self.write(item("McpToolCall"), append=True)
        self.assertEqual(self.get()["state"], "running")
        self.write(event("task_complete"), append=True, age=8*86400)
        self.assertEqual(self.collect(), {})

    def test_backfill_for_running_and_finished_turns(self):
        filler = b"x" * (signals._TAIL + 100) + b"\n"
        self.write(event("task_started", ts=NOW-90000) + item("WebSearch", ts=NOW-900) +
                   filler + item("CommandExecution"))
        self.assertEqual(self.get()["state"], "running")
        self.assertEqual(self.get()["started"], NOW-90000)
        self.assertEqual(self.get()["minutes"], {NOW // 60: 1})
        signals._CACHE.clear()
        self.write(event("task_complete", last_agent_message=SENTINEL), append=True)
        self.assertEqual(self.get()["state"], "idle")
        self.assertEqual(self.get()["started"], NOW-90000)
        self.write(event("task_started", ts=NOW-900) + event("turn_aborted") + filler)
        self.assertEqual(self.get()["state"], "aborted")
        self.assertEqual(self.get()["started"], NOW-900)
        self.write(event("task_started", turn=NEXT) + filler + item("CommandExecution"))
        self.assertIsNone(self.get()["started"])
        self.assertEqual(self.get()["state"], "unknown")

    def test_lookback_is_bounded_and_anchored(self):
        with patch.object(signals, "_TAIL", 512), patch.object(signals, "_CHUNK", 160):
            self.write(event("task_started", ts=NOW-5) + b"x"*1600 + b"\n" + item("FileChange"))
            self.assertEqual(self.get()["started"], NOW-5)
            signals._CACHE.clear()
            with patch.object(signals, "_LOOKBACK", 512):
                self.assertIsNone(self.get()["started"])
            self.write(b"unanchored " + event("task_started") + b"x"*1400 + b"\n" + item("FileChange"))
            self.assertIsNone(self.get()["started"])

    def test_dual_uuid_and_ownership(self):
        self.log = self.folder / filename("_" + OTHER)
        self.write(event("task_started") + event("task_complete", owner=OTHER))
        self.assertEqual(self.get()["state"], "running")
        self.assertEqual(self.collect(self.log.relative_to(self.root))[KEY]["state"], "running")
        self.assertEqual(signals.collect([OTHER], {OTHER: self.log}, self.root), {})
        self.assertEqual(signals.collect([], {KEY: self.log}, self.root), {})
        self.assertEqual(signals.collect([KEY], {}, self.root), {})
        self.write(b'{"type":"session_meta","payload":{"source":{"subagent":{}}}}\n'
                   + event("task_started"))
        self.assertEqual(self.collect(), {})

    def test_reject_other_files_and_links(self):
        self.write(event("task_started"))
        outside = self.root.parent / self.log.name
        self.log.rename(outside)
        self.assertEqual(self.collect(outside), {})
        self.assertEqual(self.collect(self.root / ".." / outside.name), {})
        self.assertEqual(self.collect(), {})
        self.log.symlink_to(outside)
        self.assertEqual(self.collect(), {})
        self.log.unlink()
        os.link(outside, self.log)
        self.assertEqual(self.collect(), {})
        self.log.unlink()
        outside.rename(self.log)
        moved = self.root.parent / "separate"
        self.folder.rename(moved)
        self.folder.symlink_to(moved, target_is_directory=True)
        self.assertEqual(self.collect(), {})
        self.folder.unlink()
        moved.rename(self.folder)
        alt = self.root.parent / "alias"
        alt.symlink_to(self.root, target_is_directory=True)
        self.assertEqual(self.collect(alt / self.log.relative_to(self.root), alt), {})


if __name__ == "__main__":
    unittest.main()
