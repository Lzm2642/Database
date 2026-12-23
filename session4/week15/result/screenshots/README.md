# 第 15 周截图（陈建宇 · C4）

| 文件 | 内容 |
| --- | --- |
| `01_数据集总览_900行.png` | 900 行 / 90 天 / 10 商品 / 30 零销量行 / 0 重复 + `feature_dataset.csv` 节选（含 1 行零销量、1 行节假日） |
| `02_质量检查_SQL_18项全过.png` | `sql/quality_checks.sql` C01—C18 实测值与通过情况，18/18 |
| `03_训练测试按日期划分.png` | train 75 天 / test 15 天时间条、`MAX(train) < MIN(test)`、5 个泄漏负例 |
| `04_CSV审计与零销量样例.png` | CSV 审计 P01—P10、零销量行样例、节假日行样例 |

说明：

- 这些图是**渲染图**（由 `tools/make_screenshots.py` 用 Chrome/Edge 无头模式把 HTML 渲染成 PNG），**不是 SSMS 截图**；HTML 源在 `_html/`，可重放。
- 图中所有数字来自 `result/final/build-evidence.json`、`result/quality-checks.json`、`data/export-manifest.json` 与 `data/feature_dataset.csv`，与 `result/quality_report.md` 一致。
- 截图内标注了数据库名（一次性测试库，已删除）与 `input_mode = upstream`（上游输入）；本次已按 upstream 重跑并重新生成。
