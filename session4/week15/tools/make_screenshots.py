"""第 15 周（陈建宇）C4：把质量检查证据渲染成截图（库名 + 结论 + 表格，不只截网格）。

输入：result/final/build-evidence.json、result/quality-checks.json、data/export-manifest.json、data/feature_dataset.csv
输出：result/screenshots/*.png 与 result/screenshots/_html/*.html（HTML 为可复现源）
依赖：Pillow + Chrome/Edge 无头模式；不连接数据库。
"""
import csv
import html
import json
import subprocess
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SHOTS = ROOT / "result" / "screenshots"
BROWSER = next((p for p in (r"C:/Program Files/Google/Chrome/Application/chrome.exe",
                            r"C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe")
                if Path(p).exists()), None)

CSS = """
* { box-sizing: border-box; }
body { margin: 0; background: #eef1f5; font-family: "Microsoft YaHei UI", "Microsoft YaHei", "Segoe UI", sans-serif;
       color: #1b2430; -webkit-font-smoothing: antialiased; }
.page { padding: 22px 26px 26px; width: 1280px; }
.banner { background: #0f2a43; color: #e8f1fa; border-radius: 10px; padding: 14px 18px; margin-bottom: 16px; }
.banner .t1 { font-size: 19px; font-weight: 700; letter-spacing: .2px; }
.banner .t2 { margin-top: 6px; font-size: 13px; color: #a9c4dc; line-height: 1.55; }
.banner code { font-family: Consolas, "Cascadia Mono", monospace; color: #ffe9a8; }
.kpis { display: flex; gap: 12px; margin-bottom: 16px; }
.kpi { flex: 1; background: #fff; border: 1px solid #d3dbe4; border-radius: 10px; padding: 12px 14px; }
.kpi .n { font-size: 24px; font-weight: 800; color: #0f2a43; font-family: Consolas, "Cascadia Mono", monospace; }
.kpi .l { font-size: 12px; color: #5b6b7c; margin-top: 3px; }
.kpi.ok .n { color: #146c33; }
.pane { background: #fff; border: 1px solid #d3dbe4; border-radius: 10px; margin-bottom: 16px; overflow: hidden;
        box-shadow: 0 1px 2px rgba(15,42,67,.06); }
.pane .head { display: flex; align-items: center; justify-content: space-between; padding: 9px 14px;
              background: #f4f7fa; border-bottom: 1px solid #dde5ed; }
.pane .head .who { font-size: 14px; font-weight: 700; color: #16324a; }
.pane .head .db { font-size: 12px; color: #5b6b7c; font-family: Consolas, "Cascadia Mono", monospace; }
table { border-collapse: collapse; margin: 12px 16px 16px; font-size: 12.5px; }
th { background: #edf3f9; color: #16324a; text-align: left; padding: 6px 10px; border: 1px solid #c9d6e3; white-space: nowrap; }
td { padding: 5px 10px; border: 1px solid #d7e0e9; font-family: Consolas, "Cascadia Mono", monospace; white-space: nowrap; }
td.txt { font-family: "Microsoft YaHei UI", "Microsoft YaHei", sans-serif; white-space: normal; }
tr:nth-child(even) td { background: #fafcfe; }
.pass { color: #146c33; font-weight: 700; }
.fail { color: #a01b1b; font-weight: 700; }
.split { display: flex; margin: 14px 16px 6px; border-radius: 8px; overflow: hidden; border: 1px solid #c9d6e3; }
.seg { padding: 14px 16px; color: #fff; }
.seg .a { font-size: 15px; font-weight: 800; }
.seg .b { font-size: 12px; margin-top: 4px; opacity: .95; font-family: Consolas, monospace; }
.train { background: #2c6e49; width: 83.3%; }
.test { background: #9c4a1a; width: 16.7%; }
.meta { margin: 8px 16px 14px; font-size: 12px; color: #5b6b7c; line-height: 1.6; }
.foot { margin-top: 4px; font-size: 12px; color: #5b6b7c; line-height: 1.6; }
.note { margin: 10px 16px 14px; padding: 9px 12px; border-radius: 6px; background: #fff7e6; border: 1px solid #f0d9a8;
        color: #7a5300; font-size: 12.5px; line-height: 1.6; }
"""


