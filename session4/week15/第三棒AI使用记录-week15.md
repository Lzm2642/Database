# 第 15 周 AI 使用记录（陈建宇 · 第三棒）

> 范围：组员三（陈建宇）的第 15 周分工 —— C1 执行 `feature_dataset.sql` 生成完整数据集、C2 按时间划分训练/测试集并导出、C3 编写并执行质量检查 SQL、C4 质量报告/截图/最终归档。
> 本文只记录本人本周的 AI 使用过程；不代写黎子木（A1—A4）与王鹏杰（B1—B4）的产物，不代签。
> 日期：2026-12-22。
> 说明：前几节记录 baseline 占位跑通过程；上游合入后的最终结果见文末「上游文件合入后的适配与重跑（upstream）」，当前交付以 upstream 为准。

## 2026-12-22 任务解读与输入检查

**用户提示**：给出 `第15周任务分工.md`，说明「继续完成陈建宇的部分」。

**AI 输出摘要**：读取分工文档与 `第15周任务讲解.docx`，确认本人负责 C1—C4，对应交付物 D5 `data/feature_dataset.csv`、D6 `data/train.csv` / `data/test.csv`、D7 `sql/quality_checks.sql`、D9 `result/quality_report.md`、D10 `第15周结果/`。

检查仓库 `session4/week15/`：只有 `第15周任务讲解.docx`。黎子木的 `data_spec.md` / `sql/feature_dataset.sql` / `data/data_dictionary.md` 与王鹏杰的 `tools/generate_history.py` / `data/history_*.csv` 都还没入库；本地网络同步远端 main 也失败（`Recv failure: Connection was reset`），无法确认组员是否已在他处完成。

**处理决定**：不空等，也不冒充组员交付。按分工 §三 已定口径，在 `baseline/` 下做一份明确标注“占位”的可复现输入，把陈建宇 C1—C4 链路真正跑通；工具写成“上游优先、占位回退”，上游文件入库后同一条命令自动切换并重新生成结果。同时把 `第15周任务分工.md` 复制进 `session4/week15/` 作为仓库内分工底稿。

## 2026-12-22 口径确认与正式库只读查询

**AI 输出摘要**：只读查询正式库 `HeyTeaStoreDB`（用 `session 2/week7-9/.venv313` 的 pyodbc，系统默认 Python 没有 pyodbc）：

- SQL Server 2025 Express 17.0.1000.7，排序规则 `Chinese_PRC_CI_AS`；
- `product` 表 11 行：P001—P010 价格/category 已取到（P001 芝芝莓莓 32.00 … P010 三倍厚抹 28.00），**但 P011 当前 `status = '在售'`**，与分工 §3.1 “P011 已下架”不一致；
- `orders` / `order_item` 字段与 v1.0 基线一致（无 `original_amount` 等第 12 周新增列），说明正式库是旧基线，不是第 15 周合成快照。

**处理**：不改正式库；占位商品表按分工口径把 P011 设为 `已下架`，特征 SQL 只取 P001—P010；差异写入报告第七节和边界，提示黎子木在 `data_spec.md` 明确。另确定：90 天取 2026-09-14 ~ 2026-12-12，手工节假日映射为 2026-09-25 中秋节、2026-10-01 ~ 10-07 国庆节。

## 2026-12-22 占位历史数据与基线特征 SQL

**AI 输出摘要**：

1. `baseline/generate_baseline.py`（seed=2026）生成 4 张 CSV：商品 11 行、订单 2123 行（已完成 2007 / 已取消 116，约 5% 取消）、明细 3016 行、库存 12 行；日订单量随周末（×1.35）、中秋（×1.55）、国庆（×2.0）变化，订单金额 = Σ(quantity × unit_price)。
   - 自检曾报 `zero_sales_pairs=900`，排查发现统计零销量时把日期字符串和 `date` 对象混用比较，全部判成零；统一成 `date` 后为 63 个零销量组合。
2. `baseline/schema.sql`：为一次性测试库准备最小业务表（category/product/orders/order_item/inventory）与 5 个分类。
3. `baseline/feature_dataset.sql`：递归 CTE 生成 90 天 → 在售且 P001—P010 的 10 个商品 → 笛卡尔积网格 → LEFT JOIN 已完成订单明细聚合 → `COALESCE` 补 0 → 日期特征。`is_weekend` 不用 `DATENAME`/`DATEPART(WEEKDAY)`（受语言与 `DATEFIRST` 影响），改用 1900-01-01（周一）起 `DATEDIFF(DAY, …) % 7 IN (5,6)`。库存特征 `stock_qty` 按分工允许不纳入、在说明中注明，本次不输出该列。

