"""第 15 周（陈建宇）整链验证：一次性测试库 → 装载历史数据 → 特征 SQL → 导出/划分 → 质量检查 → 删库。

流程：
  1. 选输入：data/history_*.csv 与 sql/feature_dataset.sql 齐全时用上游（upstream）；
     否则回退 baseline/ 下的占位输入（input_mode=baseline，报告里会醒目标注）；
  2. 新建一次性库 HeyTeaStoreDB_W15Test_<12hex>，执行 baseline/schema.sql（最小业务表）；
  3. 装载 4 张历史 CSV：product、orders、order_item、inventory；
  4. 调 tools/build_dataset.export_dataset：执行特征 SQL、结构校验、导出
     data/feature_dataset.csv / train.csv / test.csv 与 export-manifest.json；
  5. 调 tools/run_quality_checks.run_checks：执行 sql/quality_checks.sql + CSV 审计 + 泄漏负例，
     写 result/quality-checks.json；
  6. 写 result/build-evidence.json（输入、行数、哈希、正式库前后指纹），删库；正式库指纹变化则报错。

安全：只建/删会 HeyTeaStoreDB_W15Test_<12hex>；正式库 HeyTeaStoreDB 只做前后指纹比对，不写入。

用法（在 session4/week15 目录下，使用含 pyodbc 的 venv Python）：
    python tools/verify_week15.py [--keep-db] [--server lpc:.\\SQLEXPRESS]
"""
import argparse
import csv
import json
import os
import re
import subprocess
import sys
import uuid
from datetime import date, datetime, timezone
from decimal import Decimal
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

from build_dataset import (  # noqa: E402
    SPEC, export_dataset, pyodbc_connect, sha256_file,
)
from run_quality_checks import run_checks  # noqa: E402

DB_RE = re.compile(r"^HeyTeaStoreDB_W15Test_[0-9a-f]{12}$")
# 两套输入的历史 CSV 列不同：baseline 是占位 schema，upstream 对齐王鹏杰 load_history.py
HISTORY_TABLES_BY_MODE = {
    "upstream": {
        "history_product.csv": ("product",
                                ["product_id", "product_code", "product_name", "category_id",
                                 "price", "status"]),
        "history_orders.csv": ("orders",
                               ["order_id", "order_no", "member_id", "source", "amount", "status",
                                "order_time", "original_amount", "discount_rate", "discount_amount"]),
        "history_order_items.csv": ("order_item",
                                    ["order_id", "product_id", "quantity", "unit_price"]),
        "history_inventory.csv": ("inventory",
                                  ["snapshot_date", "material_id", "quantity", "safety_stock"]),
    },
    "baseline": {
        "history_product.csv": ("product",
                                ["product_id", "product_code", "product_name", "category_id",
                                 "price", "status"]),
        "history_orders.csv": ("orders",
                               ["order_id", "order_no", "source", "amount", "status", "order_time"]),
        "history_order_items.csv": ("order_item",
                                    ["order_item_id", "order_id", "product_id", "quantity",
                                     "unit_price"]),
        "history_inventory.csv": ("inventory",
                                  ["material_id", "quantity", "safety_stock"]),
    },
}
HISTORY_FILES = list(HISTORY_TABLES_BY_MODE["upstream"])
DECIMAL_FIELDS = {"amount", "original_amount", "discount_amount", "discount_rate",
                  "price", "unit_price", "safety_stock"}


def _bind_upstream(table, field, value):
    """把上游 CSV 字符串转成 pyodbc 参数：空串→None，日期/时间/数值按列类型。"""
    if value == "":
        return None
    if field.endswith("_id") or (table == "order_item" and field == "quantity"):
        return int(value)
    if table == "inventory" and field == "quantity":
        return Decimal(value)
    if field == "snapshot_date":
        return date.fromisoformat(value)
    if field == "order_time":
        return datetime.fromisoformat(value)
    if field in DECIMAL_FIELDS:
        return Decimal(value)
    return value


