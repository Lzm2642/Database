# 第 15 周质量检查报告：销量数据集构造

> 负责人：陈建宇（第三棒，C1—C4）　对应交付物：`data/feature_dataset.csv`（D5）、`data/train.csv` / `data/test.csv`（D6）、`sql/quality_checks.sql`（D7）、`result/quality_report.md`（D9）、`第15周结果/`（D10）。
> 生成时间（UTC）：2026-12-23T02:49:12Z　|　证据：`result/final/build-evidence.json`、`result/quality-checks.json`、`data/export-manifest.json`。

## 一、结论摘要

| 项目 | 结果 |
| --- | --- |
| 数据集行数 | 900 行 = 10 个商品 × 90 天（2026-09-14 ~ 2026-12-12） |
| 合计（900 行） | `sales_qty` = 7327 杯/件，`sales_amount` = 204288.00 元；零销量行 30 行 |
| 训练集 / 测试集 | 750 行 / 150 行（train 2026-09-14 ~ 2026-11-27；test 2026-11-28 ~ 2026-12-12） |
| 划分边界 | `MAX(train.sale_date) = 2026-11-27` 严格小于 `MIN(test.sale_date) = 2026-11-28` |
| SQL 质量检查 | 18/18 通过（`sql/quality_checks.sql`，C01—C18） |
| CSV 审计 | 10/10 通过（表头、行数、日期切分、哈希、逐行并集，P01—P10） |
| 泄漏负例测试 | 5/5 通过（随机拆分等必须报错，L1—L5） |
| 总体 | **all_passed = true** |
| 输入模式 | `upstream`（历史数据 `data/history_*.csv`；特征 SQL `sql/feature_dataset.sql`） |
| 正式库 | `HeyTeaStoreDB` 前后指纹一致：true（20 张表，只比对未写入） |

## 二、环境与数据版本

| 项 | 值 |
| --- | --- |
| 实例 | `lpc:.\SQLEXPRESS`（一次性测试库 `HeyTeaStoreDB_W15Test_121e5138629c`，执行完已删除） |
| SQL Server | Microsoft SQL Server 2022 (RTM) - 16.0.1000.6 (X64) Oct 8 2022 05:58:25 Copyright (C) 2022 Microsoft Corporation Express Edition (64-bit) on Windows 10 Home China 10.0 <X64> (Build 26300: ) (Hypervisor) |
| 排序规则 | Chinese_PRC_CI_AS |
| 历史数据装载 | product 10 行，orders 4816 行（已完成 4607，已取消 209），order_item 7184 行，inventory 1980 行（90 天 × 22 种原料每日快照）；在售商品 10 个 |
| 装载用表结构 | `tools/upstream_schema.sql`（一次性测试库最小业务表，非正式库） |
| 特征 SQL | `sql/feature_dataset.sql`，sha256 `d041ed431c6cca93…` |
| 检查 SQL | `sql/quality_checks.sql`，sha256 `ba46ebf8ea10d160…` |

数据文件（均为 UTF-8 BOM CSV，字段顺序见 `data/export-manifest.json` 的 `columns`）：

| 文件 | 行数（不含表头） | 字节 | sha256（前 16 位） |
| --- | --- | --- | --- |
| `data/feature_dataset.csv` | 900 | 52428 | `71166bc16c1e388f…` |
| `data/train.csv` | 750 | 43833 | `8ab3ef467f698f43…` |
| `data/test.csv` | 150 | 8733 | `3451d2ae7d950469…` |

历史输入文件哈希：`history_product.csv` `1b3581e9f404…`；`history_orders.csv` `4777284d777f…`；`history_order_items.csv` `33ffe7edc1d7…`；`history_inventory.csv` `17f18aa35278…`

## 三、口径（与《第15周任务分工》§三 一致）

