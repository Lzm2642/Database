# 第 15 周结果目录（陈建宇 · C1—C4 汇总）

本目录是第 15 周「销量数据集构造」中**陈建宇**负责部分的最终汇总：C1 执行特征 SQL 生成完整数据集、C2 按时间划分并导出训练/测试集、C3 编写并执行质量检查、C4 质量报告 / 截图 / 归档。
交付物 D5—D7、D9—D10 已按《第15周任务分工》落位；黎子木（`data_spec.md`、`sql/feature_dataset.sql`、`data/data_dictionary.md`）与王鹏杰（`tools/generate_history.py`、`data/history_*.csv`）的产物**不在本目录，也未由陈建宇改写**。

> **输入状态**：黎子木与王鹏杰的第 15 周上游文件已合入本仓库。本次整链 `input_mode = upstream`：历史数据用 `data/history_*.csv`（与 `data/history_manifest.json` 的 sha256 一致），特征 SQL 用 `sql/feature_dataset.sql`；`baseline/` 下的占位输入仅作为上游缺失时的回退，本次未使用。

## 一、文件清单

### 交付物（分工指定路径）

| 文件 | 交付物 | 内容 |
| --- | --- | --- |
| `../data/feature_dataset.csv` | D5 | 900 行 = 10 商品 × 90 天，12 列，UTF-8 BOM |
| `../data/train.csv` | D6 | 750 行，2026-09-14 ~ 2026-11-27（75 天） |
| `../data/test.csv` | D6 | 150 行，2026-11-28 ~ 2026-12-12（15 天） |
| `../sql/quality_checks.sql` | D7 | 18 项质量检查（C01—C18），输出 `check_id/check_name/expected/actual/pass/detail` |
| `../result/quality_report.md` | D9 | 质量报告：口径、文件清单、检查结果、修复记录、边界、复现 |
| `./` | D10 | 本目录：汇总、证据拷贝、报告素材、复现说明 |

### 本目录文件

| 文件 | 内容 |
| --- | --- |
| `README.md` | 本文件 |
| `阶段报告素材-第15周.md` | 可直接粘进阶段报告 v2.0 的文字素材（upstream 口径） |
| `build-evidence.json` | 整链证据（`result/final/build-evidence.json` 拷贝）：输入模式、装载行数、导出清单、质量汇总、正式库前后指纹 |
| `quality-checks.json` | 质量检查证据（`result/quality-checks.json` 拷贝）：18 项 SQL 检查 + 10 项 CSV 审计 + 5 项泄漏负例 |
| `export-manifest.json` | 导出清单（`data/export-manifest.json` 拷贝）：列顺序、行数、日期范围、划分、文件 sha256 |
| `rerun-compare.json` | 两次完整运行（`final` 与 `final-rerun`）一致性：导出文件 sha256、行数、质量结果全部一致 |

### 陈建宇新增的工具 / 证据（不覆盖组员路径）

```text
session4/week15/
├── baseline/                          ← 上游缺失时的占位回退（非组员交付，本次未使用）
│   ├── README.md
│   ├── generate_baseline.py           ← seed=2026，可复现
│   ├── schema.sql                     ← baseline 模式一次性测试库最小业务表
│   ├── feature_dataset.sql            ← 占位特征 SQL
│   └── history_{product,orders,order_items,inventory}.csv
├── tools/
│   ├── build_dataset.py               ← 执行特征 SQL、结构校验、导出、按日期 75/15 划分、manifest
│   ├── run_quality_checks.py          ← 执行 quality_checks.sql + CSV 审计 + 泄漏负例，写 quality-checks.json
│   ├── verify_week15.py               ← 整链：建一次性库 → 装载 → 导出 → 检查 → 删库 → 写证据
│   ├── upstream_schema.sql            ← upstream 模式一次性测试库最小业务表（对齐 load_history.py DDL）
│   ├── build_report.py                ← 由证据 JSON 生成 result/quality_report.md
│   └── make_screenshots.py            ← 渲染 4 张截图（HTML 源在 result/screenshots/_html/）
├── result/
│   ├── quality_report.md              ← D9
│   ├── quality-checks.json            ← 质量检查证据
│   ├── final/build-evidence.json      ← 最后一次整链证据（upstream）
│   ├── final-rerun/build-evidence.json ← 另一次整链证据（双跑对比用）
│   └── screenshots/                   ← 4 张 PNG + README.md + _html/
├── data/
│   ├── feature_dataset.csv / train.csv / test.csv
│   ├── export-manifest.json
│   └── history_*.csv / history_manifest.json   ← 王鹏杰上游历史数据
├── sql/feature_dataset.sql            ← 黎子木上游特征 SQL
└── 第三棒AI使用记录-week15.md           ← 陈建宇本周 AI 使用记录
```

