"""把测试库实际执行结果渲染成截图（库名 + 查询 + 结果，不只截结果网格）。

输入：第14周结果/execution-evidence.json、第14周结果/judgments.json、questions.json、output 原文。
输出：screenshots/*.png 与 screenshots/_html/*.html（HTML 为可复现源）。
依赖：Pillow（裁掉底部空白）与 Chrome/Edge 无头模式；不连接数据库。
"""
import html
import json
import subprocess
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "第14周结果"
SHOTS = ROOT / "screenshots"
BROWSER = next((p for p in (r"C:/Program Files/Google/Chrome/Application/chrome.exe",
                            r"C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe")
                if Path(p).exists()), None)

SPECS = [
    ("01_首轮_Q13_Markdown围栏语法错误", "首轮代表性错误：模型输出被 Markdown 代码围栏包住，直接执行报 102", [
        ("round1", "Q13", "首轮 · 模型原文（含 ```sql 围栏）", "首轮 Q13：未通过 · SQL Server 语法错误（102）"),
        ("reference", "Q13", "参考 SQL（expected_checks.sql）", "正确结果：渠道 + 平均实收金额，两位小数"),
    ]),
    ("02_首轮_Q08_INNER_JOIN漏掉非会员订单", "首轮代表性业务错误：INNER JOIN member 把会员为空的 3 笔高额订单滤掉", [
        ("round1", "Q08", "首轮 · 模型原文", "首轮 Q08：未通过 · 连接条件错误（漏非会员订单）"),
        ("reference", "Q08", "参考 SQL（expected_checks.sql）", "正确结果：会员列为空的行保留"),
    ]),
    ("03_二轮_Q08_LEFT_JOIN后正确", "提示优化后（prompt_v2）正确结果：LEFT JOIN + 次级排序，前五笔与参考一致", [
        ("round2", "Q08", "第二轮 · 模型原文", "第二轮 Q08：通过"),
        ("reference", "Q08", "参考 SQL（expected_checks.sql）", "正确结果：149.00 / 134.00 / 122.00 / 121.00 / 105.00"),
    ]),
    ("04_对比_Q03_首轮对二轮错", "“首轮对、二轮错”对比：二轮把业务单号当成内部 order_id（0 行），还换成了商品现价", [
        ("round1", "Q03", "首轮 · 模型原文", "首轮 Q03：通过"),
        ("round2", "Q03", "第二轮 · 模型原文", "第二轮 Q03：未通过 · 业务含义理解错误（order_no 误作 order_id）"),
        ("reference", "Q03", "参考 SQL（expected_checks.sql）", "正确结果：2 行明细，单价 32.00"),
    ]),
    ("05_对比_Q13_首轮错二轮对", "“首轮错、二轮对”对比：二轮去掉围栏、按 source 分组求均值", [
        ("round1", "Q13", "首轮 · 模型原文", "首轮 Q13：未通过 · SQL Server 语法错误（102）"),
        ("round2", "Q13", "第二轮 · 模型原文", "第二轮 Q13：通过（列名“店到”为笔误）"),
        ("reference", "Q13", "参考 SQL（expected_checks.sql）", "正确结果：到店 64.08、外卖 62.78"),
    ]),
    ("06_首轮_Q09_分组键与日期边界错误", "首轮代表性错误：分组键算成“上月最后一天同一时刻”，且 BETWEEN 漏掉 9-13 当天", [
        ("round1", "Q09", "首轮 · 模型原文", "首轮 Q09：未通过 · 日期边界错误 + 粒度错误"),
        ("reference", "Q09", "参考 SQL（expected_checks.sql）", "正确结果：7 个自然日、每天一行"),
    ]),
]

