"""第 14 周（陈建宇）两轮生成 SQL 的测试库执行校验。

只读约束：只允许 HeyTeaStoreDB_W2Test_<12hex> 一次性测试库；
所有语句在临时只读数据库用户下执行，执行结束整体 ROLLBACK，不留任何授权。

用法（在 session4/week14 目录下）：
    python tools/eval_rounds.py HeyTeaStoreDB_W2Test_xxxxxxxxxxxx [--round1 首轮编号 --round2 二轮编号] [--out 新文件]
"""
import argparse
import hashlib
import json
import re
import uuid
from datetime import datetime, timezone
from pathlib import Path

import pyodbc

ROOT = Path(__file__).resolve().parents[1]
SERVER = r"lpc:.\SQLEXPRESS"
TABLES = ("orders", "order_item", "member", "product", "category",
          "material", "material_batch", "inventory")
FORBIDDEN = re.compile(
    r"\b(INSERT|UPDATE|DELETE|MERGE|DROP|ALTER|CREATE|TRUNCATE|EXEC|EXECUTE|GRANT|"
    r"REVOKE|DENY|BACKUP|RESTORE|INTO|OPENROWSET|OPENDATASOURCE|BULK|WRITETEXT|"
    r"UPDATETEXT|DBCC|SHUTDOWN|KILL|WAITFOR|OPENQUERY|USE|SET|DECLARE|BEGIN|COMMIT|ROLLBACK|REVERT|GO|PRINT|RAISERROR|THROW|NEXT)\b", re.I)


# 仅支持本实验的单条查询。字符串、标识符与注释按出现顺序识别。
TOKEN = re.compile(r"--[^\r\n]*|/\*.*?\*/|'(?:''|[^'])*'|\[(?:\]\]|[^\]])*\]|"
                   r'"(?:""|[^"])*"', re.S)


def strip_sql(sql):
    def mask(match):
        text = match.group()
        if text.startswith("/*") and "/*" in text[2:]:
            raise ValueError("本实验不接受嵌套注释")
        return " " if text.startswith(("--", "/*")) else " value "
    return TOKEN.sub(mask, sql)


def preflight(sql, label):
    """仅作预筛。仍须逐题复核，并在隔离库只读身份下执行原文。"""
    # Q13 首轮的围栏仅在检查时忽略，原文仍交由 SQL Server 判定语法。
    view = re.fullmatch(r"\s*\x60{3}sql\s*\n(.*?)\n\x60{3}\s*", sql, re.I | re.S)
    skeleton = strip_sql(view.group(1) if view else sql).strip()
    hits = sorted({m.group().upper() for m in FORBIDDEN.finditer(skeleton)})
    if hits:
        raise ValueError(f"{label} 禁止执行的关键字 {hits}")
    body = skeleton.removesuffix(";").strip()
    if (not re.match(r"^(SELECT|WITH)\b", body, re.I) or
            re.search(r"""[;'"[\]\x60]|/\*|\*/""", body)):
        raise ValueError(f"{label} 只接受单条 SELECT 或查询 CTE")
    depth = selects = 0
    for token in re.findall(r"\(|\)|\bSELECT\b", body, re.I):
        if token == "(":
            depth += 1
        elif token == ")":
            depth -= 1
            if depth < 0:
                raise ValueError(f"{label} 括号不匹配")
        elif depth == 0:
            selects += 1
    if depth or selects != 1:
        raise ValueError(f"{label} 需要且仅允许一个顶层 SELECT")


def output_path(requested):
    if requested:
        out = Path(requested)
    else:
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        out = ROOT / ".local" / "reviews" / f"{stamp}-{uuid.uuid4().hex[:8]}" / "execution-evidence.json"
    if out.exists():
        raise FileExistsError(f"保留已有记录，请指定新文件 {out}")
    return out


def save_report(out, report):
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("x", encoding="utf8") as stream:
        json.dump(report, stream, ensure_ascii=False, indent=2, default=str)


def execute(cur, sql):
    try:
        cur.execute(sql)
        fields = [d[0] for d in cur.description] if cur.description else []
        rows = [list(r) for r in cur.fetchmany(201)] if cur.description else []
        extra = bool(cur.nextset()) if cur.description else False
        return {"ok": True, "columns": fields, "rows": rows[:200],
                "row_count": len(rows) if len(rows) <= 200 else ">200",
                "truncated": len(rows) > 200 or extra}
    except pyodbc.Error as err:
        msg = err.args[1] if len(err.args) > 1 else str(err)
        m = re.search(r"\((\d+)\)", msg or "")
        return {"ok": False, "sqlstate": err.args[0] if err.args else None,
                "error_number": int(m.group(1)) if m else None,
                "error": (msg or "").strip().splitlines()[0][:300]}


