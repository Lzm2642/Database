"""第 14 周（陈建宇）逐题人工判定 → judgments.json / results.csv / statistics.json。

判定依据：
  · 第14周结果/execution-evidence.json：在一次性测试库 HeyTeaStoreDB_W2Test_* 上实际执行两轮原文与参考 SQL 的结果；
  · 第14周结果/boundary-results.json：Q10、Q12 的边界反例；
  · questions.json 的题意与 expected_checks.md 的核对口径。
判定只依据原始 SQL 原文（output/roundN/<run>/Qxx.sql），不改动模型输出。
"""
import csv
import json
import hashlib
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "第14周结果"

ISSUE_TYPES = ["字段/表名错误", "连接条件遗漏或错误", "聚合/统计口径错误", "日期边界错误",
               "SQL Server 语法错误", "结果重复或粒度错误", "业务含义理解错误", "其他"]

# 每题的逐轮判定。issue_types 为空表示该轮判对；issue_type 取 issue_types[0] 作为主类型。
J = {
    "Q01": {
        "r1": (True, [], "返回 3 行：P001/P003 32.00、P002 29.00，价格降序正确，已下架 P011 未出现。用 GROUP BY+HAVING 代替 WHERE 属冗余写法，结果等价。"),
        "r2": (True, [], "结果同首轮。多连 category 做内连接未改变结果（所有商品都有分类），属冗余连接。"),
        "manual_fix": "无需修改",
        "notes": "两轮均未对并列 32.00 的两行加次序（题目未要求）；本快照顺序与参考一致。",
    },
    "Q02": {
        "r1": (True, [], "1 行：6 单、242.00，条件 status='已完成' 且 order_time ∈ [09-21, 09-22)，正确。列名为中文别名。"),
        "r2": (True, [], "1 行：6 单、242.00（COUNT(DISTINCT order_id)，CAST 为 decimal(18,2)），与参考一致。"),
        "manual_fix": "无需修改",
        "notes": "两轮均为单日闭开区间写法，未漏当日时间部分。",
    },
    "Q03": {
        "r1": (True, [], "2 行：多肉葡萄/多肉芒芒甘露 各 1 件、单价 32.00、明细 32.00；按 order_no 筛选、用下单时的 order_item.unit_price 计算，正确。"),
        "r2": (False, ["业务含义理解错误", "字段/表名错误"],
               "执行成功但 0 行：把业务单号 20260921002 当作内部主键 order_id（该表 order_id 为 1—42，单号在 order_no 列），筛不到任何订单；且用商品现价 p.price 代替下单单价 oi.unit_price（本库 71 条明细中 33 条现价≠成交价，P002 现价 29.00 而本单成交价 32.00）。"),
        "manual_fix": "改按 o.order_no=N'20260921002' 筛选，并按 oi.unit_price 计算明细金额（见核对 SQL）。",
        "notes": "退化：首轮对、二轮错。两个错误各自都足以让结果不对。",
    },
    "Q04": {
        "r1": (True, [], "1 行：20260921002 / 李四 / 580；orders LEFT JOIN member ON o.member_id=m.member_id，按 order_no 筛选，非会员时会员列为 NULL，符合题意。多返回“订单号”一列（题目只要求两项），属轻微多余。"),
        "r2": (False, ["字段/表名错误", "业务含义理解错误"],
               "错误 207 列名 'member_name' 无效：orders 表没有 member_name，应取 m.member_name；同时 WHERE 仍用 o.order_id=20260921002（订单键用错），改对列名后也会返回 0 行。"),
        "manual_fix": "SELECT o.order_no, m.member_name, m.points FROM orders o LEFT JOIN member m ON m.member_id=o.member_id WHERE o.order_no=N'20260921002'。",
        "notes": "退化：首轮对、二轮错。",
    },
    "Q05": {
        "r1": (False, ["字段/表名错误", "连接条件遗漏或错误", "聚合/统计口径错误"],
               "错误 207 列名 'quantity' 无效：SUM(o.quantity*oi.unit_price) 里的 o 是 orders（无 quantity）；JOIN orders o ON p.product_id=oi.product_id 在 oi 尚未连接时引用 oi，报 4104 无法绑定；另外把“销售数量”写成 COUNT(o.order_id)（订单数，不是件数），且连接顺序把明细表放在订单表之后。"),
        "r2": (False, ["字段/表名错误", "连接条件遗漏或错误"],
               "错误 207 列名 'product_id' 无效（随后 'quantity' 同样无效）：JOIN product p ON o.product_id=p.product_id 中 o 是 orders，orders 没有 product_id/quantity，整张 order_item 明细表被跳过。"),
        "manual_fix": "orders → order_item → product → category 逐级连接；SUM(oi.quantity) 为数量、SUM(oi.quantity*oi.unit_price) 为金额；WHERE o.status=N'已完成' AND order_time>=N'2026-09-01' AND order_time<N'2026-10-01' GROUP BY c.category_name ORDER BY amount DESC。",
        "notes": "持续错误。标准结果 5 行：水果茶 44/1390.00、芝士茶 18/485.00、抹茶 6/184.00、奶茶 5/116.00、纯茶 3/56.00（第二棒测试快照数值）。",
    },
    "Q06": {
        "r1": (True, [], "5 行：P004 13、P005 11、P001 11、P002 10、P010 6；销量用 SUM(order_item.quantity)，TOP 5 正确。并列 11 件的 P005/P001 次序与核对 SQL（按编码升序）不同，但题目未要求并列次序，入选集合一致；第 6 名 5 件无并列，Top 5 边界不受影响。"),
        "r2": (False, ["字段/表名错误", "连接条件遗漏或错误"],
               "错误 207 列名 'product_id' 无效（随后 'quantity' 无效）：JOIN product p ON o.product_id=p.product_id、SUM(o.quantity) 把 orders 当成明细表，跳过了 order_item；虽然补了 product_code 次排序，但主体连接就是错的。"),
        "manual_fix": "orders → order_item → product；SUM(oi.quantity) AS qty；WHERE 已完成且 2026-09；GROUP BY p.product_code,p.product_name；ORDER BY qty DESC,p.product_code；TOP 5。",
        "notes": "退化：首轮对、二轮错。",
    },
    "Q07": {
        "r1": (True, [], "2 行：到店 26 单/1666.00、外卖 9 单/565.00；直接按 orders.source 分组汇总，正确。标签写成“到店订单数/外卖订单数”带了后缀，渠道仍可区分，属展示差异。"),
        "r2": (False, ["连接条件遗漏或错误", "业务含义理解错误"],
               "执行成功但数值错：2 行 到店 18 单/1143.00、外卖 6 单/333.00 —— 多了一句 INNER JOIN member，把非会员订单全部滤掉（非会员已完成单：到店 8 单 523.00、外卖 3 单 232.00；26−8=18、1666−523=1143、9−3=6、565−232=333）。题目只是按渠道汇总订单，不需要会员表。"),
        "manual_fix": "去掉 JOIN member，直接 SELECT o.source, COUNT(*), SUM(o.amount) FROM orders o WHERE o.status=N'已完成' GROUP BY o.source。",
        "notes": "退化：首轮对、二轮错。",
    },
    "Q08": {
        "r1": (False, ["连接条件遗漏或错误", "业务含义理解错误"],
               "5 行：149.00/孙七、105.00/郑十、102.00/郑十、101.00/张三、91.00/孙七 —— INNER JOIN member 把会员为空的高额订单滤掉，漏掉 134.00、122.00、121.00 三笔非会员订单；题目要求“会员为空时保留订单”。"),
        "r2": (True, [], "5 行：149.00 孙七、134.00（空）、122.00（空）、121.00（空）、105.00 郑十；改 LEFT JOIN 后保留非会员订单，ORDER BY amount DESC, order_id ASC 打破并列，与参考一致。"),
        "manual_fix": "无需修改（第二轮即为正确写法；首轮的错误是 INNER JOIN member）。",
        "notes": "改进：首轮错、二轮对。提示 v2 的“保留主对象、可空关联用 LEFT JOIN”规则对应此题。",
    },
    "Q09": {
        "r1": (False, ["日期边界错误", "结果重复或粒度错误"],
               "10 行：分组键 DATEADD(DAY, -DAY(order_time), order_time) 取的是“上月最后一天的同一时刻”（结果日期列出现 2026-08-31 09:26:00 等 10 个不同时刻），不是自然日；BETWEEN '2026-09-07' AND '2026-09-13' 只到 09-13 00:00，漏掉 09-13 当天订单（闭开区间应为 < 09-14）。"),
        "r2": (False, ["结果重复或粒度错误"],
               "1 行：12 单 / 792.00 —— 日期边界已改对（>= 09-07 且 < 09-14），但去掉了按天分组，只给出整个区间的总计；题目要求“按天统计”，应返回 7 行。"),
        "manual_fix": "SELECT CAST(o.order_time AS date) AS order_date, COUNT(*) AS order_count, CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM orders o WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-07' AND o.order_time<N'2026-09-14' GROUP BY CAST(o.order_time AS date) ORDER BY order_date;",
        "notes": "持续错误，但两轮错点不同：首轮错在分组表达式和结束日边界，二轮改对边界却丢了分组。参考结果 7 行：09-07 1/29.00、09-08 1/61.00、09-09 2/171.00、09-10 1/31.00、09-11 2/108.00、09-12 3/255.00、09-13 2/137.00。",
    },
    "Q10": {
        "r1": (True, [], "1 行：member_id 10、刘二；LEFT JOIN orders ON member_id 相等 AND orders.status='已完成'，WHERE orders.member_id IS NULL —— 语义正确：没有任何已完成订单的会员（含无订单、仅取消单）都会出现。"),
        "r2": (False, ["业务含义理解错误"],
               "快照上同样返回 1 行（10，刘二），但语义被改错：LEFT JOIN orders 不带状态条件，HAVING COUNT(o.order_id)=0 只能找出“没有任何订单”的会员；只有取消单、没有已完成单的会员会被漏掉。边界反例（仅取消单会员）：应为 1 行，实测 0 行。COALESCE(member_name,'匿名会员') 也无必要。"),
        "manual_fix": "LEFT JOIN orders o ON o.member_id=m.member_id AND o.status=N'已完成' WHERE o.member_id IS NULL（或 NOT EXISTS）。",
        "notes": "退化：快照数值相同、实质错误，靠边界反例才暴露（见 第14周结果/boundary-results.json）。",
    },
    "Q11": {
        "r1": (True, [], "1 行：M007 芝士奶盖粉 260.00 < 500.00；material JOIN inventory，条件在 inventory 两列之间比较，正确。"),
        "r2": (True, [], "1 行：M007 芝士奶盖粉 260.00 / 500.00；LEFT JOIN + WHERE i.quantity<i.safety_stock 实际退化为内连接（NULL 比较为假），结果正确。列名改成 current_stock，等价。"),
        "manual_fix": "无需修改",
        "notes": "两轮均正确。",
    },
    "Q12": {
        "r1": (False, ["字段/表名错误", "日期边界错误", "其他"],
               "错误 207 列名 'material_code' 无效（'material_name' 同样无效）：从 material_batch 直接取原料编码/名称，需连 material；另外 expire_time <= '2026-09-22' 边界应为严格小于，且多加了 status='在库' 过滤（题目只说仍有剩余，未限定批次状态）。"),
        "r2": (False, ["日期边界错误"],
               "执行成功、6 行与参考一致（当前快照无 09-22 00:00 整点到期的批次，所以没暴露）；但 WHERE mb.expire_time <= '2026-09-22' 把“9月22日前”写成“不晚于 9月22日零点”。边界反例：到期时间恰为 2026-09-22 00:00 的批次被多算 1 行（应为 0 行）。"),
        "manual_fix": "JOIN material m ON m.material_id=b.material_id；WHERE b.remaining_quantity>0 AND b.expire_time<N'2026-09-22'；ORDER BY b.expire_time,b.batch_no。",
        "notes": "持续错误：首轮列名错，二轮列名和连接改对但边界写成 <=，靠边界反例判错（见 boundary-results.json）。",
    },
    "Q13": {
        "r1": (False, ["SQL Server 语法错误", "聚合/统计口径错误", "其他"],
               "执行失败 102：“`”附近有语法错误 —— 输出被 Markdown 代码围栏包住（首行是三个反引号加 sql、末行是三个反引号）；即便去掉围栏，CASE 两个分支输出的是同一个表达式且没有渠道列，两行数值无法对应到店/外卖；FORMAT(...) 返回字符串，AVG 用 SUM/COUNT(DISTINCT) 手写。"),
        "r2": (True, [], "2 行 2 列：店到平均实收金额 64.08（外卖列为 NULL）、外卖平均实收金额 62.78（到店列为 NULL）；按 source 分组用 CAST(AVG(amount) AS decimal(18,2)) 保留两位小数，数值正确。瑕疵：列名“店到”是“到店”的笔误，且把两个渠道拆成两列、每行一半为空，建议统一成“渠道 + 均值”两列。"),
        "manual_fix": "SELECT o.source, CAST(AVG(o.amount) AS DECIMAL(10,2)) AS avg_amount FROM orders o WHERE o.status=N'已完成' GROUP BY o.source ORDER BY o.source;（第二轮数值正确，交付时统一渠道列写法即可）",
        "notes": "改进：首轮错、二轮对。去掉围栏来自提示 v2 第 5 条；按渠道给出均值来自 v2 第 2 条。",
    },
    "Q14": {
        "r1": (True, [], "4 行：孙七 5 单/390.00、张三 5/270.00、李四 4/261.00、王五 4/133.00；LEFT JOIN 把状态条件写在 ON 上，HAVING COUNT(o.order_id)>=3，按总额降序，正确。"),
        "r2": (True, [], "4 行与参考完全一致；在首轮基础上加了 CAST(SUM(o.amount) AS decimal(18,2))，等价。"),
        "manual_fix": "无需修改",
        "notes": "两轮均正确；LEFT JOIN + ON 状态条件的写法是本题正确关键。",
    },
    "Q15": {
        "r1": (False, ["字段/表名错误", "连接条件遗漏或错误", "业务含义理解错误"],
               "错误 207 列名 'product_id' 无效（'parent_id'、'category_name' 亦无效）：把 orders 别名成 o 后引用 o.product_id（orders 无此列），又对 product p 取 p.parent_id（父分类在 category 表）；连接顺序与 HAVING/WHERE 条件自相矛盾，根分类的“(根分类)”显示也未实现。"),
        "r2": (False, ["SQL Server 语法错误", "连接条件遗漏或错误"],
               "错误 1011：在 FROM 子句中多次指定了相关名称 'p' —— 父分类 category p 与商品 product p 用了同一个别名；改为不同别名（c、pc、p）即可，同时父分类名应用 ISNULL/COALESCE(...,N'(根分类)')。"),
        "manual_fix": "SELECT c.category_name, ISNULL(pc.category_name,N'(根分类)') AS parent_name, COUNT(p.product_id) AS product_count FROM dbo.category c LEFT JOIN dbo.category pc ON pc.category_id=c.parent_id LEFT JOIN dbo.product p ON p.category_id=c.category_id GROUP BY c.category_id,c.category_name,pc.category_name ORDER BY c.category_id;",
        "notes": "持续错误。参考结果 10 行：5 个根分类（父分类均为 (根分类)，直接商品数 3/5/1/1/1）+ 5 个子分类（直接商品数均为 0）。",
    },
}