在临时测试库实跑：900 行、12 列、63 行零销量，首行 `2026-09-14 P001 3 杯 2 单 96.00`。

## 2026-12-22 导出/划分工具（C1/C2）

**AI 输出摘要**：新建 `tools/build_dataset.py`：

- 只允许连接 `HeyTeaStoreDB_W15Test_<12hex>`；自动选 `sql/feature_dataset.sql`（上游）或 `baseline/feature_dataset.sql`（占位）；
- 导出前先做结构校验：列名顺序、900 行、90 天连续、每天 10 个商品、商品恰为 P001—P010、无重复、无负值，任一不过直接中止不导出；
- 按 `sale_date` 升序切分：前 75 天 train、最后 15 天 test（750/150 行）；
- `assert_no_leakage` 检查重复、交集、`MAX(train) < MIN(test)`；写 `data/export-manifest.json`（行数、日期、列、sha256、来源 SQL）。

**修过的问题**：`assert_no_leakage` 初稿误加了一条 `any(t > x for x in tr for t in te)`，正常切分时 test 日期本来就大于 train，会永远报错——已删除；同时清理了 `validate_structure` 里的死代码与文件行数统计的临时写法（改 `csv_row_count`）。

## 2026-12-22 质量检查 SQL 与执行工具（C3）

**AI 输出摘要**：

1. `sql/quality_checks.sql`：在临时表 `#w15_feature`（由 runner 按导出的 CSV 装入）上做 18 项检查（C01—C18），并后台用 `orders`/`order_item` 独立重算比对；输出 `check_id/check_name/expected/actual/pass/detail`。
2. `tools/run_quality_checks.py`：CSV 审计 P01—P10（表头、行数、日期、并集逐行相等、sha256 与 manifest 一致）+ 泄漏负例测试 L1—L5（随机拆分、未来日期进训练、顺序颠倒、重叠必须报错）+ 写 `result/quality-checks.json`。

**首跑结果与修复**：

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| SQL 17/18，C12 报 `holiday_name 不符=820` | CSV 中非节假日 `holiday_name` 是空字符串，装入临时表成了 `''`，而 SQL 口径是 NULL | `load_temp` 把 `holiday_name` 空串还原为 NULL；重跑 18/18（820 = 900 − 80 行节假日） |
| 泄漏负例 4/5，“测试集最早一天移入训练集”未报错 | 该构造实际是合法的 76/14 按时间切分（MAX(train) 仍 < MIN(test)），不算泄漏 | 改为“测试集最晚一天混入训练集（未来日期泄漏）”，保留重叠/顺序颠倒/随机拆分用例；5/5 通过 |

另用独立 Python 从 `baseline/history_*.csv` 重算了整张 900 行网格：差异 0 行；总销量 4229、总金额 116406.00 与明细合计一致；节假日 80 行（中秋 1 天 + 国庆 7 天）、周末 250 行（25 天）。

## 2026-12-22 整链、双跑与归档（C4）

**AI 输出摘要**：

- 新建 `tools/verify_week15.py`：一次性建库 `HeyTeaStoreDB_W15Test_<12hex>` → `baseline/schema.sql` → 装载 4 张历史 CSV → `export_dataset` → `run_checks` → 写 `result/final/build-evidence.json` → 删库 → 正式库前后指纹比对（20 张表，使用与第 12 周相同的 `COUNT_BIG + CHECKSUM_AGG(BINARY_CHECKSUM(*))` 算法）。
- 连续跑两次：`--label final-rerun`（库 `...50c57165c073`）与 `--label final`（库 `...b211aaac7349`），两次均 `sql 18/18, csv 10/10, leakage 5/5, all_passed=True`、`formal_db_unchanged=True`；三个 CSV 的 sha256、行数、划分、质量结果完全一致（`第15周结果/rerun-compare.json`）。
- 新建 `tools/build_report.py` 生成 `result/quality_report.md`；新建 `tools/make_screenshots.py` 用 Chrome 无头模式 + Pillow 渲染 4 张截图（含 HTML 源），并写 `result/screenshots/README.md` 注明是渲染图不是 SSMS 截图。
- 汇总到 `第15周结果/`：`README.md`、`阶段报告素材-第15周.md`、证据 JSON 拷贝（build-evidence / quality-checks / export-manifest / rerun-compare）。
- `第15周任务分工.md` 仅在验收清单勾选本人可复现项并追加交付状态；不代勾黎子木、王鹏杰与三人交叉复核。

## 2026-12-22 上游文件合入后的适配与重跑（upstream）

