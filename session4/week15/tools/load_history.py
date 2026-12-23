"""Load Week 15 into a dedicated disposable SQL Server database only."""
import argparse
import csv
import json
import re
import uuid
from collections import Counter
from datetime import date, datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path

import pyodbc

from generate_history import ROOT, COLUMNS, DATES, HOLIDAYS, VERSION, day_type, fingerprint, generate

pyodbc.pooling = False  # release temporary databases immediately on close
SERVER = r"lpc:.\SQLEXPRESS"
FEATURE = ROOT / "sql/feature_dataset.sql"
MARK = "W15-history-only"
DDL = """
CREATE TABLE dbo.week15_marker (tag varchar(32) PRIMARY KEY, dbname sysname NOT NULL);
CREATE TABLE dbo.product (
 product_id int PRIMARY KEY, product_code varchar(20) UNIQUE NOT NULL,
 product_name nvarchar(100) NOT NULL, category_id int NOT NULL,
 price decimal(10,2) NOT NULL CHECK(price>0), status nvarchar(20) NOT NULL);
CREATE TABLE dbo.orders (
 order_id int PRIMARY KEY, order_no varchar(20) UNIQUE NOT NULL, member_id int NULL,
 source nvarchar(20) NOT NULL, amount decimal(10,2) NOT NULL CHECK(amount>0),
 status nvarchar(20) NOT NULL CHECK(status IN (N'已完成',N'已取消')), order_time datetime NOT NULL,
 original_amount decimal(10,2) NOT NULL, discount_rate decimal(5,4) NOT NULL,
 discount_amount decimal(10,2) NOT NULL, CHECK(original_amount-discount_amount=amount));
CREATE TABLE dbo.order_item (
 order_item_id int PRIMARY KEY, order_id int NOT NULL REFERENCES dbo.orders,
 product_id int NOT NULL REFERENCES dbo.product, quantity int NOT NULL CHECK(quantity>0),
 unit_price decimal(10,2) NOT NULL CHECK(unit_price>0), UNIQUE(order_id,product_id));
CREATE TABLE dbo.inventory (
 snapshot_date date NOT NULL, material_id int NOT NULL, quantity decimal(10,2) NOT NULL CHECK(quantity>=0),
 safety_stock decimal(10,2) NOT NULL CHECK(safety_stock>0), PRIMARY KEY(snapshot_date,material_id));
"""
NAMES = {"product": "product", "orders": "orders", "order_items": "order_item", "inventory": "inventory"}
FIELDS = "sale_date product_id product_code product_name category_id price sales_qty order_count sales_amount is_weekend is_holiday holiday_name".split()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_csvs(folder):
    manifest = json.loads((folder / "history_manifest.json").read_text(encoding="utf8"))
    require(manifest["version"] == VERSION, "数据版本不匹配")
    expected = generate(manifest["seed"])
    tables = {}
    for tag, cols in COLUMNS.items():
        path = folder / f"history_{tag}.csv"
        spec = manifest["files"][path.name]
        require(fingerprint(path) == spec["sha256"], f"{tag} 文件摘要不匹配")
        with path.open(encoding="utf-8-sig", newline="") as f:
            reader = csv.reader(f)
            require(next(reader) == cols.split(), f"{tag} 字段顺序有误")
            rows = list(reader)
        require(len(rows) == spec["rows"] and rows == [list(map(str, x)) for x in expected[tag]],
                f"{tag} 行数或重生成结果不一致")
        tables[tag] = rows
    return manifest, tables


def aggregate(tables):
    orders = {oid: (stamp[:10], status, Decimal(amount)) for
              oid, _, _, _, amount, status, stamp, *_ in tables["orders"]}
    qty, counts, revenue, totals, cancelled = (Counter() for _ in range(5))
    for oid, pid, units, price in tables["order_items"]:
        day, status, _ = orders[oid]
        key = (day, int(pid))
        value = int(units) * Decimal(price)
        totals[oid] += value
        if status == "已完成":
            qty[key] += int(units)
            counts[key] += 1  # unique (order_id, product_id)
            revenue[key] += value
        else:
            cancelled[key] += int(units)
    require(all(totals[o] == row[2] for o, row in orders.items()), "订单金额和明细不符")
    require(set(d for d, _, _ in orders.values()) == set(map(str, DATES)), "订单日期不连续")
    require(cancelled and len(qty) < 900, "缺少取消订单或零销量样例")
    return qty, counts, revenue, cancelled


def guard(db):
    require(re.fullmatch(r"HeyTeaStoreDB_W15_[0-9a-f]{12}", db), "只允许本周专用随机测试库")


def connect(db):
    if db != "master":
        guard(db)
    return pyodbc.connect(f"DRIVER={{ODBC Driver 18 for SQL Server}};SERVER={SERVER};DATABASE={db};"
                          "Trusted_Connection=yes;TrustServerCertificate=yes;", autocommit=(db == "master"),
                          timeout=6)


def verify_owner(cur, db):
    guard(db)
    require(cur.execute("SELECT DB_NAME()").fetchval() == db, "测试库上下文不一致")
    require(cur.execute("SELECT COUNT(*) FROM dbo.week15_marker WHERE tag=? AND dbname=?",
                        MARK, db).fetchval() == 1, "缺少本周建库标记")


def drop(db):
    guard(db)
    conn = connect(db)
    try:
        verify_owner(conn.cursor(), db)
    finally:
        conn.close()
    master = connect("master")
    try:
        master.execute(f"DROP DATABASE [{db}]")
        require(master.execute("SELECT DB_ID(?)", db).fetchval() is None, "清理未完成")
    finally:
        master.close()