def formal_snapshot(server):
    """正式库 HeyTeaStoreDB 的只读指纹（每表 COUNT_BIG + CHECKSUM_AGG）。"""
    conn = pyodbc_connect("master")
    try:
        cur = conn.cursor()
        if cur.execute("SELECT DB_ID(N'HeyTeaStoreDB')").fetchone()[0] is None:
            return None
        cur.execute("USE [HeyTeaStoreDB]")
        tables = [row[0] for row in cur.execute(
            "SELECT name FROM sys.tables WHERE is_ms_shipped=0 ORDER BY name").fetchall()]
        snapshot = {}
        for table in tables:
            escaped = table.replace("]", "]]")
            row = cur.execute("SELECT COUNT_BIG(*), CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.[" +
                              escaped + "]").fetchone()
            snapshot[table] = [int(row[0]), None if row[1] is None else int(row[1])]
        return snapshot
    finally:
        conn.close()


def master_exec(server, statement):
    conn = pyodbc_connect("master")
    try:
        conn.autocommit = True
        conn.cursor().execute(statement)
    finally:
        conn.close()


def pick_history(root):
    """上游 data/history_*.csv 四个齐全才算 upstream，否则用 baseline/ 占位。"""
    up = root / "data"
    base = root / "baseline"
    if all((up / f).is_file() for f in HISTORY_FILES):
        return up, "upstream"
    return base, "baseline"