1. **粒度**：一个商品一天一行；日期 2026-09-14 ~ 2026-12-12 共 90 个连续自然日；商品为在售的 P001—P010 共 10 个（P011 已下架，不纳入）。
2. **销量**：`sales_qty = SUM(order_item.quantity)`，仅统计 `orders.status = '已完成'`；`已取消` 不计入。
3. **订单数**：`order_count = COUNT(DISTINCT orders.order_id)`，口径为“当日包含该商品的已完成订单数”。
4. **销售额**：`sales_amount = SUM(order_item.quantity * order_item.unit_price)`，按成交单价（明细快照）而非商品现价。
5. **补零**：先用“90 个日期 × 10 个商品”笛卡尔积建完整网格，再 LEFT JOIN 已完成订单明细聚合，`COALESCE` 补 0；无销售日保留行。
6. **日期特征**：`is_weekend` 按 1900-01-01（周一）起 `DATEDIFF(DAY, …, sale_date) % 7 IN (5,6)` 判定，不依赖 `DATEFIRST` 或语言设置；`is_holiday` / `holiday_name` 用手工固定映射：2026-09-25 中秋节，2026-10-01 ~ 2026-10-07 国庆节（8 天），非节假日 `holiday_name` 为空字符串（`data_spec.md` §3）。
7. **划分**：按 `sale_date` 升序，前 75 天为 `train.csv`，最后 15 天为 `test.csv`；不随机、不打乱。
8. **库存特征**：`inventory` 历史数据已随上游提供（1980 行，90 天 × 22 种原料的每日快照），但 `data_spec.md` §6 明确库存是状态/快照数据、不作为本周每日特征；商品级可用库存需按配方折算、口径未定，本次数据集**不纳入** `stock_qty` 列（分工 §3.2 允许不纳入，要求在说明中注明），详见第八节边界。

## 四、数据集样例（节选）

最早 4 行（2026-09-14，周一，非节假日）：

| sale_date | product_id | product_code | product_name | category_id | price | sales_qty | order_count | sales_amount | is_weekend | is_holiday | holiday_name |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-09-14 | 1 | P001 | 芝芝莓莓 | 2 | 32.00 | 14 | 14 | 448.00 | 0 | 0 |  |
| 2026-09-14 | 2 | P002 | 多肉葡萄 | 2 | 29.00 | 11 | 11 | 319.00 | 0 | 0 |  |
| 2026-09-14 | 3 | P003 | 多肉芒芒甘露 | 2 | 32.00 | 5 | 5 | 160.00 | 0 | 0 |  |
| 2026-09-14 | 4 | P004 | 多肉桃桃 | 2 | 28.00 | 11 | 11 | 308.00 | 0 | 0 |  |

零销量行样例（`sales_qty = 0`、`order_count = 0`、`sales_amount = 0.00`，行仍保留）：

| sale_date | product_id | product_code | product_name | category_id | price | sales_qty | order_count | sales_amount | is_weekend | is_holiday | holiday_name |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-09-14 | 10 | P010 | 三倍厚抹 | 5 | 28.00 | 0 | 0 | 0.00 | 0 | 0 |  |
| 2026-09-17 | 6 | P006 | 芝芝金凤茶王 | 1 | 27.00 | 0 | 0 | 0.00 | 0 | 0 |  |
| 2026-09-17 | 8 | P008 | 茉莉初雪 | 3 | 18.00 | 0 | 0 | 0.00 | 0 | 0 |  |

节假日行样例（`is_holiday = 1`，带 `holiday_name`）：

| sale_date | product_id | product_code | product_name | category_id | price | sales_qty | order_count | sales_amount | is_weekend | is_holiday | holiday_name |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-09-25 | 1 | P001 | 芝芝莓莓 | 2 | 32.00 | 21 | 19 | 672.00 | 0 | 1 | 中秋节 |
| 2026-09-25 | 2 | P002 | 多肉葡萄 | 2 | 29.00 | 26 | 23 | 754.00 | 0 | 1 | 中秋节 |
| 2026-09-25 | 3 | P003 | 多肉芒芒甘露 | 2 | 32.00 | 10 | 8 | 320.00 | 0 | 1 | 中秋节 |

## 五、SQL 质量检查结果（C01—C18）

执行方式：`tools/run_quality_checks.py` 在同一会话把 `data/feature_dataset.csv` 装入临时表 `#w15_feature`，再执行 `sql/quality_checks.sql`；后台用 `orders` / `order_item` 独立重算比对，不改业务表。