**触发**：用户要求把第 15 周提交 push 到远端；远端已有组员新提交（`9948d8e` 第 14 周复核、`fd87ba6` 第 15 周黎子木、`a43a46e` 第 15 周王鹏杰），推送被拒（fetch first）。先 `fetch` 再 `merge`，仅 `第15周任务分工.md` 冲突，保留本人已写验收与 §九 的版本，合并提交 `6377c6c`。

**上游文件核对**：`data_spec.md`、`sql/feature_dataset.sql`、`data/data_dictionary.md`（黎子木）；`tools/generate_history.py`、`tools/load_history.py`、`data/history_{product,orders,order_items,inventory}.csv`、`data/history_manifest.json`（王鹏杰，`W15-v1.0`，seed=2026）。实测行数：商品 10、订单 4816（已完成 4607 / 已取消 209）、明细 7184、库存 1980（90 天 × 22 种原料）；四文件 sha256 与 manifest 一致。

**适配（不改上游文件）**：

1. `tools/verify_week15.py`：按 `input_mode` 选择历史 CSV 列清单与建表 SQL；upstream 用新增的 `tools/upstream_schema.sql`（与王鹏杰 `load_history.py` 的 DDL 对齐，`order_item_id` 为自增），`_bind_upstream` 处理空字符串 `member_id → NULL`、日期/时间/Decimal 类型绑定。
2. `tools/build_dataset.py`：上游 `is_weekend`/`is_holiday` 为 `bit`，pyodbc 返回 Python `bool`，`to_cell` 增加 `bool → 1/0`。
3. `tools/run_quality_checks.py` + `sql/quality_checks.sql`：按 `data_spec.md` §3「非节假日 `holiday_name` 为空字符串」，`load_temp` 不再把空串转 NULL；C12 改为“节假日必须非空；非节假日为空（NULL 或空串）；必填列 NULL=0”。

**首跑与修复**：第一次 upstream 运行 SQL 17/18，C12 报 `holiday_name 不符=820`（820 = 900 − 80 行节假日，空串被旧规则误判）；按上条统一口径后重跑 18/18。

**最终 upstream 结果**：

- `input_mode=upstream`，`history_source=data`，特征 SQL `sql/feature_dataset.sql`（sha256 `337af6d74a90af65…`）；
- 900 行 = 10 商品 × 90 天，train 750（09-14~11-27）/ test 150（11-28~12-12），`MAX(train) < MIN(test)`；
- 零销量 30 行；总销量 7327、总金额 204288.00；已取消 209 单 / 299 行 / 数量 322，受影响网格 241 行；节假日 80 行、周末 250 行；
- SQL 18/18、CSV 审计 10/10、泄漏负例 5/5，`all_passed=True`；
- 双跑 `final`（库 `...121e5138629c`）与 `final-rerun`（库 `...45a90aaee098`）三个 CSV 的 sha256（`71166bc1…` / `8ab3ef46…` / `3451d2ae…`）完全一致，测试库已删除，正式库 20 表指纹一致；
- 同步更新 `result/quality_report.md`、`result/screenshots/`（重渲染，标注 upstream）、`第15周结果/`（README、阶段报告素材、证据拷贝、`rerun-compare.json`）与 `第15周任务分工.md` §七/§九。

**AI 角色**：AI 辅助合并远端、编写适配与绑定代码、定位 C12 口径冲突、更新文档数字；所有数值均来自实跑证据 JSON，未改写黎子木/王鹏杰的上游文件。

## AI 使用边界

1. AI 辅助写脚本、SQL、报告草稿；口径逐条对照 `第15周任务分工.md` §三确认，数值全部来自一次性测试库实跑与证据 JSON，不是模型编造。
2. `baseline/` 的占位输入在所有文档里都明确标注“不是组员交付物”；上游合入后当前结果已为 `input_mode = upstream`，占位仅作回退，未写成小组最终数据。
3. 只在一次性测试库操作；正式库只做只读指纹比对，未执行任何写入；测试库已删除，`sys.databases` 只剩正式库。
4. 不代签、不代勾他人验收项；三人交叉复核（D1）留待全组。
5. 结论以最新 upstream 重跑为准（`result/final/build-evidence.json` 与 `第15周结果/rerun-compare.json`）；若上游文件后续再变更，需重跑 `tools/verify_week15.py`。

## 2026-12-23 正式库快照复核

复核当前本机正式库 `HeyTeaStoreDB` 共 20 张用户表；已重跑 `verify_week15.py` 的 `final` 与 `final-rerun`，两份证据的 `tables_before/tables_after` 均为 20，`formal_db.unchanged=true`，质量结果仍为 `all_passed=true`。`第15周结果/` 中证据副本已同步更新。
