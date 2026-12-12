#!/usr/bin/env python3
"""Focused tests for the agent failure index."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from agent_context import load_script


failure = load_script(
    Path(__file__).with_name("agent-failure.py"), "agent_failure")
ROW = ("| 2026-10-13 | false-claim | said it passed | `abcd1234` | "
       "`/tmp/incident` | open |")


def cells(line):
    return line.strip().strip("|").split("|")


class AgentFailureIndexTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.index = self.root / "agent-failures.md"
        self.export = self.root / "export.jsonl"

    def capture(self, note, *options):
        result = subprocess.run([
            sys.executable, failure.__file__, "capture", "--note", note,
            "--workspace", str(self.root), "--index", str(self.index),
            "--out", str(self.root), "--transcript", str(self.export), *options,
        ], capture_output=True, text=True, check=True)
        return Path(result.stdout.splitlines()[0])

    def test_codex_identity_and_dialogue_agree_with_metrics(self):
        examples = load_script(Path(__file__).with_name("test-harness-metrics.py"),
                               "harness_examples")
        worker = examples.meta("worker", "/work/x2c")
        worker["payload"]["session_id"] = "parent"
        records = [worker, examples.meta("parent", "/elsewhere"),
                   examples.final("Parent.", "2026-08-10T00:00:00Z"),
                   examples.item("event_msg", {"type": "user_message", "message": "Q"}),
                   examples.item("response_item", {"type": "message", "role": "user",
                       "content": [{"type": "input_text", "text": "Q"}]}),
                   examples.final("Answer."),
                   examples.item("event_msg", {"type": "token_count"}),
                   examples.item("event_msg", {"type": "agent_message",
                       "phase": "final_answer", "message": "Answer."}),
                   examples.item("event_msg", {"type": "user_message", "message": "Q2"}),
                   examples.final("Answer.")]
        self.export.write_text("".join(json.dumps(row) + "\n" for row in records))
        facts = failure.session_facts(str(self.export), "codex")
        self.assertEqual(facts["session"], "worker")
        self.assertEqual(facts["cwds"], ["/work/x2c"])
        dialogue = [text for _, _, text in failure.codex_events(str(self.export), False)]
        self.assertEqual(dialogue, ["Q", "Answer.", "Q2", "Answer."])
        measured = examples.metrics.codex_session(str(self.export), None, None, "x2c")
        self.assertEqual(measured["session"], facts["session"])
        self.assertEqual(measured["counts"]["replies"], 2)

    def test_current_codex_session_and_legacy_id(self):
        path = self.root / "2026/10/01/rollout-time-session.jsonl"
        path.parent.mkdir(parents=True)
        path.write_text(json.dumps({"type": "session_meta",
                                    "payload": {"session_id": "session"}}))
        with patch.dict(os.environ, {"CODEX_THREAD_ID": "session"}, clear=True), \
                patch.object(failure, "CLAUDE_PROJECTS", str(self.root)), \
                patch.object(failure, "CODEX_SESSIONS", str(self.root)):
            self.assertEqual(failure.find_transcript(None, str(self.root)),
                             (str(path), "codex"))
        self.assertEqual(failure.session_facts(str(path), "codex")["session"], "session")

    def test_distinct_reports_and_retries_preserve_completed_evidence(self):
        self.export.write_text(json.dumps({"type": "user", "sessionId": "session",
            "timestamp": "2026-10-13T00:00:00Z", "message": {"content": "Original."}}))
        note = "The reported result was wrong for "
        first = self.capture(note + "one")
        incident = first / "incident.md"
        incident.write_text(incident.read_text() + "Completed.\n")
        self.index.write_text(self.index.read_text().replace("| open |", "| closed |"))
        self.export.write_text(self.export.read_text().replace("Original.", "Later."))
        self.assertEqual(self.capture(note + "one"), first)
        second = self.capture(note + "two")
        self.assertNotEqual(first, second)
        self.assertIn("Completed.", incident.read_text())
        self.assertIn("Original.", (first / "transcript.jsonl").read_text())
        self.assertIn("Later.", (second / "excerpt.md").read_text())
        self.assertEqual(self.index.read_text().count(str(first)), 1)
        self.assertIn("| closed |", self.index.read_text())

    def test_no_raw_omits_worker_transcripts_too(self):
        self.export.write_text(json.dumps({"type": "user",
                                            "message": {"content": "Hello."}}))
        worker = self.root / "export/subagents/a.jsonl"
        worker.parent.mkdir(parents=True)
        worker.write_text("{}")
        out = self.capture("example", "--no-raw")
        self.assertFalse(list(out.glob("*.jsonl")))
        self.assertNotIn("transcript.jsonl", (out / "excerpt.md").read_text())

    def test_first_capture_writes_a_plan_index_matching_its_rows(self):
        self.assertTrue(failure.append_index(str(self.index), ROW))
        lines = self.index.read_text().splitlines()
        self.assertTrue(any(line.startswith("> Status: ") for line in lines))
        table = [line for line in lines if line.startswith("|")]
        self.assertEqual([len(cells(line)) for line in table], [6, 6, 6])
        self.assertEqual(table[-1], ROW)

    def test_repeated_capture_appends_once(self):
        failure.append_index(str(self.index), ROW)
        self.assertFalse(failure.append_index(str(self.index), ROW))
        self.assertEqual(self.index.read_text().count(ROW), 1)


if __name__ == "__main__":
    unittest.main()
