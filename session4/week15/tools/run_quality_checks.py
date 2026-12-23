"""第 15 周（陈建宇）C3：执行质量检查 SQL + 导出文件审计 + 泄漏负例测试。

步骤：
  1. 读取 data/feature_dataset.csv、train.csv、test.csv，校验表头、行数、哈希；
  2. 在测试库同一会话里按 CSV 建临时表 #w15_feature，执行 sql/quality_checks.sql（18 项）；
  3. 审计 train/test 是否按日期先后划分（750/150、无重叠、无交叉、并集=全集）；
  4. 负例测试：随机拆分、测试日期混入训练集、顺序颠倒、日期重叠都必须让
     `assert_no_leakage` 报错；正常切分必须通过；
  5. 写出 result/quality-checks.json。任一检查失败退出码非 0。

只读：临时表只在本次连接内存在，不修改业务表。

用法（在 session4/week15 目录下，使用含 pyodbc 的 venv Python）：
    python tools/run_quality_checks.py --database HeyTeaStoreDB_W15Test_<12hex>
"""
import argparse
import csv
import json
import random
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

from build_dataset import (  # noqa: E402
    EXPECTED_COLUMNS, SPEC, assert_no_leakage, connect, sha256_file,
)

EXPECTED_CHECK_IDS = [f"C{i:02d}" for i in range(1, 19)]

TEMP_DDL = """
CREATE TABLE #w15_feature (
    sale_date      date          NOT NULL,
    product_id     int           NOT NULL,
    product_code   varchar(20)   NOT NULL,
    product_name   nvarchar(50)  NOT NULL,
    category_id    int           NOT NULL,
    price          decimal(10,2) NOT NULL,
    sales_qty      int           NOT NULL,
    order_count    int           NOT NULL,
    sales_amount   decimal(12,2) NOT NULL,
    is_weekend     int           NOT NULL,
    is_holiday     int           NOT NULL,
    holiday_name   nvarchar(20)  NULL
);
"""


def read_csv(path):
    with open(path, encoding="utf-8-sig", newline="") as fh:
        rows = list(csv.reader(fh))
    if not rows:
        raise SystemExit("空文件：" + str(path))
    return rows[0], rows[1:]


def load_temp(conn, feature_csv):
    header, rows = read_csv(feature_csv)
    if header != EXPECTED_COLUMNS:
        raise SystemExit("feature_dataset.csv 表头与口径不一致：" + str(header))
    # CSV 按 data_spec 口径：非节假日 holiday_name 为空字符串，原样装入
    cur = conn.cursor()
    cur.execute(TEMP_DDL)
    cur.fast_executemany = True
    cur.executemany(
        "INSERT INTO #w15_feature (" + ",".join(EXPECTED_COLUMNS) +
        ") VALUES (" + ",".join("?" * len(EXPECTED_COLUMNS)) + ")",
        rows,
    )
    return len(rows)


def run_sql_checks(conn, sql_path):
    cur = conn.cursor()
    cur.execute(Path(sql_path).read_text(encoding="utf-8-sig"))
    while cur.description is None:
        if not cur.nextset():
            raise RuntimeError("quality_checks.sql 没有返回结果集")
    cols = [d[0] for d in cur.description]
    out = []
    for r in cur.fetchall():
        d = dict(zip(cols, r))
        out.append({
            "check_id": d["check_id"],
            "check_name": d["check_name"],
            "expected": d["expected"],
            "actual": d["actual"],
            "pass": bool(d["pass"]),
            "detail": d["detail"],
        })
    ids = [c["check_id"] for c in out]
    if ids != EXPECTED_CHECK_IDS:
        raise RuntimeError(f"检查项集合与预期不一致：{ids}")
    return out


