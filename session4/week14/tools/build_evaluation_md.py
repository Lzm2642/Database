"""由 judgments.json + execution-evidence.json + 原始 SQL 生成 evaluation.md（逐题记录）。"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "第14周结果"
LIMIT = 8


def esc(s):
    return str(s).replace("|", "\\|").replace("\n", " ")


def md_table(columns, rows, limit=LIMIT):
    out = ["| " + " | ".join(esc(c) for c in columns) + " |",
           "| " + " | ".join("---" for _ in columns) + " |"]
    for r in rows[:limit]:
        out.append("| " + " | ".join("NULL" if v is None else esc(v) for v in r) + " |")
    if len(rows) > limit:
        out.append(f"\n（仅列前 {limit} 行，共 {len(rows)} 行）")
    return "\n".join(out)


def round_sql(rnd, qid, ev):
    folder = ROOT / "output" / f"round{rnd}" / ev["runs"][f"round{rnd}"]["run_id"]
    return (folder / f"{qid}.sql").read_text(encoding="utf8").rstrip("\n")


def block_for(rnd, qid, ev, judgments, qs):
    e = ev["questions"][qid][f"round{rnd}"]
    j = judgments[qid][f"round{rnd}"]
    verdict = "通过" if j["correct"] else "未通过"
    types = "、".join(j["issue_types"]) if j["issue_types"] else "无"
    sql = round_sql(rnd, qid, ev)
    fence = "````" if "```" in sql else "```"
    parts = [f"**第 {rnd} 轮 SQL（模型原文）**", "", f"{fence}sql", sql, fence, ""]
    if e["executable"]:
        rc = e["row_count"]
        parts.append(f"**第 {rnd} 轮执行结果**：直接执行成功，返回 {rc} 行（{len(e['columns'])} 列）。")
        if e["rows"]:
            parts.append("")
            parts.append(md_table(e["columns"], e["rows"]))
        else:
            parts.append("")
            parts.append("结果集为空（0 行）。")
    else:
        err = str(e.get('error'))
        err_md = f"`` {err.replace('``', '` `')} ``" if '`' in err else f"`{err}`"
        parts.append(f"**第 {rnd} 轮执行结果**：执行失败 —— 错误号 **{e.get('error_number')}**，"
                     f"SQLSTATE `{e.get('sqlstate')}`：{err_md}")
    parts += ["", f"**第 {rnd} 轮判定**：**{verdict}**　问题类型：{types}", "", f"{j['detail']}", ""]
    return "\n".join(parts)


def main():
    ev = json.loads((OUT / "execution-evidence.json").read_text(encoding="utf8"))
    st = json.loads((OUT / "statistics.json").read_text(encoding="utf8"))
    judgments = json.loads((OUT / "judgments.json").read_text(encoding="utf8"))
    qs = {q["id"]: q for q in json.loads((ROOT / "questions.json").read_text(encoding="utf8"))}
    boundary = json.loads((OUT / "boundary-results.json").read_text(encoding="utf8"))

    md = []
    A = md.append
    A("# 第 14 周 · 两轮 SQL 人工检查与评估报告")
    A("")
    A("> 负责人：陈建宇（第三棒）　范围：C1 逐题人工检查与测试库执行、C2 首轮问题类型归纳、C3 两轮对比统计、C4 报告与归档。")
    A("> 输入：黎子木的 15 题（`questions.json`、`expected_checks.*`、`schema_context.md`）；王鹏杰的提示模板（`prompts/prompt_v1.md`、`prompt_v2.md`）与两轮生成产物（`output/round1/`、`output/round2/`）。")
    A("> 配套文件：`results.csv`（逐题结构化结果）、`screenshots/`（代表截图）、`第14周结果/`（证据 JSON 与复现说明）。")
    A("")
    A("## 一、环境、步骤与判定口径")
    A("")
    A("| 项 | 内容 |")
    A("| --- | --- |")
    A(f"| 测试库 | `{ev['database']}`（一次性，执行完已删除；由 `session3/week12/tools/verify_week12.py` 以 `W12_KEEP_DB=1 W12_SKIP_PYTEST=1` 新建，31 个 SQL 步骤的退出码均为 0，另有 1 项正式库状态比对通过，见 `第14周结果/build-database.json`） |")
    A(f"| 实例 / 版本 | `lpc:.\\SQLEXPRESS` / {ev['server_version']}；排序规则 {ev['collation']} |")
    A(f"| 执行方式 | `tools/eval_rounds.py`：临时只读用户 `w14_eval_ro`（仅 8 张业务表 SELECT）+ SERIALIZABLE + 结束整体 ROLLBACK；模型原文不做任何改写 |")
    A(f"| 第一轮 | `output/round1/{ev['runs']['round1']['run_id']}/`，prompt v1（sha256 `{ev['runs']['round1']['prompt_sha256'][:16]}…`） |")
    A(f"| 第二轮 | `output/round2/{ev['runs']['round2']['run_id']}/`，prompt v2（sha256 `{ev['runs']['round2']['prompt_sha256'][:16]}…`），baseline = 第一轮 |")
    A(f"| 模型与参数 | `{ev['runs']['round1']['config']['model']}`，temperature = 0，max_tokens = 1536，两轮一致（`actual_models` 也是同一名称） |")
    A(f"| 参考 SQL | `expected_checks.sql`（sha256 `{ev['reference_sha256'][:16]}…`），与两轮同库、同连接、同一次执行 |")
    A(f"| 静态只读检查 | 30 条原文各含一条查询，未发现写操作、DDL 或存储过程调用。首轮 Q13 含代码围栏，直接执行报错（见 `第14周结果/execution-evidence.json` 的 `static_read_only`、`statement_count`） |")
    A("")
    A("**判定口径**（与 `第14周结果/judgments.json` 一致）：")
    A("")
    A("1. **可执行**：模型原文直接执行成功即为可执行。代码围栏、多余文字、错误列名都不替它修，修了才算的说法不采用。")
    A("2. **正确**：按题意判断，必须同时满足表/字段归属正确、连接正确、筛选与日期边界正确、聚合粒度正确、排序/Top N 正确；允许同义别名、等价的展示形式、题目未指定的行序。"
      "对“快照上碰巧一致、换合法数据就错”的（Q10、Q12）判错，用只读 CTE 造边界反例验证（见第五节）。")
    A("3. **问题类型**（多标签，第一个为主类型）：字段/表名错误、连接条件遗漏或错误、聚合/统计口径错误、日期边界错误、SQL Server 语法错误、结果重复或粒度错误、业务含义理解错误、其他。")
    A("4. **两轮对比**：改进＝错→对；退化＝对→错；保持正确＝对→对；持续错误＝错→错。")
    A("")
    A("## 二、两轮总览（C3）")
    A("")
    A("| 指标 | 第一轮（prompt v1） | 第二轮（prompt v2） |")
    A("| --- | ---: | ---: |")
    A("| 收到非空原文 | 15/15 | 15/15 |")
    A(f"| 直接执行成功 | **{st['round1_executable']}/15** | **{st['round2_executable']}/15** |")
    A(f"| 业务正确 | **{st['round1_correct']}/15** | **{st['round2_correct']}/15** |")
    r1_bad = [k for k, v in judgments.items() if v["round1"]["executable"] and not v["round1"]["correct"]]
    r2_bad = [k for k, v in judgments.items() if v["round2"]["executable"] and not v["round2"]["correct"]]
    A(f"| 可执行但业务不符 | {len(r1_bad)}（{'、'.join(r1_bad)}） | {len(r2_bad)}（{'、'.join(r2_bad)}） |")
    A(f"| 改进（错→对） | — | **{len(st['improved'])}**（{'、'.join(st['improved'])}） |")
    A(f"| 退化（对→错） | — | **{len(st['regressed'])}**（{'、'.join(st['regressed'])}） |")
    A(f"| 保持正确（对→对） | — | {len(st['unchanged_correct'])}（{'、'.join(st['unchanged_correct'])}） |")
    A(f"| 持续错误（错→错） | — | {len(st['unchanged_wrong'])}（{'、'.join(st['unchanged_wrong'])}） |")
    A("")
    A("**一句话结论**：第二轮的可执行数与首轮相同（都是 11/15），但业务正确数从 9 降到 6；并且两轮各自都有“能执行但业务不符”的题（首轮 2 题、二轮 5 题）——"
      "**只看执行率会高估模型**。第二版提示在三道题上看到明确改善（Q08 的 LEFT JOIN、Q13 的围栏与按渠道求均值、Q12 的列名与连接——但 Q12 边界仍错），却让 5 道首轮正确的题在改版后出错。")
    A("")
    A("### 2.1 退化案例逐题解释（首轮对、二轮错）")
    A("")
    A("| 题号 | 首轮为什么对 | 二轮为什么错 | 主类型 |")
    A("| --- | --- | --- | --- |")
    A("| Q03 | 按 `o.order_no` 筛选，用 `oi.unit_price` 算明细金额 → 2 行正确 | 把业务单号写成 `o.order_id = 20260921002`（主键只到 42）→ 0 行；单价换成现价 `p.price`（P002 现价 29.00≠成交价 32.00） | 业务含义理解错误 |")
    A("| Q04 | `LEFT JOIN member` + `m.member_name` + `o.order_no` → 李四/580 | 选了不存在的 `o.member_name`（207），筛选键也用错 | 字段/表名错误 |")
    A("| Q06 | 连了 `order_item`，`SUM(oi.quantity)` → 5 行正确 | 跳过 `order_item`，写 `o.product_id`、`SUM(o.quantity)`（orders 无这两列，207） | 字段/表名错误 |")
    A("| Q07 | 直接按 `orders.source` 分组 → 到店 26/1666、外卖 9/565 | 多连了 `member` 且是 INNER JOIN，丢掉 11 笔非会员已完成单 → 18/1143、6/333 | 连接条件遗漏或错误 |")
    A("| Q10 | `LEFT JOIN ... AND status='已完成'` + `IS NULL` → 语义正确 | 去掉状态条件改成 `COUNT(o.order_id)=0`，只能找“没有任何订单”的会员；边界反例漏人 | 业务含义理解错误 |")
    A("")
    A("**共性**：五题都是“**规则变多以后，模型没有持续跟踪字段属于哪张表**”——Q03 把两种“订单号”混掉，Q04 把 `member_name` 挂到 orders，Q06 把 orders 当明细表，Q07 引入题目不需要的会员表，Q10 把“没有已完成订单”缩成“没有任何订单”。"
      "第二轮同时加入了 5 条通用规则，属于多因素同时变化，**无法把退化归因到某一句提示**；能说的是：新增的“先确定每列来源表”规则并没有在执行中被稳定遵守。")
    A("")
    A("### 2.2 改进案例（首轮错、二轮对）")
    A("")
    A("| 题号 | 首轮错因 | 二轮改对了什么 | 对应 prompt v2 规则 |")
    A("| --- | --- | --- | --- |")
    A("| Q08 | `INNER JOIN member` 漏掉 3 笔非会员高额订单 | 改 `LEFT JOIN`，`ORDER BY amount DESC, order_id ASC`，前五笔与参考一致 | 第 3 条“保留主对象、可空关联用 LEFT JOIN、右表筛选写 ON” |")
    A("| Q13 | 输出带 Markdown 代码围栏（102）；无渠道列、FORMAT 返回字符串 | 去掉围栏；`GROUP BY orders.source` + `CAST(AVG(amount) AS decimal(18,2))` → 64.08 / 62.78 | 第 5 条“禁止反引号和 Markdown 围栏”；第 2 条“均值用 CAST(AVG(…) AS decimal(18,2)) 并 GROUP BY 原分组字段” |")
    A("")
    A("## 三、首轮问题类型归纳（C2）")
    A("")
    A("下表按问题类型列出首轮 15 题的标注（一题可属多类；括号内为该题的主类型）：")
    A("")
    A("| 问题类型 | 首轮题号 | 典型证据 | 第二轮同类型题号 |")
    A("| --- | --- | --- | --- |")
    evidence = {
        "字段/表名错误": "Q05 `o.quantity` 无效（207）、Q12 `material_batch.material_code` 无效（207）、Q15 `o.product_id`/`p.parent_id` 无效（207）",
        "连接条件遗漏或错误": "Q05 在 oi 连接前引用 `oi.product_id`；Q08 用 INNER JOIN member 漏非会员订单；Q15 用 product 当父分类表",
        "聚合/统计口径错误": "Q05 销售数量写成 `COUNT(o.order_id)`；Q13 手写 `SUM/COUNT(DISTINCT)` 且缺渠道列",
        "日期边界错误": "Q09 `BETWEEN '2026-09-07' AND '2026-09-13'` 漏 09-13 当天；Q12 `<= '2026-09-22'` 应为严格小于",
        "SQL Server 语法错误": "Q13 原文含 Markdown 代码围栏，报 102",
        "结果重复或粒度错误": "Q09 分组键 `DATEADD(DAY, -DAY(order_time), order_time)` 取到“上月最后一天同一时刻”，10 行而非 7 行",
        "业务含义理解错误": "Q08 未保留空会员订单；Q15 未实现“(根分类)”与“父分类名称”",
        "其他": "Q12 多加了 `status='在库'` 过滤；Q13 用 FORMAT 返回字符串、缺渠道列",
    }
    for t in ["字段/表名错误", "连接条件遗漏或错误", "聚合/统计口径错误", "日期边界错误",
              "SQL Server 语法错误", "结果重复或粒度错误", "业务含义理解错误", "其他"]:
        q1 = st["issue_type_questions_round1"].get(t, [])
        q2 = st["issue_type_questions_round2"].get(t, [])
        if not q1 and not q2:
            continue
        q1s = "、".join(q + ("（主）" if judgments[q]["round1"]["issue_type"] == t else "") for q in q1) or "—"
        A(f"| {t} | {q1s} | {evidence[t]} | {'、'.join(q2) or '—'} |")
    A("")
    A("**归纳给提示改进的通用规则**（对应 `prompts/prompt_v2.md` 的 5 条，第二棒已落实，这里核对是否对症）：")
    A("")
    A("1. 每条规则都能对上首轮的真实错误（列归属→Q05/Q12/Q15；连接与别名→Q05/Q15；保留主对象→Q08；日期边界与自然日→Q09/Q12；纯 SQL 与均值写法→Q13）——**对症**；")
    A("2. 但规则一次加得过多，第二轮出现“修一处、坏一处”（5 题退化）。若要继续迭代，建议**一次只加一条规则**并在同一测试库上重跑，才能做消融比较；")
    A("3. 还缺一条硬约束：**单条查询的每个别名必须在 FROM 中唯一且可解析**（Q15 的 1011 重复别名 `p`）、**业务单号列与主键列不要混用**（Q03/Q04 第二轮同错）。")
    A("")
    A("## 四、逐题记录（C1）")
    A("")
    for qid in sorted(qs):
        q = qs[qid]
        j = judgments[qid]
        A(f"### {qid}　{q['question']}")
        A("")
        A(f"难度：{q['difficulty']}　覆盖：{'、'.join(q['coverage'])}　业务含义：{q['business_meaning']}")
        A("")
        A(block_for(1, qid, ev, judgments, qs))
        A(block_for(2, qid, ev, judgments, qs))
        A(f"**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：")
        A("")
        A("```sql")
        A(q["verification_sql"])
        A("```")
        A("")
        A(f"参考结果：{ev['questions'][qid]['reference']['row_count']} 行。")
        A("")
        A(f"**人工修改**：{j['manual_fix']}")
        A("")
        A(f"**结论**：**{j['transition']}** —— {j['notes']}")
        A("")
    A("## 五、边界反例与快照口径")
    A("")
    A("### 5.1 为什么要用边界反例")
    A("")
    A("Q10 与 Q12 在**当前快照**上第二轮结果与参考完全一致，但语义或边界写错了；如果只比对当前行值会把它们判对。"
      "我用两个只读 CTE 反例（不改原始档案、不改业务表，脚本是 `第二棒复核/Q10-boundary.sql`、`Q12-boundary.sql`）在同一个测试库上复跑，结果写入 `第14周结果/boundary-results.json`：")
    A("")
    A("| 题号 | 反例构造 | 第二轮表现 | 预期 | 实测 | 判定 |")
    A("| --- | --- | --- | ---: | ---: | --- |")
    A(f"| Q10 | 会员 901 只有一张“已取消”订单 | `HAVING COUNT(o.order_id)=0` 找不到他 | 1 行 | {boundary['Q10']['actual_count']} 行 | 错（业务含义理解错误） |")
    A(f"| Q12 | 原料 902 的批次到期时间恰为 2026-09-22 00:00:00、余量 1 | `expire_time <= '2026-09-22'` 把它算进来 | 0 行 | {boundary['Q12']['actual_count']} 行 | 错（日期边界错误） |")
    A("")
    A("### 5.2 数据快照说明")
    A("")
    A("- 本次两轮 SQL、参考 SQL 与边界反例全部在**同一个一次性测试库**、同一次会话里执行，互相可比。该库由第 12 周建库工具新建，数据是建库脚本的种子快照：已完成订单中**外卖 9 单 / 565.00**、芝士茶 18 件 / 485.00、孙七 5 单 / 390.00。")
    A("- 正式库 `HeyTeaStoreDB` 在 2026-12-12 多了一笔已完成外卖订单 `20260927002`（孙七，50.00，P007×2），所以正式库上 Q05/Q07/Q13/Q14 的数值会变大（外卖 10 单 / 615.00、芝士茶 20/535.00、孙七 6 单/440.00），这是快照差异，不影响本次判定——**不能用正式库的新数值去判测试库上生成的 SQL 对错**（黎子木的 `sql执行结果-20261212/复核分析.md` 也记录了同一件事）。")
    A("- Q06 并列：P001 与 P005 均为 11 件，题目未指定并列次序。首轮只按数量降序，SQL Server 给出 P005 在前；核对 SQL 用 `ORDER BY qty DESC, p.product_code` 给出 P001 在前。**入选集合相同、第 6 名 5 件无并列**，因此按“未指定行序”判对；若按 `check_method` 的并列次序要求则首轮只差展示顺序，不改变正确性结论。")
    A("- Q04 首轮多返回了“订单号”一列（题目只要会员姓名和积分）；属于多余列，不影响题意正确，记为轻微提示。")
    A("- Q13 第二轮列名“店到平均实收金额”是“到店”的笔误，且两个渠道拆成两列、每行一半为 NULL；数值 64.08 / 62.78 正确且保留两位小数，判对并在人工修改建议里写明统一列写法的 SQL。")
    A("")
    A("## 六、与第二棒预检的一致性核对")
    A("")
    A("- 第二棒在 `第二棒复核/` 里给出过一份 AI 辅助预检（9/6 题正确、2 改进、5 退化）。我把它的 `round1.json`/`round2.json` 与本次独立执行的 `execution-evidence.json` 逐题比对：**可执行性、行数、返回行、错误完全一致（0 处差异）**，参考结果与 `reference_sha256` 也一致。")
    A("- 逐题正确性判定与第二棒一致（15 题 × 2 轮），只在两处表述上更细：Q04 首轮注明“多返回订单号一列”；Q06 首轮注明“并列次序与核对 SQL 不同但题目未要求”。")
    A("- 运行 `tools/check_evidence.py` 得到 `{executable1: 11, correct1: 9, executable2: 11, correct2: 6, unchanged: 8, regressed: 5, improved: 2}`，与本报告统计一致。")
    A("")
    A("## 七、遗留问题与建议")
    A("")
    A("1. **提示模板**：规则不要一次加太多；下一轮建议一次只改一条并在同一测试库重跑，才能判断哪条规则有效、哪条引起退化（尤其“多连一张表”的倾向：Q07 二轮、Q01 两轮、Q13 二轮都加了不必要的表）。")
    A("2. **测试库口径**：本次评测用的是第 12 周建库快照，与正式库 12-12 快照不同；后续周次如需继续对比，应沿用同一建库快照或导出一份固定的评测备份，并在报告里注明。")
    A("3. **Q10/Q12 类题型**：只比对当前结果会漏判，建议 `expected_checks` 每题都补一个“最小反例”（边界数据），本次已对这两题做了，后续可推广。")
    A("4. **模型局限**：Qwen2.5-3B-Instruct Q4 是本机 CPU 小模型，多表连接与字段归属是它的明显短板（15 题里 Q05、Q15 两轮都没跑通，Q09、Q12 两轮口径都不对）；换更大模型或换成“先检索相关表字段再生成”的流程可能更有效，但需另做实验，本报告不外推。")
    A("")
    (ROOT / "evaluation.md").write_text("\n".join(md) + "\n", encoding="utf8")
    print("evaluation.md lines:", len(md))


if __name__ == "__main__":
    main()
