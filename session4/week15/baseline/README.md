# baseline/ —— 陈建宇第 15 周链路用的“占位输入”（不是组员交付物）

## 为什么有这个目录

第 15 周分工里，陈建宇负责 C1—C4（执行特征 SQL → 导出/划分 → 质量检查 → 报告归档），前置输入是：

- 黎子木：`data_spec.md`、`sql/feature_dataset.sql`、`data/data_dictionary.md`
- 王鹏杰：`tools/generate_history.py`、`data/history_*.csv`

开始做本人部分时（2026-12-22），这些文件都还没入库。为了不空转、又能让链路真正跑起来，本目录按《第15周任务分工》§三的统一口径放了一份**占位输入**；
后续黎子木与王鹏杰的上游文件已合入仓库，**当前正式结果（`input_mode = upstream`）不采用本目录**，本目录只保留作上游缺失时的回退。
`tools/verify_week15.py` 采用“上游优先、占位回退”：

| 条件 | 采用的输入 | `input_mode` |
| --- | --- | --- |
| `data/history_product.csv`、`history_orders.csv`、`history_order_items.csv`、`history_inventory.csv` 四个都在 **且** `sql/feature_dataset.sql` 存在 | 组员交付 | `upstream` |
| 否则 | 本目录 | `baseline` |

上游文件到位后，不需要改代码：直接重跑 `tools/verify_week15.py`，会重新生成 `data/feature_dataset.csv`、`train.csv`、`test.csv`、`result/quality-checks.json`、`result/quality_report.md`，并在报告里改为 upstream 口径。**本目录的产物在任何文档里都不能写成黎子木或王鹏杰的交付。**

## 目录内容

| 文件 | 说明 |
| --- | --- |
| `generate_baseline.py` | 可复现占位历史数据生成器，固定 `seed=2026`（重复运行逐字节一致） |
| `schema.sql` | 最小业务表（category / product / orders / order_item / inventory）与 5 个分类种子，仅供一次性测试库装载用 |
| `feature_dataset.sql` | 占位特征 SQL：递归日期 CTE + 10 商品网格 + 已完成订单聚合 + 补 0 + 周末/节假日标记 |
| `history_product.csv` | 11 个商品（P001—P010 在售，P011 已下架） |
| `history_orders.csv` | 2123 张订单（已完成 2007，已取消 116） |
| `history_order_items.csv` | 3016 行明细 |
| `history_inventory.csv` | 12 行原料库存快照（material_id、quantity、safety_stock） |

## 占位数据口径

- 日期：2026-09-14 ~ 2026-12-12，90 个连续自然日。
- 商品：P001—P010 在售（编号、名称、分类、价格与正式库一致）；P011 设为已下架。
- 每天订单量 = 20 × 日因子 × U(0.88, 1.12)：普通日 1.0；周末 1.35；中秋节（2026-09-25）1.55；国庆节（2026-10-01 ~ 10-07）2.0。
- 每单 1—2 个不同商品，数量 1—3 杯（权重 60/30/10），`unit_price = 商品基础售价`，`orders.amount = Σ(quantity × unit_price)`。
- 约 5% 订单为 `已取消`（保留明细），用于验证“只统计已完成”的过滤口径。
- 结果：订单 2123（已完成 2007 / 已取消 116），明细 3016；10×90 网格中有 63 个“商品—日期”组合零销量，需要补 0 保留；节假日 8 天；周末 25 天。

## 已知差异 / 边界

1. **正式库 P011 状态与分工不一致**：正式库 `HeyTeaStoreDB.product` 中 P011 当前为 `在售`（v1.0 基线），分工 §3.1 写的是“P011 已下架”。占位数据按分工口径把 P011 设为 `已下架`，不改正式库；该差异已写入 `result/quality_report.md` 第七节，等 `data_spec.md` 明确。
2. 占位数据只是为了把陈建宇负责的导出、划分、质量检查、报告链路跑通；**不是**王鹏杰的合成数据，也没有走他的入库流程（正式库/完整 20 表测试库）。
3. 节假日为手工固定映射（中秋 1 天 + 国庆 7 天），未处理调休上班日。
4. 本目录不参与第 16 周预测建模；上游数据替换后，本目录可保留作对照或删除（提交时请与全组确认）。