| 编号 | 检查项 | 期望 | 实际 | 结果 |
| --- | --- | --- | --- | --- |
| C01 | 行数 = 10 个商品 × 90 天 = 900 | 900 | 900 | 通过 |
| C02 | (sale_date, product_id) 唯一，无重复 | 重复组=0 | 重复组=0 | 通过 |
| C03 | 日期跨度 90 天：2026-09-14 ~ 2026-12-12 | 90 天：2026-09-14 ~ 2026-12-12 | 90 天：2026-09-14 ~ 2026-12-12 | 通过 |
| C04 | 日期连续，90 天无缺口 | 相邻日期差均为 1 天，缺口=0 | 缺口=0 | 通过 |
| C05 | 每天都有 10 个商品（10 行 / 10 个不同 product_id） | 每天 10 行、10 个商品，异常天=0 | 行数 min=10, max=10；商品 min=10, max=10 | 通过 |
| C06 | 商品范围恰为在售 10 个：P001—P010 | 10 个编码，越界行=0 | 编码数=10，product_id 数=10，越界行=0 | 通过 |
| C07 | 无销售日期保留并补 0（零销量行存在且三指标全 0） | 零销量行>0 且其中非 0 行=0 | 零销量行=30，其中非 0=0 | 通过 |
| C08 | 销量/订单数/金额与已完成订单明细重算一致 | 差异行=0 | 差异行=0 | 通过 |
| C09 | 已取消订单存在且未计入销量 | 已取消明细>0 且受影响网格行>0 | 已取消订单=209，已取消明细行=299，取消数量=322，受影响网格行=241 | 通过 |
| C10 | 零销量与正销量的内部关系自洽 | 零销量: order_count=0、sales_amount=0；正销量: order_count>=1、sales_amount>0 | 零销量但订单数非0=0，正销量但无订单=0，正销量但金额<=0=0 | 通过 |
| C11 | 无负数指标 | 负数行=0 | 负数行=0 | 通过 |
| C12 | 必填列无 NULL；holiday_name 仅在节假日非空 | 必填 NULL=0，holiday_name 规则不符=0 | 必填 NULL=0，holiday_name 不符=0 | 通过 |
| C13 | is_weekend 与真实周末一致 | 不符行=0 | 不符行=0 | 通过 |
| C14 | is_holiday / holiday_name 与固定节假日映射一致，且至少含 2 个节日 | 不符行=0，节日行>0，节日名称>=2 | 不符行=0，节假日网格行=80，节日名称数=2 | 通过 |
| C15 | 同一商品各行的编码/名称/分类/价格一致 | 属性冲突商品=0 | 属性冲突商品=0 | 通过 |
| C16 | 按日期先后划分：train 75 天 / test 15 天，MAX(train) < MIN(test) | 75 天 / 15 天，且 MAX(train) < MIN(test) | train=75 天（2026-09-14 ~ 2026-11-27）；test=15 天（2026-11-28 ~ 2026-12-12） | 通过 |
| C17 | 划分后行数：train 750 / test 150 | train=750，test=150 | train=750，test=150 | 通过 |
| C18 | 训练集与测试集日期不交叉、无重叠 | 交叉日期=0 | 交叉日期=0 | 通过 |

## 六、导出文件审计与泄漏负例

### 6.1 CSV 审计（P01—P10，不依赖数据库）