def check_sql(cur, tables, expected):
    qty, counts, revenue, cancelled = expected
    cur.execute(FEATURE.read_text(encoding="utf-8-sig"))
    require([x[0] for x in cur.description] == FIELDS, "特征列不一致")
    rows = cur.fetchall()
    products = tables["product"]
    require(len(rows) == 900, "网格行数有误")
    by_type = Counter(day_type(d) for d in DATES)
    cups = Counter()
    for i, row in enumerate(rows):
        d = DATES[i // 10]
        pid, code, name, category, price, _ = products[i % 10]
        key = (str(d), int(pid))
        wanted = (d, int(pid), code, name, int(category), Decimal(price), qty[key], counts[key],
                  revenue[key], d.weekday() >= 5, d in HOLIDAYS, HOLIDAYS.get(d, ""))
        require(tuple(row) == wanted, f"特征值或排序不匹配 {key}")
        cups[day_type(d)] += row.sales_qty
    avg = {k: float((Decimal(cups[k]) / n).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))
           for k, n in by_type.items()}
    require(avg["节假日"] > avg["周末"] > avg["工作日"], "销量差异不符合方案")
    require(cur.execute("""SELECT COUNT(*) FROM dbo.orders o LEFT JOIN
        (SELECT order_id,SUM(quantity*unit_price) AS amount FROM dbo.order_item GROUP BY order_id) d
        ON o.order_id=d.order_id WHERE d.amount IS NULL OR d.amount<>o.amount""").fetchval() == 0,
            "库内订单金额不符")
    actual = cur.execute("SELECT snapshot_date,material_id,quantity,safety_stock FROM dbo.inventory "
                         "ORDER BY snapshot_date,material_id").fetchall()
    require([list(map(str, r)) for r in actual] == tables["inventory"], "库存快照不符")
    return dict(rows=len(rows), zero_days=900-len(qty), cancelled_only_days=sum(k not in qty for k in cancelled),
                total_cups=sum(qty.values()), cancelled_cups=sum(cancelled.values()),
                completed_sales=str(sum(revenue.values())), days=by_type, daily_avg_cups=avg,
                train_rows=sum(r.sale_date <= DATES[74] for r in rows),
                test_rows=sum(r.sale_date >= DATES[75] for r in rows),
                statuses=Counter(r[5] for r in tables["orders"]))


def bind(field, value):
    if not value:
        return None
    if field.endswith("_id") or (field == "quantity" and "." not in value):
        return int(value)
    if field == "snapshot_date":
        return date.fromisoformat(value)
    if field == "order_time":
        return datetime.fromisoformat(value)
    if field in {"quantity", "amount", "original_amount", "discount_amount", "discount_rate",
                 "price", "unit_price", "safety_stock"}:
        return Decimal(value)
    return value


def load(db, tables, expected):
    conn = connect(db)
    try:
        cur = conn.cursor()
        verify_owner(cur, db)
        for name in reversed(list(NAMES.values())):
            cur.execute("DELETE FROM dbo." + name)
        cur.fast_executemany = True
        for tag, name in NAMES.items():
            cols = COLUMNS[tag].split()
            rows = [tuple(bind(c, v) for c, v in zip(cols, r)) for r in tables[tag]]
            if tag == "order_items":
                cols.insert(0, "order_item_id")
                rows = [(i, *row) for i, row in enumerate(rows, 1)]
            params = ",".join("?" for _ in cols)
            cur.executemany(f"INSERT dbo.{name} ({','.join(cols)}) VALUES ({params})", rows)
            require(cur.execute("SELECT COUNT(*) FROM dbo." + name).fetchval() == len(rows), name)
        stats = check_sql(cur, tables, expected)
        conn.commit()
        return stats
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--data", type=Path, default=ROOT / "data")
    ap.add_argument("--report", type=Path)
    mode = ap.add_mutually_exclusive_group()
    mode.add_argument("--keep", action="store_true", help="保留本次新库供后续查询")
    mode.add_argument("--reload", metavar="DB", help="事务内重新装载并保留本周测试库")
    mode.add_argument("--drop", metavar="DB", help="清理有标记的本周测试库")
    args = ap.parse_args()
    if args.drop:
        drop(args.drop)
        print("已删除", args.drop)
        return
    manifest, tables = read_csvs(args.data)
    expected = aggregate(tables)
    db = args.reload or "HeyTeaStoreDB_W15_" + uuid.uuid4().hex[:12]
    guard(db)
    report = dict(database=db, version=manifest["version"], seed=manifest["seed"],
                  time_utc=datetime.now(timezone.utc).isoformat(), files=manifest["files"],
                  feature_sql_sha256=fingerprint(FEATURE), loads=[])
    if not args.reload:
        master = connect("master")
        created = False
        try:
            master.execute(f"CREATE DATABASE [{db}]")
            created = True
            print("新建测试库", db, flush=True)
            conn = connect(db)
            try:
                cur = conn.cursor()
                cur.execute(DDL)
                cur.execute("INSERT dbo.week15_marker VALUES (?,?)", MARK, db)
                conn.commit()
            finally:
                conn.close()
        except Exception:
            if created:
                master.execute(f"DROP DATABASE [{db}]")
            raise
        finally:
            master.close()
    keep = bool(args.reload)
    try:
        for _ in range(1 if args.reload else 2):
            report["loads"].append(load(db, tables, expected))
        require(report["loads"][0] == report["loads"][-1], "重载统计不一致")
        keep = bool(args.keep or args.reload)
    finally:
        if not keep:
            drop(db)
            print("已删除", db)
    report["retained"] = keep
    text = json.dumps(report, ensure_ascii=False, indent=2)
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        with args.report.open("x", encoding="utf8") as f:
            f.write(text + "\n")
    print(text)


if __name__ == "__main__":
    main()