## 二、结论速览（本次 `input_mode = upstream`）

| 指标 | 结果 |
| --- | --- |
| 数据输入 | 商品 10 行（P001—P010，均在售）；订单 4816 张（已完成 4607、已取消 209）；订单明细 7184 行；库存 1980 行（90 天 × 22 种原料快照） |
| 数据集 | **900 行** = 10 商品（P001—P010）× 90 天（2026-09-14 ~ 2026-12-12），12 列 |
| 唯一性 | `(sale_date, product_id)` 重复 0 组 |
| 日期 | 90 天连续无缺口；每天恰好 10 行 / 10 个商品 |
| 零销量 | 30 行无销售日保留，`sales_qty = 0`、`order_count = 0`、`sales_amount = 0.00` |
| 已完成口径 | 与 `orders.status='已完成'` 明细独立重算**差异 0 行**；已取消订单 209 张、明细 299 行、数量 322，均未计入（受影响网格 241 行） |
| 金额一致性 | `sales_amount = Σ(quantity × unit_price)`，总销量 7327、总金额 204288.00 与明细合计一致 |
| 训练 / 测试 | **750 / 150 行**；train 2026-09-14 ~ 2026-11-27，test 2026-11-28 ~ 2026-12-12 |
| 划分边界 | `MAX(train.sale_date) = 2026-11-27` 严格小于 `MIN(test.sale_date) = 2026-11-28` |
| SQL 检查 | **18/18 通过**（C01—C18） |
| CSV 审计 | **10/10 通过**（P01—P10） |
| 泄漏负例 | **5/5 通过**（随机拆分 / 未来日期进训练 / 顺序颠倒 / 日期重叠均报错） |
| 双跑一致 | `final` 与 `final-rerun` 三个 CSV 的 sha256、行数、质量结果完全一致 |
| 正式库 | `HeyTeaStoreDB` 前后指纹一致（20 张表，只比对未写入）；一次性测试库已删除 |

关键文件 sha256（完整值见 `export-manifest.json` / `rerun-compare.json`）：

| 文件 | 行数 | 字节 | sha256 |
| --- | ---: | ---: | --- |
| `data/feature_dataset.csv` | 900 | 52428 | `71166bc16c1e388f4b40c6208d96064a92e46d7c73925930cb8145217d9fd8c2` |
| `data/train.csv` | 750 | 43833 | `8ab3ef467f698f433c4c62bec26d9dc9d0448940f687c6844399ea83b26c8627` |
| `data/test.csv` | 150 | 8733 | `3451d2ae7d950469cb10c97700c708eae8cf7c4c275f664f7bcc6d8bc085395b` |

## 三、口径（与分工 §三 及 `data_spec.md` 一致）

1. **粒度**：一个商品一天一行。
2. **销量**：`sales_qty = SUM(order_item.quantity)`，只统计 `orders.status = '已完成'`，`已取消` 不计入。
3. **订单数**：`order_count = COUNT(DISTINCT order_id)`（当日含该商品的已完成订单数）。
4. **销售额**：`sales_amount = SUM(quantity × order_item.unit_price)`（成交单价，不是商品现价）。
5. **补零**：日期 × 商品笛卡尔积网格，LEFT JOIN 已完成明细聚合，`COALESCE` 补 0。
6. **日期特征**：`is_weekend` 用 1900-01-01（周一）起 `DATEDIFF % 7 IN (5,6)`；`is_holiday` / `holiday_name` 为手工映射（2026-09-25 中秋节、2026-10-01 ~ 10-07 国庆节，共 8 天）；非节假日 `holiday_name` 为空字符串。
7. **划分**：按 `sale_date` 升序，前 75 天训练、最后 15 天测试；不随机、不打乱。
8. **库存特征**：本次不纳入 `stock_qty` 列（`data_spec.md` §6 明确库存不作为每日历史特征，商品级可用库存折算口径未定；分工允许不纳入并在说明中注明）。

