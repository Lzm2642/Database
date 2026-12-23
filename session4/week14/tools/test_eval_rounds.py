"""Offline regression checks. All writes go to temporary copies."""
import csv
import hashlib
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import eval_rounds as ev

ROOT = ev.ROOT
RUNS = json.loads((ROOT / "第14周结果/execution-evidence.json").read_text(encoding="utf8"))["runs"]
FIRST, SECOND = (RUNS[k]["run_id"] for k in ("round1", "round2"))


class EvaluationTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for f in ("questions.json", "expected_checks.sql", "schema_context.md"):
            shutil.copy(ROOT / f, self.root)
        for key, run in RUNS.items():
            folder = Path("output") / key / run["run_id"]
            shutil.copytree(ROOT / folder, self.root / folder)
        override = patch.object(ev, "ROOT", self.root)
        override.start()
        self.addCleanup(override.stop)

    def check(self, *args):
        argv = ["eval_rounds.py", "HeyTeaStoreDB_W2Test_000000000000", "--check-only", *args]
        with patch.object(sys, "argv", argv), patch.object(ev.pyodbc, "connect") as db:
            try:
                ev.main()
            finally:
                db.assert_not_called()

    def test_batch_selection(self):
        base = self.root / "output/round1"
        copy = shutil.copytree(base / FIRST, base / "another")
        summary = copy / "summary.json"
        data = json.loads(summary.read_text(encoding="utf8"))
        data["run_id"] = copy.name
        summary.write_text(json.dumps(data), encoding="utf8")
        with self.assertRaises(SystemExit):
            self.check()
        self.check("--round1", FIRST, "--round2", SECOND)
        with self.assertRaises(ValueError):
            self.check("--round1", copy.name)

    def test_changed_raw_sql(self):
        (self.root / "output/round1" / FIRST / "Q01.sql").write_text("SELECT 1")
        with self.assertRaises(SystemExit):
            self.check()

    def test_reject_before_connect(self):
        folder = self.root / "output/round2" / SECOND
        sql = b"SELECT 1; DELETE FROM t"
        (folder / "Q15.sql").write_bytes(sql)
        summary = folder / "summary.json"
        data = json.loads(summary.read_text(encoding="utf8"))
        data["sql_sha256"]["Q15"] = hashlib.sha256(sql).hexdigest()
        summary.write_text(json.dumps(data), encoding="utf8")
        with self.assertRaisesRegex(ValueError, "Q15"):
            self.check()

    def test_preflight(self):
        ev.preflight("WITH a AS (SELECT N'-- ; DELETE' AS x) SELECT x FROM a;", "cte")
        ev.preflight("-- UPDATE ignored\nSELECT 1 /* INSERT */", "comments")
        for sql in ("", "INSERT INTO t VALUES (1)", "SELECT 1 INTO t", "SELECT 1; SELECT 2",
                    "SELECT 1\nSELECT 2", "EXEC p", "SELECT 1\nGO", "SELECT 'unterminated"):
            with self.subTest(sql=sql), self.assertRaises(ValueError):
                ev.preflight(sql, "unsafe")

    def test_exclusive_output(self):
        a, b = ev.output_path(None), ev.output_path(None)
        self.assertNotEqual(a, b)
        ev.save_report(a, {"first": True})
        with self.assertRaises(FileExistsError):
            ev.output_path(str(a))
        with self.assertRaises(FileExistsError):
            ev.save_report(a, {})
        self.assertEqual(json.loads(a.read_text()), {"first": True})

    def test_csv_roundtrip(self):
        with (ROOT / "results.csv").open(encoding="utf-8-sig", newline="") as stream:
            rows = list(csv.DictReader(stream))
        self.assertEqual([row["id"] for row in rows], [f"Q{i:02}" for i in range(1, 16)])
        for row in rows:
            for key, run in RUNS.items():
                sql = ROOT / "output" / key / run["run_id"] / (row["id"] + ".sql")
                self.assertEqual(row[key + "_sql"].encode(), sql.read_bytes())


if __name__ == "__main__":
    unittest.main()