CSS = """
* { box-sizing: border-box; }
body { margin: 0; background: #eef1f5; font-family: "Microsoft YaHei UI", "Microsoft YaHei", "Segoe UI", sans-serif;
       color: #1b2430; -webkit-font-smoothing: antialiased; }
.page { padding: 22px 26px 26px; width: 1280px; }
.banner { background: #0f2a43; color: #e8f1fa; border-radius: 10px; padding: 14px 18px; margin-bottom: 16px; }
.banner .t1 { font-size: 19px; font-weight: 700; letter-spacing: .2px; }
.banner .t2 { margin-top: 6px; font-size: 13px; color: #a9c4dc; }
.banner code { font-family: Consolas, "Cascadia Mono", monospace; color: #ffe9a8; }
.pane { background: #ffffff; border: 1px solid #d3dbe4; border-radius: 10px; margin-bottom: 16px; overflow: hidden;
        box-shadow: 0 1px 2px rgba(15,42,67,.06); }
.pane .head { display: flex; align-items: center; justify-content: space-between; padding: 9px 14px;
              background: #f4f7fa; border-bottom: 1px solid #dde5ed; }
.pane .head .who { font-size: 14px; font-weight: 700; color: #16324a; }
.pane .head .db { font-size: 12px; color: #5b6b7c; font-family: Consolas, "Cascadia Mono", monospace; }
.sql { margin: 0; padding: 12px 16px; background: #fbfcfe; font-family: Consolas, "Cascadia Mono", "Courier New", monospace;
       font-size: 13.5px; line-height: 1.5; color: #10263a; white-space: pre-wrap; word-break: break-word;
       border-bottom: 1px solid #e3e9ef; }
.status { padding: 8px 14px; font-size: 13px; font-weight: 700; }
.ok { background: #e8f6ec; color: #146c33; border-bottom: 1px solid #cfe9d6; }
.bad { background: #fdecec; color: #a01b1b; border-bottom: 1px solid #f3c9c9; }
.err { margin: 12px 16px 14px; padding: 10px 12px; border-radius: 6px; background: #fff3f3; border: 1px solid #efc4c4;
       color: #8f1717; font-family: Consolas, "Cascadia Mono", monospace; font-size: 13px; white-space: pre-wrap; }
table { border-collapse: collapse; margin: 12px 16px 16px; font-size: 13px; }
th { background: #edf3f9; color: #16324a; text-align: left; padding: 6px 12px; border: 1px solid #c9d6e3; white-space: nowrap; }
td { padding: 5px 12px; border: 1px solid #d7e0e9; font-family: Consolas, "Cascadia Mono", monospace; white-space: nowrap; }
tr:nth-child(even) td { background: #fafcfe; }
td.null { color: #8a97a6; font-style: italic; }
.meta { margin: 10px 16px 14px; font-size: 12px; color: #5b6b7c; }
.foot { margin-top: 4px; font-size: 12px; color: #5b6b7c; line-height: 1.6; }
.judge { display: inline-block; margin: 10px 16px 0; padding: 4px 10px; border-radius: 12px; font-size: 12.5px; font-weight: 700; }
.judge.ok { background: #e2f4e8; color: #146c33; border: 1px solid #bfe3ca; }
.judge.bad { background: #fdecec; color: #a01b1b; border: 1px solid #f0c4c4; }
"""


def esc(s):
    return html.escape(str(s), quote=False)


def result_block(kind, qid, ev):
    if kind == "reference":
        r = ev["questions"][qid]["reference"]
    else:
        r = ev["questions"][qid][kind]
    if not r.get("ok"):
        num = r.get("error_number")
        return (f'<div class="status bad">✗ 执行失败 · 错误号 {esc(num)} · SQLSTATE {esc(r.get("sqlstate"))}</div>'
                f'<div class="err">{esc(r.get("error"))}</div>')
    rows = r["rows"]
    head = "".join(f"<th>{esc(c)}</th>" for c in r["columns"])
    body = []
    for row in rows[:12]:
        tds = []
        for v in row:
            if v is None:
                tds.append('<td class="null">NULL</td>')
            else:
                tds.append(f"<td>{esc(v)}</td>")
        body.append("<tr>" + "".join(tds) + "</tr>")
    more = f'<div class="meta">仅显示前 12 行，共 {len(rows)} 行</div>' if len(rows) > 12 else ""
    return (f'<div class="status ok">✓ 执行成功 · 返回 {r["row_count"] if r.get("row_count") is not None else len(rows)} 行</div>'
            f'<table><thead><tr>{head}</tr></thead><tbody>{"".join(body)}</tbody></table>{more}')


