"""Replay only the reviewed week 14 files in an isolated local W2Test database."""
import argparse
import hashlib
import json
import re
from datetime import datetime, timezone
from pathlib import Path

import pyodbc

ROOT = Path(__file__).resolve().parents[1]
REVIEW = ROOT / "第二棒复核"
SERVER = r"lpc:.\SQLEXPRESS"


def queries(version):
    manifest = json.loads((REVIEW / f"review{version}.json").read_text(encoding="utf8"))
    folder = ROOT / "output" / f"round{version}" / manifest["run"]
    result = {}
    for i in range(1, 16):
        qid = f"Q{i:02}"
        raw = (folder / f"{qid}.sql").read_bytes()
        if hashlib.sha256(raw).hexdigest() != manifest["reviewed_sha256"][qid]:
            raise ValueError(f"{qid} differs from reviewed SQL")
        result[qid] = raw.decode()
    return result


def execute(cur, sql):
    try:
        cur.execute(sql)
        fields = [d[0] for d in cur.description]
        rows = [list(row) for row in cur.fetchmany(101)]
        if len(rows) > 100 or cur.nextset():
            raise ValueError("Unexpected result size or extra statement")
        return dict(columns=fields, rows=rows, row_count=len(rows))
    except pyodbc.Error as err:
        return dict(error=str(err.args[1]), sqlstate=err.args[0])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("database")
    parser.add_argument("version", type=int, choices=[1, 2])
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"HeyTeaStoreDB_W2Test_[0-9a-f]{12}", args.database):
        raise ValueError("Only a disposable W2Test database is allowed")
    sqls = queries(args.version)
    raw = (ROOT / "expected_checks.sql").read_bytes()
    refs = re.findall(r"^SELECT .+$", raw.decode("utf-8-sig").replace("\r", ""), re.M)
    if len(refs) != 15:
        raise ValueError("Expected 15 reference statements")
    conn = pyodbc.connect("DRIVER={ODBC Driver 18 for SQL Server};SERVER=" + SERVER +
                          ";DATABASE=" + args.database + ";Trusted_Connection=yes;"
                          "TrustServerCertificate=yes;", timeout=5, autocommit=False)
    try:
        conn.timeout = 12
        cur = conn.cursor()
        db, version, collation = cur.execute(
            "SELECT DB_NAME(), @@VERSION, DATABASEPROPERTYEX(DB_NAME(),'Collation')").fetchone()
        if db != args.database:
            raise ValueError("Wrong database")
        report = dict(database=db, server_version=version, collation=collation,
                      time_utc=datetime.now(timezone.utc).isoformat(),
                      reference_sha256=hashlib.sha256(raw).hexdigest(), round=args.version)
        cur.execute("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE")
        cur.execute("CREATE USER [w14_read_only] WITHOUT LOGIN")
        for table in ("orders", "order_item", "member", "product", "category",
                      "material", "material_batch", "inventory"):
            cur.execute(f"GRANT SELECT ON dbo.[{table}] TO [w14_read_only]")
        cur.execute("EXECUTE AS USER = 'w14_read_only' WITH NO REVERT")
        data = {}
        for qid, ref in zip(sqls, refs):
            expected = execute(cur, ref)
            if "error" in expected:
                raise ValueError(expected)
            data[qid] = dict(reference=expected, generated=execute(cur, sqls[qid]))
        report["queries"] = data
    finally:
        conn.rollback()
        conn.close()
    with args.destination.open("x", encoding="utf8") as f:
        json.dump(report, f, ensure_ascii=False, default=str, indent=2)


if __name__ == "__main__":
    main()