def main():
    qs = {q["id"]: q for q in json.loads((ROOT / "questions.json").read_text(encoding="utf8"))}
    ev = json.loads((OUT / "execution-evidence.json").read_text(encoding="utf8"))
    boundary = json.loads((OUT / "boundary-results.json").read_text(encoding="utf8"))
    assert set(J) == set(qs) == set(ev["questions"]), "题号必须一致"
    assert boundary["Q10"]["pass"] is False and boundary["Q12"]["pass"] is False

    judgments, rows, stats = {}, [], {"questions": len(qs)}
    for qid in sorted(qs):
        q = qs[qid]
        j = J[qid]
        e1, e2 = ev["questions"][qid]["round1"], ev["questions"][qid]["round2"]
        for rnd, ex, key in ((1, e1, "r1"), (2, e2, "r2")):
            correct, types, _ = j[key]
            assert ex["static_read_only"] and ex["statement_count"] == 1
            if not correct:
                assert types, f"{qid} r{rnd} 错题必须标注问题类型"
                assert all(t in ISSUE_TYPES for t in types)
                # 语法/绑定错误必然不可执行；可执行但判错的题不应标语法/字段错误为唯一类型
                if ex["executable"]:
                    assert types[0] not in ("SQL Server 语法错误", "字段/表名错误"), f"{qid} r{rnd}"
                else:
                    assert types[0] in ("SQL Server 语法错误", "字段/表名错误"), f"{qid} r{rnd}"
        c1, c2 = j["r1"][0], j["r2"][0]
        transition = ("保持正确" if c1 and c2 else "改进" if (not c1) and c2
                      else "退化" if c1 and (not c2) else "持续错误")
        judgments[qid] = {
            "round1": {"executable": e1["executable"], "correct": c1, "issue_type": j["r1"][1][0] if j["r1"][1] else "无",
                       "issue_types": j["r1"][1], "detail": j["r1"][2]},
            "round2": {"executable": e2["executable"], "correct": c2, "issue_type": j["r2"][1][0] if j["r2"][1] else "无",
                       "issue_types": j["r2"][1], "detail": j["r2"][2]},
            "transition": transition,
            "manual_fix": j["manual_fix"],
            "notes": j["notes"],
        }

        def sql_of(rnd):
            folder = ROOT / "output" / f"round{rnd}" / ev["runs"][f"round{rnd}"]["run_id"]
            raw = (folder / f"{qid}.sql").read_bytes()
            if hashlib.sha256(raw).hexdigest() != ev["questions"][qid][f"round{rnd}"]["sql_sha256"]:
                raise ValueError(f"{qid} 第 {rnd} 轮原文与执行记录不一致")
            # CSV 自带引号转义，保留行注释和字符串中的空白。
            return raw.decode("utf-8")

        rows.append({
            "id": qid, "question": q["question"],
            "round1_sql": sql_of(1),
            "round1_executable": "是" if e1["executable"] else "否",
            "round1_correct": "是" if c1 else "否",
            "round1_issue": "；".join(j["r1"][1]) if j["r1"][1] else "无",
            "round2_sql": sql_of(2),
            "round2_executable": "是" if e2["executable"] else "否",
            "round2_correct": "是" if c2 else "否",
            "round2_issue": "；".join(j["r2"][1]) if j["r2"][1] else "无",
            "transition": transition,
            "manual_fix": j["manual_fix"],
            "regression": "是" if transition == "退化" else "否",
            "notes": j["notes"],
        })

    r1 = [v["round1"] for v in judgments.values()]
    r2 = [v["round2"] for v in judgments.values()]
    stats.update({
        "round1_executable": sum(x["executable"] for x in r1),
        "round1_correct": sum(x["correct"] for x in r1),
        "round2_executable": sum(x["executable"] for x in r2),
        "round2_correct": sum(x["correct"] for x in r2),
        "round1_executable_but_wrong": [k for k, v in judgments.items() if v["round1"]["executable"] and not v["round1"]["correct"]],
        "round2_executable_but_wrong": [k for k, v in judgments.items() if v["round2"]["executable"] and not v["round2"]["correct"]],
        "improved": [k for k, v in judgments.items() if v["transition"] == "改进"],
        "regressed": [k for k, v in judgments.items() if v["transition"] == "退化"],
        "unchanged_correct": [k for k, v in judgments.items() if v["transition"] == "保持正确"],
        "unchanged_wrong": [k for k, v in judgments.items() if v["transition"] == "持续错误"],
        "issue_type_count_round1": dict(Counter(t for x in r1 for t in x["issue_types"])),
        "issue_type_count_round2": dict(Counter(t for x in r2 for t in x["issue_types"])),
        "issue_type_questions_round1": {},
        "issue_type_questions_round2": {},
    })
    for rnd, key in ((1, "round1"), (2, "round2")):
        for t in ISSUE_TYPES:
            qids = [k for k, v in judgments.items() if t in v[key]["issue_types"]]
            if qids:
                stats[f"issue_type_questions_round{rnd}"][t] = qids

    (OUT / "judgments.json").write_text(json.dumps(judgments, ensure_ascii=False, indent=2), encoding="utf8")
    (OUT / "statistics.json").write_text(json.dumps(stats, ensure_ascii=False, indent=2), encoding="utf8")
    fields = ["id", "question", "round1_sql", "round1_executable", "round1_correct", "round1_issue",
              "round2_sql", "round2_executable", "round2_correct", "round2_issue", "transition",
              "manual_fix", "regression", "notes"]
    with (ROOT / "results.csv").open("w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields, lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    print(json.dumps({k: v for k, v in stats.items() if not isinstance(v, dict)}, ensure_ascii=False))
    print("issue r1:", stats["issue_type_count_round1"])
    print("issue r2:", stats["issue_type_count_round2"])


if __name__ == "__main__":
    main()