def pane_html(kind, qid, label, verdict, ev, raw_sql, qtext):
    sql = raw_sql if kind != "reference" else ev["questions"][qid]["_reference_sql"]
    ok = verdict.startswith("通过") or verdict.startswith("正确")
    cls = "ok" if ok else "bad"
    mark = "✓" if ok else "✗"
    return (f'<div class="pane">'
            f'<div class="head"><span class="who">{esc(label)} · {esc(qid)}</span>'
            f'<span class="db">数据库 {esc(ev["database"])} @ {esc(ev["server_version"].split(" (")[0])}</span></div>'
            f'<pre class="sql">{esc(sql)}</pre>'
            f'{result_block(kind, qid, ev)}'
            f'<div class="judge {cls}">{mark} {esc(verdict)}</div>'
            f'<div class="meta">题目：{esc(qtext)}</div>'
            f'</div>')


def main():
    if not BROWSER:
        raise SystemExit("未找到 Chrome/Edge，请检查脚本开头 BROWSER 中的安装路径")
    ev = json.loads((OUT / "execution-evidence.json").read_text(encoding="utf8"))
    qs = {q["id"]: q for q in json.loads((ROOT / "questions.json").read_text(encoding="utf8"))}
    for qid, q in qs.items():
        ev["questions"][qid]["_reference_sql"] = q["verification_sql"]
    html_dir = SHOTS / "_html"
    html_dir.mkdir(parents=True, exist_ok=True)
    banner = ('<div class="banner"><div class="t1">第 14 周 · 自然语言转 SQL · 测试库实际执行记录</div>'
              f'<div class="t2">数据库：<code>{esc(ev["database"])}</code>（一次性测试库，执行后已删除）　|　'
              f'实例：<code>lpc:.\\SQLEXPRESS</code>　|　{esc(ev["server_version"])}　|　'
              f'排序规则 {esc(ev["collation"])}　|　执行时间(UTC) {esc(ev["time_utc"][:19])}Z　|　'
              f'只读用户 + 结束回滚</div></div>')
    for fname, desc, panes in SPECS:
        parts = []
        for kind, qid, label, verdict in panes:
            if kind == "reference":
                sql = ""
            else:
                folder = ROOT / "output" / kind / ev["runs"][kind]["run_id"]
                sql = (folder / f"{qid}.sql").read_text(encoding="utf8").rstrip("\n")
            parts.append(pane_html(kind, qid, label, verdict, ev, sql, qs[qid]["question"]))
        doc = (f'<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"><title>{esc(fname)}</title>'
               f'<style>{CSS}</style></head><body><div class="page">{banner}{"".join(parts)}'
               f'<div class="foot">说明：{esc(desc)}。以上 SQL 均为模型原文（未改写），在测试库以只读用户实际执行；'
               f'参考 SQL 来自 expected_checks.sql。截图由 tools/make_screenshots.py 依据 execution-evidence.json 生成。</div>'
               f'</div></body></html>')
        hp = html_dir / (fname + ".html")
        hp.write_text(doc, encoding="utf8")
        png = SHOTS / (fname + ".png")
        tmp = SHOTS / (fname + "_full.png")
        url = hp.resolve().as_uri()
        subprocess.run([BROWSER, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                        "--force-device-scale-factor=1.6", "--window-size=1280,4200",
                        "--screenshot=" + str(tmp), url], check=True, timeout=120,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        img = Image.open(tmp).convert("RGB")
        # 裁掉底部与右侧空白，保留 12px 边距
        px = img.load()
        w, h = img.size
        bg = px[w - 5, h - 5]
        bottom = h - 1
        while bottom > 0:
            row_same = all(px[x, bottom] == bg for x in range(0, w, 4))
            if not row_same:
                break
            bottom -= 1
        right = w - 1
        while right > 0:
            col_same = all(px[right, y] == bg for y in range(0, bottom + 1, 4))
            if not col_same:
                break
            right -= 1
        img.crop((0, 0, min(w, right + 14), min(h, bottom + 16))).save(png, optimize=True)
        tmp.unlink()
        print("saved", png.name, img.size)


if __name__ == "__main__":
    sys.exit(main())