| 编号 | 检查项 | 期望 | 实际 | 结果 |
| --- | --- | --- | --- | --- |
| P01 | 三个 CSV 表头均为 12 列且顺序一致 | 特征：12 列 | feature=12 列，train=12 列，test=12 列 | 通过 |
| P02 | 行数：feature=900，train=750，test=150 | 900 / 750 / 150 | 900 / 750 / 150 | 通过 |
| P03 | 训练集 75 个日期、测试集 15 个日期 | 75 / 15 | 75 / 15 | 通过 |
| P04 | MAX(train.sale_date) < MIN(test.sale_date) | 严格小于 | 2026-11-27 < 2026-11-28 | 通过 |
| P05 | train 与 test 日期无交集、无交叉 | 交集=0 | 交集=0 | 通过 |
| P06 | train 与 test 并集等于全部 90 个日期且无遗漏 | 90 个日期 | 并集=90 | 通过 |
| P07 | train ∪ test 逐行等于 feature_dataset（不重不漏） | 等于 | 行数 750+150=900，feature=900 | 通过 |
| P08 | test 为日期最晚的 15 天连续区间 | 2026-11-28 ~ 2026-12-12 | 2026-11-28 ~ 2026-12-12 | 通过 |
| P09 | train 为日期最早的 75 天连续区间 | 2026-09-14 ~ 2026-11-27 | 2026-09-14 ~ 2026-11-27 | 通过 |
| P10 | 三个 CSV 的 sha256 与 export-manifest.json 一致 | 全部一致 | feature_dataset.csv=一致；train.csv=一致；test.csv=一致 | 通过 |

### 6.2 泄漏负例测试（L1—L5）

调用 `build_dataset.assert_no_leakage`：正常按日期切分必须通过；随机拆分、未来日期进入训练集、顺序颠倒、日期重叠必须报错。

| 用例 | 期望 | 实际 | 说明 |
| --- | --- | --- | --- |
| 正常按日期切分（前 75 天 / 后 15 天） | 通过 | 通过 | 未报错 |
| 随机拆分（shuffle 后前 75 天作 train） | 报错 | 报错 | 时间顺序错误：MAX(train)=2026-12-12 不小于 MIN(test)=2026-09-27 |
| 测试集最晚一天混入训练集（未来日期泄漏） | 报错 | 报错 | 时间顺序错误：MAX(train)=2026-12-12 不小于 MIN(test)=2026-11-28 |
| train 与 test 顺序颠倒 | 报错 | 报错 | 时间顺序错误：MAX(train)=2026-12-12 不小于 MIN(test)=2026-09-14 |
| train 与 test 存在日期重叠 | 报错 | 报错 | 训练集与测试集日期重叠：['2026-11-28'] |

## 七、问题与修复记录

| 现象 | 原因 | 处理 / 结果 |
| --- | --- | --- |
| 上游历史 CSV 与 baseline 占位列不一致 | 上游 `history_order_items.csv` 无 `order_item_id`、`history_inventory.csv` 带 `snapshot_date`（90 天 × 22 种原料）、`history_orders.csv` 多 4 个金额/会员列，而原 `verify_week15.py` 只按 baseline 列表装载 | 在 `tools/verify_week15.py` 按 `input_mode` 分支列清单与表结构：上游使用 `tools/upstream_schema.sql`（与王鹏杰 `tools/load_history.py` DDL 对齐，`order_item_id` 为自增），空字符串 `member_id` 转 NULL、日期/时间/数值逐列绑定类型；上游装载 product 10 / orders 4816 / order_item 7184 / inventory 1980 行 |
| 上游 `is_weekend` / `is_holiday` 输出类型为 `bit` | pyodbc 把 `bit` 读成 Python `bool`，直接 `str()` 会写出 `True`/`False`，临时表按 `int` 装载会失败，且与 0/1 口径不一致 | `build_dataset.to_cell` 增加 `bool → 1/0` 分支；导出 CSV 中两列均为 0/1，C13、C14 复算 0 不符 |
| C12 首次以上游输入运行时失败：“holiday_name 不符=820” | `data_spec.md` 规定非节假日 `holiday_name` 为空字符串；`quality_checks.sql` 原先把“非节假日且非 NULL”都判为不符，把 820 行空字符串误判为异常；同时 `load_temp` 早先的空串转 NULL 兼容处理已无必要 | 按 `data_spec.md` 统一口径：`load_temp` 原样装入空字符串，C12 改为“节假日必须非空；非节假日为空（NULL 或空串）；必填列 NULL=0”；重跑 18/18 通过（820 = 900 行 − 80 行节假日） |
| 泄漏负例“测试集最早一天移入训练集”未报错 | 这本来就是把 76/14 的按时间切分，不算泄漏（MAX(train) 仍小于 MIN(test)） | 改为“测试集最晚一天混入训练集（未来日期泄漏）”（必报错），保留顺序颠倒、日期重叠、随机拆分用例；5/5 通过 |
| `is_weekend` 若用 `DATENAME(WEEKDAY)` / `DATEPART(WEEKDAY)` 会受语言与 `DATEFIRST` 影响 | 不同会话设置下同一日期可能得到不同结果 | 改用 1900-01-01（周一）起的 `DATEDIFF(DAY, …) % 7 IN (5,6)`，确定性且不依赖会话设置；C13 复算 0 不符 |
| 正式库 `product` 表 P011 当前 `status = '在售'`，与分工“P011 已下架”不一致 | 正式库是 v1.0 基线，不是第 15 周合成快照；上游 `history_product.csv` 只含 P001—P010 十个在售商品，不含 P011 行 | 不修改正式库；上游 `sql/feature_dataset.sql` 按 `status = N'在售'` 取到恰好 10 个商品，C06 确认数据集只含 P001—P010。该差异写入边界 |

