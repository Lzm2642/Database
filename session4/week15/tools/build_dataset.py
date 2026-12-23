"""第 15 周（陈建宇）C1/C2：执行 feature_dataset.sql，导出完整数据集并按日期划分 train/test。

做什么：
  1. 连接一次性测试库（只允许 HeyTeaStoreDB_W15Test_<12hex>）；
  2. 优先执行黎子木的 sql/feature_dataset.sql，不存在时回退到 baseline/feature_dataset.sql（口径占位）；
  3. 结构校验：列名顺序、900 行、90 天连续、每天 10 个商品、商品恰好 P001—P010、无重复；
  4. 导出 data/feature_dataset.csv（UTF-8 BOM），按 sale_date 升序前 75 天为训练、
     最后 15 天为测试，导出 train.csv（750 行）/ test.csv（150 行）；
  5. 写出 data/export-manifest.json（行数、日期范围、sha256、来源 SQL）。

不做：不修改任何表；不做随机划分（`date_split` 只按日期排序切分，`assert_no_leakage` 报错）。

用法（在 session4/week15 目录下）：
    python tools/build_dataset.py --database HeyTeaStoreDB_W15Test_<12hex>
"""
import argparse
import csv
import hashlib
import json
import os
import re
import sys
from datetime import date, datetime, timezone
from pathlib import Path
from decimal import Decimal

ROOT = Path(__file__).resolve().parents[1]
SERVER = os.environ.get("W15_SERVER", r"lpc:.\SQLEXPRESS")

# 统一口径（第15周任务分工.md §三）
SPEC = {
    "start_date": "2026-09-14",
    "end_date": "2026-12-12",
    "products": ["P001", "P002", "P003", "P004", "P005", "P006", "P007", "P008", "P009", "P010"],
    "train_days": 75,
    "test_days": 15,
}
EXPECTED_COLUMNS = [
    "sale_date", "product_id", "product_code", "product_name", "category_id", "price",
    "sales_qty", "order_count", "sales_amount", "is_weekend", "is_holiday", "holiday_name",
]
DB_PATTERN = re.compile(r"^HeyTeaStoreDB_W15Test_[0-9a-f]{12}$")


def connect(database, autocommit=False):
    if not DB_PATTERN.fullmatch(database):
        raise SystemExit("只允许一次性测试库 HeyTeaStoreDB_W15Test_<12hex>，拒绝：" + database)
    conn = pyodbc_connect(database, autocommit=autocommit)
    return conn


def pyodbc_connect(database, autocommit=False):
    import pyodbc  # 延迟导入：--help 或纯函数调用不依赖 pyodbc
    cs = ("DRIVER={ODBC Driver 18 for SQL Server};SERVER=" + SERVER +
          ";DATABASE=" + database + ";Trusted_Connection=yes;TrustServerCertificate=yes;")
    return pyodbc.connect(cs, autocommit=autocommit, timeout=15)