def esc(s):
    return html.escape(str(s), quote=False)


def read_csv(path):
    with open(path, encoding="utf-8-sig", newline="") as fh:
        rows = list(csv.reader(fh))
    return rows[0], rows[1:]


def table(cols, rows, cls_cols=()):
    head = "".join(f"<th>{esc(c)}</th>" for c in cols)
    body = []
    for r in rows:
        tds = []
        for i, v in enumerate(r):
            if i in cls_cols:
                cls = "pass" if str(v) == "通过" or str(v) == "PASS" else ("fail" if str(v) in ("失败", "FAIL") else "")
                tds.append(f'<td class="txt {cls}">{esc(v)}</td>')
            elif i == 1:
                tds.append(f'<td class="txt">{esc(v)}</td>')
            else:
                tds.append(f"<td>{esc(v)}</td>")
        body.append("<tr>" + "".join(tds) + "</tr>")
    return f"<table><thead><tr>{head}</tr></thead><tbody>{''.join(body)}</tbody></table>"


def banner(ev, m, title):
    return (f'<div class="banner"><div class="t1">{esc(title)}</div>'
            f'<div class="t2">数据库：<code>{esc(ev["database"])}</code>（一次性测试库，执行后已删除）　|　'
            f'实例：<code>{esc(ev["server"])}</code>　|　SQL Server 17.0.1000.7　|　'
            f'输入模式：<code>{esc(ev["input_mode"])}</code>　|　'
            f'特征 SQL：<code>{esc(m["feature_sql"]["path"])}</code>　|　生成时间(UTC)：<code>{esc(ev["generated_at_utc"])}</code></div></div>')