## 八、已知边界

1. **合成数据仅用于课程实验**，不代表真实门店经营，也不用于对外结论。
2. **本次使用上游输入**：`data/history_*.csv` 与 `sql/feature_dataset.sql` 均来自组员交付，未改写；历史 CSV 的 sha256 与 `data/history_manifest.json` 一致（见 `verify_week15.py` 写入的 `history_files`）。
3. **库存特征未纳入商品级数据集**：上游历史数据含 inventory（1980 行，90 天 × 22 种原料每日快照），但 `data_spec.md` §6 明确库存不作为本周每日特征，“商品可用库存折算值”口径也未定；`stock_qty` 列本次不输出，若第 16 周需要库存特征，应先定口径再在 `feature_dataset.sql` 加列，不在本报告私自定义。
4. **节假日为手工固定映射**（中秋 1 天 + 国庆 7 天），未处理调休上班日；日期与名称在 `sql/feature_dataset.sql`（上游）与 `sql/quality_checks.sql` 中固定，非节假日 `holiday_name` 为空字符串，可复现。
5. **正式库 P011 状态与分工口径的差异**：正式库 `product.P011` 当前为 `在售`；本周未修改正式库，上游合成商品表只含 P001—P010 十行，特征 SQL 按 `status = '在售'` 取数得到 10 个商品，故数据集不含 P011。
6. **本报告只覆盖陈建宇 C1—C4**：不代签、不代勾黎子木（A1—A4）与王鹏杰（B1—B4）的验收项；三人交叉复核（D1）留待全组。

## 九、复现步骤

在 `session4/week15/` 目录下执行（使用含 pyodbc 的 `session 2/week7-9/.venv313` Python）：

```powershell
# 正常情况上游 data/history_*.csv 与 sql/feature_dataset.sql 已存在，直接跑整链；
# 仅当上游缺失时会自动回退 baseline 占位（此时才需要生成占位历史数据，seed=2026）
# python -X utf8 baseline/generate_baseline.py

# 整链：新建一次性库 → 装载历史数据 → 特征 SQL → 导出/划分 → 质量检查 → 删库
& "../../session 2/week7-9/.venv313/Scripts/python.exe" -X utf8 tools/verify_week15.py --label final
& "../../session 2/week7-9/.venv313/Scripts/python.exe" -X utf8 tools/verify_week15.py --label final-rerun

# 可选：只重跑导出/划分或只重跑检查（需手动指定仍存在的一次性库）
#   python -X utf8 tools/build_dataset.py --database HeyTeaStoreDB_W15Test_<12hex>
#   python -X utf8 tools/run_quality_checks.py --database HeyTeaStoreDB_W15Test_<12hex>

# 生成报告与截图（build_report 不连库；make_screenshots 需 Pillow 与 Chrome/Edge）
python -X utf8 tools/build_report.py
python -X utf8 tools/make_screenshots.py
```

验收结果应为：`sql 18/18, csv 10/10, leakage 5/5, all_passed=True`；正式库 `HeyTeaStoreDB` 前后指纹一致；测试库 `HeyTeaStoreDB_W15Test_*` 已删除（只剩正式库）。