def audit_csv(csv_dir, manifest_path):
    """对导出的三个 CSV 做独立审计（不依赖数据库）。返回 (audit, details)。"""
    csv_dir = Path(csv_dir)
    h_f, feature = read_csv(csv_dir / "feature_dataset.csv")
    h_tr, train = read_csv(csv_dir / "train.csv")
    h_te, test = read_csv(csv_dir / "test.csv")
    audit, info = [], {}

    def add(cid, name, expected, actual, ok):
        audit.append({"check_id": cid, "check_name": name, "expected": expected,
                      "actual": actual, "pass": bool(ok)})

    add("P01", "三个 CSV 表头均为 12 列且顺序一致", "特征：12 列",
        f"feature={len(h_f)} 列，train={len(h_tr)} 列，test={len(h_te)} 列",
        h_f == h_tr == h_te == EXPECTED_COLUMNS)
    add("P02", "行数：feature=900，train=750，test=150", "900 / 750 / 150",
        f"{len(feature)} / {len(train)} / {len(test)}",
        (len(feature), len(train), len(test)) == (900, 750, 150))

    tr_dates = sorted({r[0] for r in train})
    te_dates = sorted({r[0] for r in test})
    all_dates = sorted({r[0] for r in feature})
    info.update({"train_dates": len(tr_dates), "test_dates": len(te_dates),
                 "train_min": tr_dates[0], "train_max": tr_dates[-1],
                 "test_min": te_dates[0], "test_max": te_dates[-1]})
    add("P03", "训练集 75 个日期、测试集 15 个日期", "75 / 15",
        f"{len(tr_dates)} / {len(te_dates)}", (len(tr_dates), len(te_dates)) == (75, 15))
    add("P04", "MAX(train.sale_date) < MIN(test.sale_date)", "严格小于",
        f"{tr_dates[-1]} < {te_dates[0]}", tr_dates[-1] < te_dates[0])
    add("P05", "train 与 test 日期无交集、无交叉", "交集=0",
        f"交集={len(set(tr_dates) & set(te_dates))}",
        not (set(tr_dates) & set(te_dates)) and te_dates[0] > tr_dates[-1])
    add("P06", "train 与 test 并集等于全部 90 个日期且无遗漏", "90 个日期",
        f"并集={len(set(tr_dates) | set(te_dates))}",
        sorted(set(tr_dates) | set(te_dates)) == all_dates and len(all_dates) == 90)
    add("P07", "train ∪ test 逐行等于 feature_dataset（不重不漏）", "等于",
        f"行数 {len(train)}+{len(test)}={len(train) + len(test)}，feature={len(feature)}",
        sorted(train + test) == sorted(feature))
    add("P08", "test 为日期最晚的 15 天连续区间", f"{all_dates[-15]} ~ {all_dates[-1]}",
        f"{te_dates[0]} ~ {te_dates[-1]}", te_dates == all_dates[-15:])
    add("P09", "train 为日期最早的 75 天连续区间", f"{all_dates[0]} ~ {all_dates[-16]}",
        f"{tr_dates[0]} ~ {tr_dates[-1]}", tr_dates == all_dates[:-15])

    manifest_path = Path(manifest_path)
    if manifest_path.is_file():
        m = json.loads(manifest_path.read_text(encoding="utf-8"))
        ok = True
        detail = []
        for name in ("feature_dataset.csv", "train.csv", "test.csv"):
            p = csv_dir / name
            same = m["files"][name]["sha256"] == sha256_file(p)
            ok = ok and same
            detail.append(f"{name}={'一致' if same else '不一致'}")
        add("P10", "三个 CSV 的 sha256 与 export-manifest.json 一致", "全部一致",
            "；".join(detail), ok)
        info["manifest_input_mode"] = m.get("input_mode")
        info["feature_sql"] = m.get("feature_sql")
    else:
        add("P10", "存在 export-manifest.json 且哈希一致", "存在", "缺失", False)
    return audit, info


def leakage_tests(dates):
    """负例测试：随机拆分 / 测试日期混入训练 / 顺序颠倒 / 日期重叠必须报错。"""
    dates = sorted(dates)
    results = []

    def run(case, tr, te, expect_raise):
        try:
            assert_no_leakage(tr, te)
            raised = False
            msg = "未报错"
        except ValueError as e:
            raised = True
            msg = str(e)
        ok = raised == expect_raise
        results.append({"case": case, "expect": "报错" if expect_raise else "通过",
                        "actual": "报错" if raised else "通过", "message": msg, "pass": ok})

    tr0, te0 = dates[:-15], dates[-15:]
    run("正常按日期切分（前 75 天 / 后 15 天）", tr0, te0, False)

    shuffled = dates[:]
    random.Random(2026).shuffle(shuffled)
    run("随机拆分（shuffle 后前 75 天作 train）", sorted(shuffled[:75]), sorted(shuffled[75:]), True)
    run("测试集最晚一天混入训练集（未来日期泄漏）", tr0 + [te0[-1]], te0[:-1], True)
    run("train 与 test 顺序颠倒", te0, tr0, True)
    run("train 与 test 存在日期重叠", tr0 + [te0[0]], te0, True)
    return results