def load_history(conn, hist_dir, mode="baseline"):
    """按模式建最小业务表并从 4 个历史 CSV 装载。返回各表装载行数。"""
    cur = conn.cursor()
    schema_path = (ROOT / "tools" / "upstream_schema.sql") if mode == "upstream" \
        else (ROOT / "baseline" / "schema.sql")
    schema = schema_path.read_text(encoding="utf-8-sig")
    for batch in re.split(r"(?m)^\s*GO\s*$", schema):
        if batch.strip():
            cur.execute(batch)
    tables = HISTORY_TABLES_BY_MODE[mode]
    stats = {"schema": schema_path.relative_to(ROOT).as_posix()}
    for fname, (table, cols) in tables.items():
        with open(hist_dir / fname, encoding="utf-8-sig", newline="") as fh:
            reader = csv.DictReader(fh)
            missing = [c for c in cols if c not in (reader.fieldnames or [])]
            if missing:
                raise SystemExit(f"{fname} 缺少列：{missing}；实际列 {reader.fieldnames}")
            raw = [[row[c] for c in cols] for row in reader]
        if mode == "upstream":
            rows = [tuple(_bind_upstream(table, c, v) for c, v in zip(cols, r)) for r in raw]
        else:
            rows = raw
        cur.fast_executemany = True
        cur.executemany(
            f"INSERT INTO dbo.[{table}] ({','.join(cols)}) VALUES ({','.join('?' * len(cols))})",
            rows,
        )
        stats[table] = len(rows)
    conn.commit()
    cur.execute("SELECT status, COUNT(*) FROM dbo.orders GROUP BY status")
    stats["orders_by_status"] = {r[0]: int(r[1]) for r in cur.fetchall()}
    cur.execute("SELECT COUNT(*) FROM dbo.product WHERE status = N'在售'")
    stats["products_on_sale"] = int(cur.fetchone()[0])
    if mode == "upstream":
        cur.execute("SELECT COUNT(DISTINCT snapshot_date), COUNT(DISTINCT material_id) FROM dbo.inventory")
        days, materials = cur.fetchone()
        stats["inventory_days"] = int(days)
        stats["inventory_materials"] = int(materials)
    return stats


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="第15周陈建宇整链验证")
    ap.add_argument("--server", default=os.environ.get("W15_SERVER", r"lpc:.\SQLEXPRESS"))
    ap.add_argument("--keep-db", action="store_true", help="排查用：保留一次性测试库")
    ap.add_argument("--label", default="final", help="证据子目录名（result/<label>/）")
    args = ap.parse_args()
    if not re.fullmatch(r"[a-zA-Z0-9_-]{1,40}", args.label):
        raise SystemExit("label 只允许字母数字下划线横线")
    if not args.server:
        raise SystemExit("server 为空")
    os.environ["W15_SERVER"] = args.server

    # build_dataset 在 import 时读取 W15_SERVER；这里同步给 future 调用用
    import build_dataset
    build_dataset.SERVER = args.server

    out_dir = ROOT / "result" / args.label
    out_dir.mkdir(parents=True, exist_ok=True)
    hist_dir, hist_mode = pick_history(ROOT)
    feature_sql_path = ROOT / "sql" / "feature_dataset.sql"
    input_mode = "upstream" if (hist_mode == "upstream" and feature_sql_path.is_file()) else "baseline"

    name = "HeyTeaStoreDB_W15Test_" + uuid.uuid4().hex[:12]
    before = formal_snapshot(args.server)
    evidence = {
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "input_mode": input_mode,
        "history_source": hist_dir.relative_to(ROOT).as_posix(),
        "feature_sql": {
            "path": (feature_sql_path if input_mode == "upstream" else ROOT / "baseline" / "feature_dataset.sql")
            .relative_to(ROOT).as_posix(),
        },
        "database": name,
        "server": args.server,
        "kept_db": bool(args.keep_db),
    }
    created = False
    dropped = False
    try:
        master_exec(args.server, f"CREATE DATABASE [{name}];")
        created = True
        conn = pyodbc_connect(name)
        try:
            evidence["history_load"] = load_history(conn, hist_dir, hist_mode)
            evidence["history_files"] = {
                f: sha256_file(hist_dir / f) for f in HISTORY_FILES
            }
            cur = conn.cursor()
            cur.execute("SELECT @@VERSION, CONVERT(varchar(128), SERVERPROPERTY('Collation'))")
            version, collation = cur.fetchone()
            evidence["server_version"] = " ".join(str(version).split())
            evidence["collation"] = collation
            manifest = export_dataset(conn, root=ROOT, write_manifest=True)
            evidence["export"] = manifest
            checks = run_checks(conn)
            (ROOT / "result" / "quality-checks.json").write_text(
                json.dumps(checks, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            evidence["quality"] = checks["summary"]
            evidence["quality_evidence"] = "result/quality-checks.json"
        finally:
            conn.close()
    finally:
        if created:
            if args.keep_db:
                print("[keep] database", name)
            else:
                master_exec(args.server,
                            f"ALTER DATABASE [{name}] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; "
                            f"DROP DATABASE [{name}];")
                dropped = True
                evidence["database"] = name
                evidence["db_dropped"] = True
                print("[dropped]", name)
    after = formal_snapshot(args.server)
    evidence["formal_db"] = {
        "name": "HeyTeaStoreDB",
        "tables_before": len(before) if before else 0,
        "tables_after": len(after) if after else 0,
        "fingerprint_before_sha256": _snap_hash(before),
        "fingerprint_after_sha256": _snap_hash(after),
        "unchanged": before == after,
    }
    evidence["db_dropped"] = dropped
    (out_dir / "build-evidence.json").write_text(
        json.dumps(evidence, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    e = evidence["export"]
    q = evidence["quality"]
    print(f"input_mode={evidence['input_mode']} history_source={evidence['history_source']} "
          f"feature_sql={e['feature_sql']['path']}")
    print(f"rows: total={e['rows_total']} train={e['rows_train']} test={e['rows_test']} "
          f"dates={e['dates_total']} products={e['products']}")
    print(f"split: train {e['split']['train_date_min']}~{e['split']['train_date_max']} | "
          f"test {e['split']['test_date_min']}~{e['split']['test_date_max']} | "
          f"max<min={e['split']['max_train_lt_min_test']}")
    print(f"quality: sql {q['sql_checks_passed']}/{q['sql_checks_total']}, "
          f"csv {q['csv_checks_passed']}/{q['csv_checks_total']}, "
          f"leakage {q['leakage_tests_passed']}/{q['leakage_tests_total']}, all_passed={q['all_passed']}")
    print(f"formal_db_unchanged={evidence['formal_db']['unchanged']} tables={evidence['formal_db']['tables_after']}")
    print("evidence:", out_dir.relative_to(ROOT).as_posix() + "/build-evidence.json")
    if not q["all_passed"] or not evidence["formal_db"]["unchanged"]:
        return 1
    return 0


def _snap_hash(snap):
    import hashlib
    if snap is None:
        return None
    raw = json.dumps(snap, ensure_ascii=False, sort_keys=True).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


if __name__ == "__main__":
    sys.exit(main())
