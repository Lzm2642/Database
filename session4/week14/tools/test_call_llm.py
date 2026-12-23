"""Offline tests only. No network calls or database access."""
import contextlib
import io
import json
import os
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch, Mock
from urllib.error import HTTPError

import call_llm as app


def fake(cfg, body, key):
    return {"model": "simulated", "choices": [
        {"finish_reason": "stop", "message": {"content": "-- test\r\nSELECT 1;\n"}}]}


class GenerationTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for file in ("questions.json", "schema_context.md", "prompts/prompt_v1.md"):
            (self.root / file).parent.mkdir(exist_ok=True)
            shutil.copyfile(app.ROOT / file, self.root / file)
        (self.root / "prompts/prompt_v2.md").write_text("TEST {{schema}}", encoding="utf8")
        self.config = app.ROOT / "tools/config.example"
        self.out = self.root / "output/round1"
        self.rows = json.loads(app.read(self.root / "questions.json"))

    def batch(self, version=1, baseline=None, transport=fake, live=True, key="test-only-token"):
        with patch.dict(os.environ, W14_API_KEY=key), contextlib.redirect_stdout(io.StringIO()):
            return app.run(self.root, version, self.config, baseline, live, transport)

    def test_offline_and_missing_key(self):
        send = Mock()
        self.assertEqual(self.batch(transport=send, live=False), 0)
        with self.assertRaises(ValueError):
            self.batch(transport=send, key="")
        send.assert_not_called()
        self.assertFalse(self.out.exists())

    def test_questions_only_and_raw_preserved(self):
        send = Mock(side_effect=fake)
        self.assertEqual(self.batch(transport=send), 0)
        self.assertEqual(send.call_count, 15)
        folder = next(self.out.iterdir())
        for call, row in zip(send.call_args_list, self.rows):
            body = call.args[1]
            self.assertEqual(body["messages"][1]["content"], row["question"])
            self.assertIn(app.read(self.root / "schema_context.md"), body["messages"][0]["content"])
            for field in ("check_method", "business_meaning", "verification_sql"):
                self.assertNotIn(row[field], app.encode(body))
            self.assertEqual((folder / (row["id"] + ".sql")).read_bytes(), b"-- test\r\nSELECT 1;\n")
        for f in folder.iterdir():
            self.assertNotIn("test-only-token", app.read(f))

    def test_two_rounds_and_no_overwrite(self):
        self.batch()
        first = next(self.out.iterdir())
        self.batch()
        self.assertEqual(len(list(self.out.iterdir())), 2)
        self.assertEqual(self.batch(2, first.name), 0)
        (first / "Q01.sql").write_text("changed")
        with self.assertRaises(ValueError):
            self.batch(2, first.name)

    def test_changed_schema_rejected(self):
        self.batch()
        (self.root / "schema_context.md").write_text("changed")
        with self.assertRaises(ValueError):
            self.batch(2, next(self.out.iterdir()).name)

    def test_duplicate_id(self):
        self.rows[1]["id"] = self.rows[0]["id"]
        (self.root / "questions.json").write_text(json.dumps(self.rows))
        with self.assertRaises(ValueError):
            self.batch()

    def test_partial_run(self):
        responses = [TimeoutError(), {}, {"choices": [{"message": {"content": ""}}]},
                     {"choices": [{"message": {"content": "SEL"}, "finish_reason": "length"}]},
                     HTTPError("", 401, "test-only-token", {}, None)]
        send = Mock(side_effect=responses)
        self.assertEqual(self.batch(transport=send), 1)
        self.assertEqual(send.call_count, 5)
        folder = next(self.out.iterdir())
        data = json.loads(app.read(folder / "summary.json"))
        self.assertEqual(list(data["statuses"].values()),
                         ["error", "error", "empty", "truncated", "http_401"] + ["skipped"] * 10)
        self.assertEqual(app.read(folder / "Q04.sql"), "SEL")
        self.assertNotIn("test-only-token", app.read(folder / "Q05.json"))
        with self.assertRaises(ValueError):
            self.batch(2, folder.name)

    def test_local_sends_no_key_and_skips_proxy(self):
        self.config = app.ROOT / "tools/config.qwen.json"
        with patch.object(app.request, "build_opener") as factory:
            opened = factory.return_value.open
            opened.return_value.__enter__.return_value.read.return_value = json.dumps(
                fake(None, None, None)).encode()
            self.assertEqual(self.batch(transport=app.send), 0)
            self.assertEqual(opened.call_count, 15)
            self.assertEqual(factory.call_args.args[0].proxies, {})
            self.assertNotIn("Authorization", opened.call_args.args[0].headers)

    def test_http_except_local_is_rejected(self):
        cfg = json.loads(app.read(app.ROOT / "tools/config.qwen.json"))
        self.config = self.root / "config.json"
        cfg["endpoint"] = cfg["endpoint"].replace("127.0.0.1", "example.org")
        self.config.write_text(json.dumps(cfg))
        with self.assertRaises(ValueError):
            self.batch()


if __name__ == "__main__":
    unittest.main()
