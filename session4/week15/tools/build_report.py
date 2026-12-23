"""第 15 周（陈建宇）C4：由证据 JSON 生成 result/quality_report.md。

输入（均由 tools/verify_week15.py 写出的真实证据）：
  result/final/build-evidence.json
  result/quality-checks.json
  data/export-manifest.json
输出：
  result/quality_report.md
不连接数据库、不重算数据，只做证据汇总与排版，保证报告数字与证据一致。
"""
import csv
import json
from decimal import Decimal
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def load(p):
    return json.loads(Path(p).read_text(encoding="utf-8"))


def md_table(headers, rows):
    esc = lambda s: str(s).replace("|", "\\|").replace("\n", " ")
    out = ["| " + " | ".join(headers) + " |", "| " + " | ".join("---" for _ in headers) + " |"]
    for r in rows:
        out.append("| " + " | ".join(esc(c) for c in r) + " |")
    return "\n".join(out)


def sample_rows(path, predicate, n=6):
    picked = []
    with open(path, encoding="utf-8-sig", newline="") as fh:
        reader = csv.reader(fh)
        header = next(reader)
        for row in reader:
            if predicate(row):
                picked.append(row)
                if len(picked) >= n:
                    break
    return header, picked


def main():
    ev = load(ROOT / "result" / "final" / "build-evidence.json")
    qc = load(ROOT / "result" / "quality-checks.json")
    m = load(ROOT / "data" / "export-manifest.json")
    s = qc["summary"]
    q = ev["quality"]
    base = ev["input_mode"] == "baseline"
    with open(ROOT / "data" / "feature_dataset.csv", encoding="utf-8-sig", newline="") as fh:
        rows_all = list(csv.DictReader(fh))
    total_qty = sum(int(r["sales_qty"]) for r in rows_all)
    total_amount = sum(Decimal(r["sales_amount"]) for r in rows_all)
    zero_rows = sum(1 for r in rows_all if r["sales_qty"] == "0")

    lines = []
    A = lines.append
    A("# 第 15 周质量检查报告：销量数据集构造")
    A("")
    A("> 负责人：陈建宇（第三棒，C1—C4）　对应交付物：`data/feature_dataset.csv`（D5）、"
      "`data/train.csv` / `data/test.csv`（D6）、`sql/quality_checks.sql`（D7）、`result/quality_report.md`（D9）、`第15周结果/`（D10）。")
    A(f"> 生成时间（UTC）：{ev['generated_at_utc']}　|　证据：`result/final/build-evidence.json`、`result/quality-checks.json`、`data/export-manifest.json`。")
    A("")

    if base:
        A("> **输入状态提示（务必先看）**：截至本次生成，仓库中尚未出现黎子木的 `data_spec.md` / `sql/feature_dataset.sql` / "
          "`data/data_dictionary.md` 与王鹏杰的 `tools/generate_history.py` / `data/history_*.csv`。"
          "本次使用 `baseline/` 下按《第15周任务分工》§三 口径生成、并明确标注为“占位”的基线与特征 SQL 跑通陈建宇 C1—C4 全链；"
          "**这些不是两位组员的交付物**。上游文件入库后，执行同一条 `tools/verify_week15.py` 会自动改用上游输入并重新生成本报告与 CSV。")
        A("")

    A("## 一、结论摘要")
    A("")
    A(md_table(["项目", "结果"], [
        ["数据集行数", f"{m['rows_total']} 行 = {m['products']} 个商品 × {m['dates_total']} 天（{m['date_min']} ~ {m['date_max']}）"],
        ["合计（900 行）", f"`sales_qty` = {total_qty} 杯/件，`sales_amount` = {total_amount:.2f} 元；零销量行 {zero_rows} 行"],
        ["训练集 / 测试集", f"{m['rows_train']} 行 / {m['rows_test']} 行（train {m['split']['train_date_min']} ~ {m['split']['train_date_max']}；"
                          f"test {m['split']['test_date_min']} ~ {m['split']['test_date_max']}）"],
        ["划分边界", f"`MAX(train.sale_date) = {m['split']['train_date_max']}` 严格小于 `MIN(test.sale_date) = {m['split']['test_date_min']}`"],
        ["SQL 质量检查", f"{s['sql_checks_passed']}/{s['sql_checks_total']} 通过（`sql/quality_checks.sql`，C01—C18）"],
        ["CSV 审计", f"{s['csv_checks_passed']}/{s['csv_checks_total']} 通过（表头、行数、日期切分、哈希、逐行并集，P01—P10）"],
        ["泄漏负例测试", f"{s['leakage_tests_passed']}/{s['leakage_tests_total']} 通过（随机拆分等必须报错，L1—L5）"],
        ["总体", f"**all_passed = {str(s['all_passed']).lower()}**"],
        ["输入模式", f"`{ev['input_mode']}`（历史数据 `{ev['history_source']}/history_*.csv`；特征 SQL `{m['feature_sql']['path']}`）"],
        ["正式库", f"`HeyTeaStoreDB` 前后指纹一致：{str(ev['formal_db']['unchanged']).lower()}（{ev['formal_db']['tables_after']} 张表，只比对未写入）"],
    ]))
    A("")

    A("## 二、环境与数据版本")
    A("")
    A(md_table(["项", "值"], [
        ["实例", f"`{ev['server']}`（一次性测试库 `{ev['database']}`，执行完已删除）"],
        ["SQL Server", f"{ev['server_version']}"],
        ["排序规则", f"{ev['collation']}"],
        ["历史数据装载", f"product {ev['history_load']['product']} 行，orders {ev['history_load']['orders']} 行"
                        f"（已完成 {ev['history_load']['orders_by_status'].get('已完成', 0)}，已取消 {ev['history_load']['orders_by_status'].get('已取消', 0)}），"
                        f"order_item {ev['history_load']['order_item']} 行，inventory {ev['history_load']['inventory']} 行"
                        + (f"（{ev['history_load'].get('inventory_days')} 天 × {ev['history_load'].get('inventory_materials')} 种原料每日快照）"
                           if ev['history_load'].get('inventory_days') else "")
                        + f"；在售商品 {ev['history_load']['products_on_sale']} 个"],
        ["装载用表结构", f"`{ev['history_load'].get('schema', '—')}`（一次性测试库最小业务表，非正式库）"],
        ["特征 SQL", f"`{m['feature_sql']['path']}`，sha256 `{m['feature_sql']['sha256'][:16]}…`"],
        ["检查 SQL", f"`sql/quality_checks.sql`，sha256 `{qc['quality_sql']['sha256'][:16]}…`"],
    ]))
    A("")
    A("数据文件（均为 UTF-8 BOM CSV，字段顺序见 `data/export-manifest.json` 的 `columns`）：")
    A("")
    file_rows = []
    for name in ("feature_dataset.csv", "train.csv", "test.csv"):
        f = m["files"][name]
        file_rows.append([f"`data/{name}`", f["rows"], f["bytes"], f"`{f['sha256'][:16]}…`"])
    A(md_table(["文件", "行数（不含表头）", "字节", "sha256（前 16 位）"], file_rows))
    A("")
    A("历史输入文件哈希：" + "；".join(
        f"`{k}` `{v[:12]}…`" for k, v in ev.get("history_files", {}).items()))
    A("")

    A("## 三、口径（与《第15周任务分工》§三 一致）")
    A("")
    A("1. **粒度**：一个商品一天一行；日期 2026-09-14 ~ 2026-12-12 共 90 个连续自然日；商品为在售的 P001—P010 共 10 个（P011 已下架，不纳入）。")
    A("2. **销量**：`sales_qty = SUM(order_item.quantity)`，仅统计 `orders.status = '已完成'`；`已取消` 不计入。")
    A("3. **订单数**：`order_count = COUNT(DISTINCT orders.order_id)`，口径为“当日包含该商品的已完成订单数”。")
    A("4. **销售额**：`sales_amount = SUM(order_item.quantity * order_item.unit_price)`，按成交单价（明细快照）而非商品现价。")
    A("5. **补零**：先用“90 个日期 × 10 个商品”笛卡尔积建完整网格，再 LEFT JOIN 已完成订单明细聚合，`COALESCE` 补 0；无销售日保留行。")
    A("6. **日期特征**：`is_weekend` 按 1900-01-01（周一）起 `DATEDIFF(DAY, …, sale_date) % 7 IN (5,6)` 判定，不依赖 `DATEFIRST` 或语言设置；"
      "`is_holiday` / `holiday_name` 用手工固定映射：2026-09-25 中秋节，2026-10-01 ~ 2026-10-07 国庆节（8 天），非节假日 `holiday_name` 为空字符串（`data_spec.md` §3）。")
    A("7. **划分**：按 `sale_date` 升序，前 75 天为 `train.csv`，最后 15 天为 `test.csv`；不随机、不打乱。")
    inv_line = (f"`inventory` 历史数据已随上游提供（{ev['history_load'].get('inventory', 0)} 行，"
                f"{ev['history_load'].get('inventory_days', '—')} 天 × {ev['history_load'].get('inventory_materials', '—')} 种原料的每日快照），"
                if not base else "`inventory` 历史数据已随基线提供（12 行），")
    A("8. **库存特征**：" + inv_line +
      "但 `data_spec.md` §6 明确库存是状态/快照数据、不作为本周每日特征；商品级可用库存需按配方折算、口径未定，"
      "本次数据集**不纳入** `stock_qty` 列（分工 §3.2 允许不纳入，要求在说明中注明），详见第八节边界。")
    A("")

    A("## 四、数据集样例（节选）")
    A("")
    header, rows = sample_rows(ROOT / "data" / "feature_dataset.csv", lambda r: True, 4)
    A("最早 4 行（2026-09-14，周一，非节假日）：")
    A("")
    A(md_table(header, rows))
    A("")
    header, rows = sample_rows(ROOT / "data" / "feature_dataset.csv", lambda r: r[6] == "0", 3)
    A("零销量行样例（`sales_qty = 0`、`order_count = 0`、`sales_amount = 0.00`，行仍保留）：")
    A("")
    A(md_table(header, rows))
    A("")
    header, rows = sample_rows(ROOT / "data" / "feature_dataset.csv", lambda r: r[10] == "1", 3)
    A("节假日行样例（`is_holiday = 1`，带 `holiday_name`）：")
    A("")
    A(md_table(header, rows))
    A("")

    A("## 五、SQL 质量检查结果（C01—C18）")
    A("")
    A("执行方式：`tools/run_quality_checks.py` 在同一会话把 `data/feature_dataset.csv` 装入临时表 `#w15_feature`，"
      "再执行 `sql/quality_checks.sql`；后台用 `orders` / `order_item` 独立重算比对，不改业务表。")
    A("")
    A(md_table(["编号", "检查项", "期望", "实际", "结果"],
               [[c["check_id"], c["check_name"], c["expected"], c["actual"], "通过" if c["pass"] else "失败"]
                for c in qc["checks"]]))
    A("")

    A("## 六、导出文件审计与泄漏负例")
    A("")
    A("### 6.1 CSV 审计（P01—P10，不依赖数据库）")
    A("")
    A(md_table(["编号", "检查项", "期望", "实际", "结果"],
               [[c["check_id"], c["check_name"], c["expected"], c["actual"], "通过" if c["pass"] else "失败"]
                for c in qc["csv_audit"]]))
    A("")
    A("### 6.2 泄漏负例测试（L1—L5）")
    A("")
    A("调用 `build_dataset.assert_no_leakage`：正常按日期切分必须通过；随机拆分、未来日期进入训练集、顺序颠倒、日期重叠必须报错。")
    A("")
    A(md_table(["用例", "期望", "实际", "说明"],
               [[c["case"], c["expect"], c["actual"], c["message"]] for c in qc["leakage_tests"]]))
    A("")

    A("## 七、问题与修复记录")
    A("")
    fixes = [
        ["上游历史 CSV 与 baseline 占位列不一致",
         "上游 `history_order_items.csv` 无 `order_item_id`、`history_inventory.csv` 带 `snapshot_date`（90 天 × 22 种原料）、"
         "`history_orders.csv` 多 4 个金额/会员列，而原 `verify_week15.py` 只按 baseline 列表装载",
         "在 `tools/verify_week15.py` 按 `input_mode` 分支列清单与表结构：上游使用 `tools/upstream_schema.sql`（与王鹏杰 `tools/load_history.py` DDL 对齐，`order_item_id` 为自增），"
         "空字符串 `member_id` 转 NULL、日期/时间/数值逐列绑定类型；上游装载 product 10 / orders 4816 / order_item 7184 / inventory 1980 行"],
        ["上游 `is_weekend` / `is_holiday` 输出类型为 `bit`",
         "pyodbc 把 `bit` 读成 Python `bool`，直接 `str()` 会写出 `True`/`False`，临时表按 `int` 装载会失败，且与 0/1 口径不一致",
         "`build_dataset.to_cell` 增加 `bool → 1/0` 分支；导出 CSV 中两列均为 0/1，C13、C14 复算 0 不符"],
        ["C12 首次以上游输入运行时失败：“holiday_name 不符=820”",
         "`data_spec.md` 规定非节假日 `holiday_name` 为空字符串；`quality_checks.sql` 原先把“非节假日且非 NULL”都判为不符，"
         "把 820 行空字符串误判为异常；同时 `load_temp` 早先的空串转 NULL 兼容处理已无必要",
         "按 `data_spec.md` 统一口径：`load_temp` 原样装入空字符串，C12 改为“节假日必须非空；非节假日为空（NULL 或空串）；"
         "必填列 NULL=0”；重跑 18/18 通过（820 = 900 行 − 80 行节假日）"],
        ["泄漏负例“测试集最早一天移入训练集”未报错",
         "这本来就是把 76/14 的按时间切分，不算泄漏（MAX(train) 仍小于 MIN(test)）",
         "改为“测试集最晚一天混入训练集（未来日期泄漏）”（必报错），保留顺序颠倒、日期重叠、随机拆分用例；5/5 通过"],
        ["`is_weekend` 若用 `DATENAME(WEEKDAY)` / `DATEPART(WEEKDAY)` 会受语言与 `DATEFIRST` 影响",
         "不同会话设置下同一日期可能得到不同结果",
         "改用 1900-01-01（周一）起的 `DATEDIFF(DAY, …) % 7 IN (5,6)`，确定性且不依赖会话设置；C13 复算 0 不符"],
        ["正式库 `product` 表 P011 当前 `status = '在售'`，与分工“P011 已下架”不一致",
         "正式库是 v1.0 基线，不是第 15 周合成快照；上游 `history_product.csv` 只含 P001—P010 十个在售商品，不含 P011 行",
         "不修改正式库；上游 `sql/feature_dataset.sql` 按 `status = N'在售'` 取到恰好 10 个商品，C06 确认数据集只含 P001—P010。该差异写入边界"],
    ]
    A(md_table(["现象", "原因", "处理 / 结果"], fixes))
    A("")

    A("## 八、已知边界")
    A("")
    A("1. **合成数据仅用于课程实验**，不代表真实门店经营，也不用于对外结论。")
    if base:
        A("2. **本次为 baseline 占位输入**：历史数据由 `baseline/generate_baseline.py`（seed=2026）生成，特征 SQL 为 `baseline/feature_dataset.sql`；"
          "陈建宇的导出、划分、检查与归档链路已验证可复现。黎子木、王鹏杰的正式文件入库后需重跑同一命令，CSV 数值、行数（仍应为 900/750/150）与哈希会随正式数据更新。")
    else:
        A("2. **本次使用上游输入**：`data/history_*.csv` 与 `sql/feature_dataset.sql` 均来自组员交付，未改写；"
          "历史 CSV 的 sha256 与 `data/history_manifest.json` 一致（见 `verify_week15.py` 写入的 `history_files`）。")
    A("3. **库存特征未纳入商品级数据集**：上游历史数据含 inventory（"
      + (f"{ev['history_load'].get('inventory', 0)} 行，{ev['history_load'].get('inventory_days', '—')} 天 × "
         f"{ev['history_load'].get('inventory_materials', '—')} 种原料每日快照" if not base else "12 行")
      + "），但 `data_spec.md` §6 明确库存不作为本周每日特征，“商品可用库存折算值”口径也未定；`stock_qty` 列本次不输出，"
      "若第 16 周需要库存特征，应先定口径再在 `feature_dataset.sql` 加列，不在本报告私自定义。")
    A("4. **节假日为手工固定映射**（中秋 1 天 + 国庆 7 天），未处理调休上班日；日期与名称在 `sql/feature_dataset.sql`"
      + ("" if base else "（上游）") + "与 `sql/quality_checks.sql` 中固定，非节假日 `holiday_name` 为空字符串，可复现。")
    A("5. **正式库 P011 状态与分工口径的差异**：正式库 `product.P011` 当前为 `在售`；本周未修改正式库，"
      "上游合成商品表只含 P001—P010 十行，特征 SQL 按 `status = '在售'` 取数得到 10 个商品，故数据集不含 P011。")
    A("6. **本报告只覆盖陈建宇 C1—C4**：不代签、不代勾黎子木（A1—A4）与王鹏杰（B1—B4）的验收项；三人交叉复核（D1）留待全组。")
    A("")

    A("## 九、复现步骤")
    A("")
    A("在 `session4/week15/` 目录下执行（使用含 pyodbc 的 `session 2/week7-9/.venv313` Python）：")
    A("")
    A("```powershell")
    A("# 正常情况上游 data/history_*.csv 与 sql/feature_dataset.sql 已存在，直接跑整链；")
    A("# 仅当上游缺失时会自动回退 baseline 占位（此时才需要生成占位历史数据，seed=2026）")
    A("# python -X utf8 baseline/generate_baseline.py")
    A("")
    A("# 整链：新建一次性库 → 装载历史数据 → 特征 SQL → 导出/划分 → 质量检查 → 删库")
    A("& \"../../session 2/week7-9/.venv313/Scripts/python.exe\" -X utf8 tools/verify_week15.py --label final")
    A("& \"../../session 2/week7-9/.venv313/Scripts/python.exe\" -X utf8 tools/verify_week15.py --label final-rerun")
    A("")
    A("# 可选：只重跑导出/划分或只重跑检查（需手动指定仍存在的一次性库）")
    A("#   python -X utf8 tools/build_dataset.py --database HeyTeaStoreDB_W15Test_<12hex>")
    A("#   python -X utf8 tools/run_quality_checks.py --database HeyTeaStoreDB_W15Test_<12hex>")
    A("")
    A("# 生成报告与截图（build_report 不连库；make_screenshots 需 Pillow 与 Chrome/Edge）")
    A("python -X utf8 tools/build_report.py")
    A("python -X utf8 tools/make_screenshots.py")
    A("```")
    A("")
    A("验收结果应为：`sql 18/18, csv 10/10, leakage 5/5, all_passed=True`；正式库 `HeyTeaStoreDB` 前后指纹一致；"
      "测试库 `HeyTeaStoreDB_W15Test_*` 已删除（只剩正式库）。")
    A("")

    out = ROOT / "result" / "quality_report.md"
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("wrote", out.relative_to(ROOT).as_posix(), len("\n".join(lines)), "chars")


if __name__ == "__main__":
    main()