## 四、复现步骤

在 `session4/week15/` 目录下执行：

```powershell
# 1. 整链：新建一次性库 → 装载上游历史数据 → 特征 SQL → 导出/划分 → 质量检查 → 删库
& "../../session 2/week7-9/.venv313/Scripts/python.exe" -X utf8 tools/verify_week15.py --label final
& "../../session 2/week7-9/.venv313/Scripts/python.exe" -X utf8 tools/verify_week15.py --label final-rerun

# 2. 生成质量报告与截图（build_report 不连库；make_screenshots 需 Pillow）
python -X utf8 tools/build_report.py
python -X utf8 tools/make_screenshots.py
```

预期输出：

```text
input_mode=upstream history_source=data feature_sql=sql/feature_dataset.sql
rows: total=900 train=750 test=150 dates=90 products=10
split: train 2026-09-14~2026-11-27 | test 2026-11-28~2026-12-12 | max<min=True
quality: sql 18/18, csv 10/10, leakage 5/5, all_passed=True
formal_db_unchanged=True tables=19
```

补充说明：

- 上游 `data/history_*.csv` 缺失时，`tools/verify_week15.py` 才会回退 `baseline/` 占位（`input_mode=baseline`）；本次上游齐全，走 `upstream`，装载用 `tools/upstream_schema.sql`（与王鹏杰 `tools/load_history.py` DDL 对齐），按 `input_mode` 选择列清单并做类型绑定（空串 `member_id`→NULL、日期/时间/Decimal）。
- `tools/verify_week15.py` 运行时才 `import pyodbc`，所以必须用 `session 2/week7-9/.venv313` 的 Python；`build_report.py`、`make_screenshots.py` 不连库，`make_screenshots.py` 需 Pillow 与 Chrome/Edge。
- 本次最后两次整链的数据库名：`HeyTeaStoreDB_W15Test_121e5138629c`（final）、`HeyTeaStoreDB_W15Test_45a90aaee098`（final-rerun），均已删除；`sys.databases` 只剩正式库 `HeyTeaStoreDB`。

## 五、口径与边界

1. **上游产物归组员**：`data_spec.md`、`sql/feature_dataset.sql`、`data/data_dictionary.md` 为黎子木交付；`tools/generate_history.py`、`tools/load_history.py`、`data/history_*.csv`、`data/history_manifest.json` 为王鹏杰交付；陈建宇未改写这些文件，仅在 `verify_week15.py` 中适配其列结构与类型。
2. **`baseline/` 是占位回退**：仅在上游缺失时用于跑通链路，本次结果未使用；不能把占位数据写成组员成果。
3. **合成数据仅课程实验用**，不代表真实门店经营。
4. **正式库 P011 状态差异**：正式库 `product` 表 P011 当前是 `在售`（v1.0 基线）；上游 `history_product.csv` 只含 P001—P010 十行（均在售，不含 P011 行），上游 `feature_dataset.sql` 按 `status = N'在售'` 取到 10 个商品，数据集不含 P011。未修改正式库；差异写入 `result/quality_report.md` 第八节。
5. **不改他人产物**：`第15周任务讲解.docx` 未动；`第15周任务分工.md` 仅在验收清单里勾选陈建宇可复现项并补交付状态说明（见该文档 §七、§九），不碰黎子木、王鹏杰的文件路径；陈建宇新增工具与证据在 `tools/`、`result/`、`data/` 导出文件、`第15周结果/`。
6. **不代签**：分工文档无签字栏；验收清单只勾陈建宇可复现项，黎子木（A1—A4）、王鹏杰（B1—B4）与三人交叉复核（D1）留给对应成员与全组。