def load_run(round_no, selected=None):
    folder_root = ROOT / "output" / f"round{round_no}"
    runs = []
    for folder in sorted(folder_root.iterdir()):
        if selected is not None and folder.name != selected:
            continue
        summary = folder / "summary.json"
        if summary.is_file():
            data = json.loads(summary.read_text(encoding="utf8"))
            if data.get("complete") and data["run_id"] == folder.name and data["version"] == round_no:
                runs.append((folder, data))
    if len(runs) != 1:
        raise SystemExit(f"round{round_no} 请用 --round{round_no} 选择一个完整批次，候选 {[r[0].name for r in runs]}")
    return runs[0]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("database")
    ap.add_argument("--out", help="写入新文件，默认保存到 .local/reviews 下的独立目录")
    ap.add_argument("--round1", help="首轮运行目录名")
    ap.add_argument("--round2", help="第二轮运行目录名")
    ap.add_argument("--check-only", action="store_true", help="只校验输入，不连接数据库")
    args = ap.parse_args()
    if not re.fullmatch(r"HeyTeaStoreDB_W2Test_[0-9a-f]{12}", args.database):
        raise SystemExit("只允许一次性测试库 HeyTeaStoreDB_W2Test_<12hex>")

    questions = json.loads((ROOT / "questions.json").read_text(encoding="utf8"))
    qids = [q["id"] for q in questions]
    raw_ref = (ROOT / "expected_checks.sql").read_bytes()
    refs = re.findall(r"^SELECT .+$", raw_ref.decode("utf-8-sig").replace("\r", ""), re.M)
    if len(refs) != 15 or len(qids) != 15:
        raise SystemExit("参考 SQL 与题目必须各 15 条")

    if qids != [f"Q{i:02}" for i in range(1, 16)] or refs != [q["verification_sql"] for q in questions]:
        raise ValueError("核对 SQL 和题库顺序或内容不一致")
    for qid, ref in zip(qids, refs):
        preflight(ref, f"reference {qid}")
    runs = {1: load_run(1, args.round1), 2: load_run(2, args.round2)}
    first, second = runs[1][1], runs[2][1]
    if (second["baseline"] != first["run_id"] or first["prompt_sha256"] == second["prompt_sha256"]
            or any(first[k] != second[k] for k in ("questions_sha256", "schema_sha256", "config"))):
        raise ValueError("两轮批次、模板、题目、模式或配置不符合对照条件")
    question_text = json.dumps({q["id"]: q["question"] for q in questions}, ensure_ascii=False, indent=2)
    schema = (ROOT / "schema_context.md").read_text(encoding="utf-8-sig")
    for text, key in [(question_text, "questions_sha256"), (schema, "schema_sha256")]:
        if hashlib.sha256(text.encode()).hexdigest() != first[key]:
            raise ValueError(f"题库或模式发生变化 {key}")
    sql_text = {}
    for rnd, (folder, summary) in runs.items():
        sql_text[rnd] = {}
        for qid in qids:
            raw = (folder / f"{qid}.sql").read_bytes()
            if hashlib.sha256(raw).hexdigest() != summary["sql_sha256"][qid]:
                raise SystemExit(f"round{rnd} {qid}.sql 与 summary.json 摘要不一致")
            sql_text[rnd][qid] = raw.decode("utf-8-sig")
            preflight(sql_text[rnd][qid], f"round{rnd} {qid}")
    if args.check_only:
        print("两轮配对及 45 条查询预检通过，未连接数据库")
        return
    out = output_path(args.out)
    conn = pyodbc.connect(
        "DRIVER={ODBC Driver 18 for SQL Server};SERVER=" + SERVER + ";DATABASE=" + args.database +
        ";Trusted_Connection=yes;TrustServerCertificate=yes;", timeout=5, autocommit=False)
    try:
        conn.timeout = 15
        cur = conn.cursor()
        db, version, collation = cur.execute(
            "SELECT DB_NAME(), @@VERSION, DATABASEPROPERTYEX(DB_NAME(),'Collation')").fetchone()
        if db != args.database:
            raise SystemExit("连接的库名不正确")
        report = {
            "database": db,
            "server_version": version.splitlines()[0].strip(),
            "collation": collation,
            "time_utc": datetime.now(timezone.utc).isoformat(),
            "tool": "eval_rounds.py（陈建宇，第三棒）",
            "checker": "临时只读用户 w14_eval_ro + SERIALIZABLE + 结束 ROLLBACK",
            "reference_sha256": hashlib.sha256(raw_ref).hexdigest(),
            "runs": {f"round{r}": {"run_id": s["run_id"], "prompt_sha256": s["prompt_sha256"],
                                   "config": s["config"]} for r, (_, s) in runs.items()},
            "questions": {},
        }
        cur.execute("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE")
        cur.execute("CREATE USER [w14_eval_ro] WITHOUT LOGIN")
        for t in TABLES:
            cur.execute(f"GRANT SELECT ON dbo.[{t}] TO [w14_eval_ro]")
        cur.execute("EXECUTE AS USER = 'w14_eval_ro' WITH NO REVERT")
        for qid, ref in zip(qids, refs):
            item = {"reference": execute(cur, ref)}
            if not item["reference"]["ok"]:
                raise SystemExit(f"参考 SQL {qid} 执行失败：{item['reference']}")
            for rnd in (1, 2):
                sql = sql_text[rnd][qid]
                res = execute(cur, sql)
                item[f"round{rnd}"] = {
                    "sql_sha256": hashlib.sha256(sql.encode("utf-8")).hexdigest(),
                    "static_read_only": True,
                    "forbidden_keywords": [],
                    "statement_count": 1,
                    "executable": res["ok"],
                    **res,
                }
            report["questions"][qid] = item
    finally:
        conn.rollback()
        conn.close()

    save_report(out, report)
    for rnd in (1, 2):
        ex = sum(1 for v in report["questions"].values() if v[f"round{rnd}"]["executable"])
        ro = sum(1 for v in report["questions"].values() if v[f"round{rnd}"]["static_read_only"])
        print(f"round{rnd}: executable {ex}/15, static_read_only {ro}/15")
    print("saved", out)


if __name__ == "__main__":
    main()