def sha256_file(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def csv_row_count(path):
    with open(path, encoding="utf-8-sig", newline="") as fh:
        return sum(1 for _ in csv.reader(fh)) - 1


def pick_feature_sql(root=ROOT, explicit=None):
    """上游 sql/feature_dataset.sql 优先，缺失时回退 baseline/feature_dataset.sql。"""
    if explicit:
        p = Path(explicit)
        if not p.is_absolute():
            p = root / p
        if not p.is_file():
            raise SystemExit("指定的 feature SQL 不存在：" + str(p))
        return p, "upstream"
    upstream = root / "sql" / "feature_dataset.sql"
    if upstream.is_file():
        return upstream, "upstream"
    return root / "baseline" / "feature_dataset.sql", "baseline"


def run_feature_sql(conn, sql_text):
    cur = conn.cursor()
    cur.execute(sql_text)
    # 跳过 SET NOCOUNT 等无结果集的语句，取第一个有列信息的结果集
    while cur.description is None:
        if not cur.nextset():
            raise RuntimeError("feature SQL 没有返回结果集")
    columns = [d[0] for d in cur.description]
    rows = cur.fetchall()
    return columns, rows


def to_cell(value):
    if value is None:
        return ""
    if isinstance(value, bool):
        # SQL Server bit（上游 feature SQL 的 is_weekend/is_holiday）→ 0/1
        return "1" if value else "0"
    if isinstance(value, datetime):
        return value.strftime("%Y-%m-%d")
    if isinstance(value, date):
        return value.isoformat()
    if isinstance(value, Decimal):
        return f"{value:.2f}"
    return str(value)


def validate_structure(columns, rows):
    """结构不符合统一口径直接抛错，绝不导出坏数据。返回 (normalized_rows, dates)。"""
    if list(columns) != EXPECTED_COLUMNS:
        raise SystemExit("列名/顺序与口径不一致：\n  期望 %s\n  实际 %s" % (EXPECTED_COLUMNS, list(columns)))

    norm = [[to_cell(v) for v in row] for row in rows]
    errors = []
    dates = sorted({r[0] for r in norm})
    pairs = [(r[0], r[2]) for r in norm]
    if len(pairs) != len(set(pairs)):
        errors.append("(sale_date, product_id) 存在重复")
    per_day = {}
    for r in norm:
        per_day[r[0]] = per_day.get(r[0], 0) + 1

    span_days = _days_between(dates[0], dates[-1]) + 1 if dates else 0
    if span_days != len(dates):
        errors.append(f"日期不连续：覆盖 {span_days} 天，实际只有 {len(dates)} 个日期")
    if dates and (dates[0] != SPEC["start_date"] or dates[-1] != SPEC["end_date"]):
        errors.append(f"日期范围不符：期望 {SPEC['start_date']}~{SPEC['end_date']}，实际 {dates[0]}~{dates[-1]}")
    bad_days = {d: n for d, n in per_day.items() if n != len(SPEC["products"])}
    if bad_days:
        errors.append(f"并非每天都是 {len(SPEC['products'])} 个商品：{dict(list(bad_days.items())[:5])}")
    codes = sorted({r[2] for r in norm})
    if codes != SPEC["products"]:
        errors.append(f"商品范围不符：{codes}")
    if len(norm) != len(dates) * len(SPEC["products"]):
        errors.append(f"行数应为 {len(dates)}×{len(SPEC['products'])}={len(dates)*len(SPEC['products'])}，实际 {len(norm)}")
    for r in norm:
        try:
            if int(r[6]) < 0 or int(r[7]) < 0 or Decimal(r[8]) < 0:
                raise ValueError
        except Exception:
            errors.append(f"存在非法数值行：{r[:3]} sales_qty={r[6]} order_count={r[7]} sales_amount={r[8]}")
            break
    if errors:
        raise SystemExit("数据集结构校验失败：\n  - " + "\n  - ".join(errors))
    return norm, dates


def _days_between(a, b):
    return (date.fromisoformat(b) - date.fromisoformat(a)).days


def date_split(dates, test_days):
    """按 sale_date 升序切分：前 N-test_days 天训练，最后 test_days 天测试。"""
    ordered = sorted(dates)
    if test_days <= 0 or test_days >= len(ordered):
        raise ValueError("test_days 非法")
    return ordered[:-test_days], ordered[-test_days:]


def assert_no_leakage(train_dates, test_dates):
    """训练/测试按时间先后、不得交叉或重叠；随机打乱或晚日期进训练集都会报错。"""
    tr, te = list(train_dates), list(test_dates)
    if not tr or not te:
        raise ValueError("训练集或测试集为空")
    if len(set(tr)) != len(tr) or len(set(te)) != len(te):
        raise ValueError("训练集/测试集内部存在重复日期")
    overlap = set(tr) & set(te)
    if overlap:
        raise ValueError(f"训练集与测试集日期重叠：{sorted(overlap)[:5]}")
    if max(tr) >= min(te):
        raise ValueError(f"时间顺序错误：MAX(train)={max(tr)} 不小于 MIN(test)={min(te)}")
    return {"max_train": max(tr), "min_test": min(te)}


def write_csv(path, header, rows):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8-sig", newline="") as fh:
        w = csv.writer(fh, lineterminator="\n")
        w.writerow(header)
        w.writerows(rows)
    return path


def export_dataset(conn, root=ROOT, out_dir=None, test_days=None, feature_sql=None, write_manifest=True):
    """执行 feature SQL → 校验 → 导出 feature/train/test → 写 manifest。返回 manifest dict。"""
    root = Path(root)
    out_dir = Path(out_dir) if out_dir else root / "data"
    test_days = SPEC["test_days"] if test_days is None else test_days
    sql_path, input_mode = pick_feature_sql(root, feature_sql)
    sql_text = sql_path.read_text(encoding="utf-8-sig")
    columns, rows = run_feature_sql(conn, sql_text)
    norm, dates = validate_structure(columns, rows)

    train_dates, test_dates = date_split(dates, test_days)
    assert_no_leakage(train_dates, test_dates)
    train_rows = [r for r in norm if r[0] in set(train_dates)]
    test_rows = [r for r in norm if r[0] in set(test_dates)]
    if len(train_rows) + len(test_rows) != len(norm):
        raise SystemExit("划分后行数不等于总行数")

    paths = {
        "feature_dataset.csv": write_csv(out_dir / "feature_dataset.csv", columns, norm),
        "train.csv": write_csv(out_dir / "train.csv", columns, train_rows),
        "test.csv": write_csv(out_dir / "test.csv", columns, test_rows),
    }
    cur = conn.cursor()
    cur.execute("SELECT DB_NAME(), @@VERSION, CONVERT(varchar(128), SERVERPROPERTY('Collation'))")
    db_name, version, collation = cur.fetchone()
    manifest = {
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "database": db_name,
        "server": SERVER,
        "server_version": " ".join(str(version).split()),
        "collation": collation,
        "input_mode": input_mode,
        "feature_sql": {"path": sql_path.relative_to(root).as_posix(), "sha256": sha256_file(sql_path)},
        "columns": columns,
        "rows_total": len(norm),
        "dates_total": len(dates),
        "date_min": dates[0],
        "date_max": dates[-1],
        "products": len(SPEC["products"]),
        "split": {
            "rule": "按 sale_date 升序，前 %d 天训练、最后 %d 天测试（无随机）" % (len(train_dates), len(test_dates)),
            "train_days": len(train_dates),
            "test_days": len(test_dates),
            "train_date_min": train_dates[0],
            "train_date_max": train_dates[-1],
            "test_date_min": test_dates[0],
            "test_date_max": test_dates[-1],
            "max_train_lt_min_test": max(train_dates) < min(test_dates),
        },
        "rows_train": len(train_rows),
        "rows_test": len(test_rows),
        "files": {
            name: {"rows": csv_row_count(p), "bytes": p.stat().st_size, "sha256": sha256_file(p)}
            for name, p in paths.items()
        },
    }
    if write_manifest:
        mp = out_dir / "export-manifest.json"
        mp.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return manifest


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="执行 feature SQL 并导出/划分第15周销量数据集")
    ap.add_argument("--database", required=True, help="一次性测试库 HeyTeaStoreDB_W15Test_<12hex>")
    ap.add_argument("--out-dir", default=str(ROOT / "data"))
    ap.add_argument("--test-days", type=int, default=SPEC["test_days"])
    ap.add_argument("--feature-sql", default=None, help="默认自动：sql/feature_dataset.sql → baseline/feature_dataset.sql")
    ap.add_argument("--no-manifest", action="store_true")
    args = ap.parse_args()

    conn = connect(args.database)
    try:
        m = export_dataset(conn, out_dir=args.out_dir, test_days=args.test_days,
                           feature_sql=args.feature_sql, write_manifest=not args.no_manifest)
    finally:
        conn.close()
    print(f"input_mode={m['input_mode']} feature_sql={m['feature_sql']['path']}")
    print(f"rows_total={m['rows_total']} dates={m['dates_total']} ({m['date_min']}~{m['date_max']}) products={m['products']}")
    print(f"train={m['rows_train']} ({m['split']['train_date_min']}~{m['split']['train_date_max']})")
    print(f"test={m['rows_test']} ({m['split']['test_date_min']}~{m['split']['test_date_max']})")
    print("max_train_lt_min_test=" + str(m["split"]["max_train_lt_min_test"]).lower())


if __name__ == "__main__":
    main()