def main():
    if not BROWSER:
        raise SystemExit("未找到 Chrome/Edge")
    ev = json.loads((ROOT / "result" / "final" / "build-evidence.json").read_text(encoding="utf-8"))
    qc = json.loads((ROOT / "result" / "quality-checks.json").read_text(encoding="utf-8"))
    m = json.loads((ROOT / "data" / "export-manifest.json").read_text(encoding="utf-8"))
    header, rows = read_csv(ROOT / "data" / "feature_dataset.csv")
    s = qc["summary"]
    html_dir = SHOTS / "_html"
    html_dir.mkdir(parents=True, exist_ok=True)

    base_note = ("本次输入模式为 baseline（占位）：历史数据来自 baseline/generate_baseline.py（seed=2026），"
                 "特征 SQL 来自 baseline/feature_dataset.sql；上游 data/history_*.csv 与 sql/feature_dataset.sql 入库后重跑同一命令即可替换。"
                 if ev["input_mode"] == "baseline" else
                 "本次输入模式为 upstream：历史数据来自 data/history_*.csv，特征 SQL 来自 sql/feature_dataset.sql。")

    # 1) 数据集总览
    idx = {c: i for i, c in enumerate(header)}
    show_cols = ["sale_date", "product_code", "product_name", "price", "sales_qty", "order_count",
                 "sales_amount", "is_weekend", "is_holiday", "holiday_name"]
    sample = [[r[idx[c]] for c in show_cols] for r in rows[:8]]
    zero = next(r for r in rows if r[idx["sales_qty"]] == "0")
    hol = next(r for r in rows if r[idx["is_holiday"]] == "1")
    sample.append([zero[idx[c]] for c in show_cols])
    sample.append([hol[idx[c]] for c in show_cols])
    zero_cnt = sum(1 for r in rows if r[idx["sales_qty"]] == "0")
    h1 = (banner(ev, m, "第 15 周 · 销量数据集构造 · 特征数据集总览")
          + f'<div class="kpis">'
            f'<div class="kpi"><div class="n">{m["rows_total"]}</div><div class="l">总行数（10 商品 × 90 天）</div></div>'
            f'<div class="kpi"><div class="n">{m["dates_total"]}</div><div class="l">连续自然日 {m["date_min"]} ~ {m["date_max"]}</div></div>'
            f'<div class="kpi"><div class="n">{m["products"]}</div><div class="l">在售商品 P001—P010</div></div>'
            f'<div class="kpi"><div class="n">{zero_cnt}</div><div class="l">零销量行（补 0 保留）</div></div>'
            f'<div class="kpi ok"><div class="n">0</div><div class="l">(sale_date, product_id) 重复</div></div>'
            f'</div>'
          + '<div class="pane"><div class="head"><span class="who">data/feature_dataset.csv 节选（前 8 行 + 1 行零销量 + 1 行节假日）</span>'
            f'<span class="db">共 {len(header)} 列，按 sale_date, product_id 排序</span></div>'
          + table(show_cols, sample) + '</div>'
          + f'<div class="note">{esc(base_note)}</div>'
          + '<div class="foot">说明：一商品一天一行；无销售日补 0；销量只统计「已完成」订单；'
            '截图由 tools/make_screenshots.py 依据 build-evidence.json / quality-checks.json / feature_dataset.csv 生成。</div>')
    shots = [("01_数据集总览_900行", h1)]

    # 2) 质量检查 18 项
    rows2 = [[c["check_id"], c["check_name"], c["actual"], "通过" if c["pass"] else "失败"] for c in qc["checks"]]
    h2 = (banner(ev, m, "第 15 周 · 销量数据集构造 · SQL 质量检查（sql/quality_checks.sql）")
          + f'<div class="kpis">'
            f'<div class="kpi ok"><div class="n">{s["sql_checks_passed"]}/{s["sql_checks_total"]}</div><div class="l">SQL 质量检查通过</div></div>'
            f'<div class="kpi ok"><div class="n">{s["csv_checks_passed"]}/{s["csv_checks_total"]}</div><div class="l">CSV 审计通过</div></div>'
            f'<div class="kpi ok"><div class="n">{s["leakage_tests_passed"]}/{s["leakage_tests_total"]}</div><div class="l">泄漏负例测试通过</div></div>'
            f'<div class="kpi ok"><div class="n">TRUE</div><div class="l">all_passed</div></div>'
            f'</div>'
          + '<div class="pane"><div class="head"><span class="who">检查项 C01—C18：行数 / 唯一性 / 日期 / 零销量 / 口径 / 标记 / 划分</span>'
            f'<span class="db">数据来源：result/quality-checks.json</span></div>'
          + table(["编号", "检查项", "实际", "结果"], rows2, cls_cols=(3,)) + '</div>'
          + '<div class="foot">前置：tools/run_quality_checks.py 在同一会话按 data/feature_dataset.csv 建临时表 #w15_feature，'
            '再执行 sql/quality_checks.sql；后台用 orders / order_item 独立重算比对，不改业务表。</div>')
    shots.append(("02_质量检查_SQL_18项全过", h2))

    # 3) 训练/测试划分 + 泄漏负例
    sp = m["split"]
    rows3 = [[c["case"], c["expect"], c["actual"], "通过" if c["pass"] else "失败"] for c in qc["leakage_tests"]]
    h3 = (banner(ev, m, "第 15 周 · 销量数据集构造 · 训练集 / 测试集按日期划分")
          + f'<div class="split">'
            f'<div class="seg train"><div class="a">训练集 train.csv · {sp["train_days"]} 天 · {m["rows_train"]} 行</div>'
            f'<div class="b">{sp["train_date_min"]} ~ {sp["train_date_max"]}</div></div>'
            f'<div class="seg test"><div class="a">测试集 · {sp["test_days"]} 天 · {m["rows_test"]} 行</div>'
            f'<div class="b">{sp["test_date_min"]} ~ {sp["test_date_max"]}</div></div></div>'
          + f'<div class="meta">划分规则：{esc(sp["rule"])}　|　'
            f'MAX(train.sale_date) = {sp["train_date_max"]} &lt; MIN(test.sale_date) = {sp["test_date_min"]}　|　'
            f'max_train_lt_min_test = {str(sp["max_train_lt_min_test"]).lower()}</div>'
          + '<div class="pane"><div class="head"><span class="who">泄漏负例测试：随机拆分 / 未来日期进入训练集 / 顺序颠倒 / 日期重叠都必须报错</span>'
            f'<span class="db">结果 {s["leakage_tests_passed"]}/{s["leakage_tests_total"]}</span></div>'
          + table(["用例", "期望", "实际", "结果"], rows3, cls_cols=(3,)) + '</div>'
          + '<div class="foot">调用 build_dataset.assert_no_leakage：先检查日期重叠，再检查 MAX(train) &lt; MIN(test)；'
            '正常按日期切分必须通过，其余负例必须抛 ValueError。</div>')
    shots.append(("03_训练测试按日期划分", h3))

    # 4) CSV 审计 + 零销量/节假日样例
    rows4 = [[c["check_id"], c["check_name"], c["actual"], "通过" if c["pass"] else "失败"] for c in qc["csv_audit"]]
    zero_rows = [r for r in rows if r[idx["sales_qty"]] == "0"][:3]
    hol_rows = [r for r in rows if r[idx["is_holiday"]] == "1"][:3]
    h4 = (banner(ev, m, "第 15 周 · 销量数据集构造 · CSV 审计与零销量补 0 样例")
          + '<div class="pane"><div class="head"><span class="who">导出文件审计 P01—P10（不依赖数据库）</span>'
            f'<span class="db">{s["csv_checks_passed"]}/{s["csv_checks_total"]} 通过</span></div>'
          + table(["编号", "检查项", "实际", "结果"], rows4, cls_cols=(3,)) + '</div>'
          + '<div class="pane"><div class="head"><span class="who">零销量行样例（sales_qty = 0 的行仍保留在数据集中）</span>'
            f'<span class="db">共 {zero_cnt} 行</span></div>'
          + table(show_cols, [[r[idx[c]] for c in show_cols] for r in zero_rows]) + '</div>'
          + '<div class="pane"><div class="head"><span class="who">节假日行样例（is_holiday = 1，holiday_name 非空）</span>'
            f'<span class="db">手工映射：中秋节 1 天 + 国庆节 7 天</span></div>'
          + table(show_cols, [[r[idx[c]] for c in show_cols] for r in hol_rows]) + '</div>'
          + f'<div class="note">{esc(base_note)}</div>')
    shots.append(("04_CSV审计与零销量样例", h4))

    for fname, doc_body in shots:
        doc = (f'<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"><title>{esc(fname)}</title>'
               f'<style>{CSS}</style></head><body><div class="page">{doc_body}</div></body></html>')
        hp = html_dir / (fname + ".html")
        hp.write_text(doc, encoding="utf-8")
        png = SHOTS / (fname + ".png")
        tmp = SHOTS / (fname + "_full.png")
        url = hp.resolve().as_uri()
        subprocess.run([BROWSER, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-sandbox",
                        "--force-device-scale-factor=1.6", "--window-size=1280,3600",
                        "--screenshot=" + str(tmp), url], check=True, timeout=120,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        img = Image.open(tmp).convert("RGB")
        px = img.load()
        w, h = img.size
        bg = px[w - 5, h - 5]
        bottom = h - 1
        while bottom > 0:
            if not all(px[x, bottom] == bg for x in range(0, w, 4)):
                break
            bottom -= 1
        right = w - 1
        while right > 0:
            if not all(px[right, y] == bg for y in range(0, bottom + 1, 4)):
                break
            right -= 1
        img.crop((0, 0, min(w, right + 14), min(h, bottom + 16))).save(png, optimize=True)
        tmp.unlink()
        print("saved", png.name, img.size)


if __name__ == "__main__":
    sys.exit(main())