def run_checks(conn, csv_dir=None, sql_path=None, manifest_path=None):
    root = ROOT
    csv_dir = Path(csv_dir) if csv_dir else root / "data"
    sql_path = Path(sql_path) if sql_path else root / "sql" / "quality_checks.sql"
    manifest_path = Path(manifest_path) if manifest_path else csv_dir / "export-manifest.json"

    n_loaded = load_temp(conn, csv_dir / "feature_dataset.csv")
    checks = run_sql_checks(conn, sql_path)
    audit, info = audit_csv(csv_dir, manifest_path)
    dates = [d for d in sorted({r[0] for r in read_csv(csv_dir / "feature_dataset.csv")[1]})]
    neg = leakage_tests(dates)

    cur = conn.cursor()
    cur.execute("SELECT DB_NAME(), @@VERSION, CONVERT(varchar(128), SERVERPROPERTY('Collation'))")
    db_name, version, collation = cur.fetchone()

    passed_sql = sum(1 for c in checks if c["pass"])
    passed_csv = sum(1 for c in audit if c["pass"])
    passed_neg = sum(1 for c in neg if c["pass"])
    all_passed = (passed_sql == len(checks) and passed_csv == len(audit)
                  and passed_neg == len(neg))
    evidence = {
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "database": db_name,
        "server_version": " ".join(str(version).split()),
        "collation": collation,
        "csv_dir": csv_dir.relative_to(root).as_posix() if csv_dir.is_absolute() and root in csv_dir.parents
                   else str(csv_dir),
        "quality_sql": {"path": sql_path.name, "sha256": sha256_file(sql_path)},
        "feature_csv": {"path": "feature_dataset.csv",
                        "rows_loaded_into_temp": n_loaded,
                        "sha256": sha256_file(csv_dir / "feature_dataset.csv")},
        "checks": checks,
        "csv_audit": audit,
        "csv_info": info,
        "leakage_tests": neg,
        "summary": {
            "sql_checks_total": len(checks), "sql_checks_passed": passed_sql,
            "csv_checks_total": len(audit), "csv_checks_passed": passed_csv,
            "leakage_tests_total": len(neg), "leakage_tests_passed": passed_neg,
            "all_passed": all_passed,
        },
    }
    return evidence


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="执行第15周质量检查并写证据 JSON")
    ap.add_argument("--database", required=True, help="一次性测试库 HeyTeaStoreDB_W15Test_<12hex>")
    ap.add_argument("--csv-dir", default=str(ROOT / "data"))
    ap.add_argument("--sql", default=str(ROOT / "sql" / "quality_checks.sql"))
    ap.add_argument("--out", default=str(ROOT / "result" / "quality-checks.json"))
    args = ap.parse_args()

    conn = connect(args.database)
    try:
        ev = run_checks(conn, args.csv_dir, args.sql)
    finally:
        conn.close()
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(ev, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    for c in ev["checks"]:
        print(f"{c['check_id']} {'PASS' if c['pass'] else 'FAIL'} {c['check_name']} | {c['actual']}")
    for c in ev["csv_audit"]:
        print(f"{c['check_id']} {'PASS' if c['pass'] else 'FAIL'} {c['check_name']} | {c['actual']}")
    for c in ev["leakage_tests"]:
        print(f"L   {'PASS' if c['pass'] else 'FAIL'} {c['case']} -> {c['actual']}")
    s = ev["summary"]
    print(f"summary: sql {s['sql_checks_passed']}/{s['sql_checks_total']}, "
          f"csv {s['csv_checks_passed']}/{s['csv_checks_total']}, "
          f"leakage {s['leakage_tests_passed']}/{s['leakage_tests_total']}, "
          f"all_passed={s['all_passed']}")
    print("evidence:", out)
    return 0 if ev["summary"]["all_passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
