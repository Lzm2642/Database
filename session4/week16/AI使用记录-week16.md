# Week16 AI 使用记录（黎子木）

- 日期：2026-12-23
- 周次：第四阶段 · 第16周
- 主题：简单线性回归预测
- 使用人：黎子木
- 使用工具：opencode / deepseek-v4.1-flash
- 记录方式：根据本周真实对话、命令执行结果和生成文件整理；AI 回复为操作摘要，不是伪造的逐字聊天导出。

## 一、本周 AI 使用目标

完成黎子木在 Week16 分工中的 A1—A4：

1. 确定预测特征、目标、时间范围和补货单位口径；
2. 构造无未来泄漏的时序特征；
3. 按商品训练线性回归模型；
4. 在时间测试集上评估并输出模型指标。

## 二、真实对话摘录

### 对话 1：读取第16/17周任务讲解并给出分工

**用户：**

> 根据Database-Systems-Principles-Lab\session4\第十七周任务讲解.docx，Database-Systems-Principles-Lab\session4\第十六周任务讲解.docx给出16.17周任务分工

**AI 执行：**

- 使用 `python-docx` 读取 `第十六周任务讲解.docx`、`第十七周任务讲解.docx`；
- 提取第16周“简单线性回归预测”的任务、作业和常见问题；
- 提取第17周“预测驱动的补货闭环”和最终 v3.0 交付要求；
- 拆分第16周“预测表、模型、主流程、验证”和第17周“最新有效预测、补货事务、反馈、总报告”的任务；
- 生成两份任务分工文档。

**产出：**

- `session4/week16/第16周任务分工.md`
- `session4/week17/第17周任务分工.md`

### 对话 2：完成黎子木 Week16 任务

**用户：**

> 现在完成我week16的任务

**AI 执行：**

1. 查看 `session4/week16/` 当前文件，确认只有任务分工；
2. 读取 Week15 的 `feature_dataset.csv`，确认 900 行、10 个在售商品、90 天；
3. 编写 `prediction_spec.md`：
   - 目标为次日 `sales_qty`；
   - 特征为 `lag_1`、`lag_7`、`rolling_mean_7`、`day_of_week`、`is_weekend`、`is_holiday`；
   - 滚动均值不包含当天；
   - 训练集 2026-09-14 至 2026-11-27；
   - 测试集 2026-11-28 至 2026-12-12；
   - 不允许随机拆分；
   - 预测值保留原始值和非负值。
4. 编写 `tools/modeling.py`：
   - 按商品排序构造滞后和滚动特征；
   - 每个在售商品单独拟合 `LinearRegression`；
   - 前 7 天窗口预热不参与训练；
   - 测试集 150 行不进入训练；
   - 计算 MAE、RMSE、R²，并与 `lag_1` 基线比较；
   - 输出预测样例、模型系数和汇总 JSON。
5. 运行 `modeling.py`，得到：
   - 训练集 680 行；
   - 测试集 150 行；
   - 10 个商品；
   - 总体 MAE 2.3297；
   - 总体 RMSE 3.0567；
   - 总体 R² 0.6457；
   - `lag_1` 基线 MAE 3.6467。
6. 生成 `第16周黎子木任务结果.md`，说明实现功能、指标和交接边界。

**产出：**

- `prediction_spec.md`
- `tools/modeling.py`
- `result/model_metrics.md`
- `result/prediction_sample.csv`
- `result/model_coefficients.csv`
- `result/modeling_summary.json`
- `第16周黎子木任务结果.md`

### 对话 3：提交并推送 Week16 成果

**用户：**

> 提交当前仓库并推送

**AI 执行：**

- 提交第15周正式库快照修正；
- 提交第16周黎子木建模、评估和结果说明；
- 提交第16/17周任务分工及任务讲解归档；
- 使用代理推送 `main`。

**提交：**

```text
b6ceb29 session4: 修正第15周正式库快照为20张表并重跑证据
f541c11 session4: 完成第16周黎子木建模与补充16/17周任务分工
```

### 对话 4：生成本周 AI 使用记录

**用户：**

> 把week16我和你的对话加入week16 ailog

**AI 执行：**

- 按本周真实对话顺序整理；
- 保留用户原始需求；
- 记录 AI 操作、产出、验证结果和边界；
- 不补造未发生的对话。

**产出：**

- `session4/week16/AI使用记录-week16.md`

## 三、本周 AI 实际完成的功能

### 1. 特征工程

`tools/modeling.py` 实现：

- `lag_1`：同一商品前 1 天销量；
- `lag_7`：同一商品前 7 天销量；
- `rolling_mean_7`：同一商品前 7 天销量均值，不包含当天；
- `day_of_week`：星期；
- `is_weekend`：周末标记；
- `is_holiday`：节假日标记。

所有特征均不使用预测日期之后的销量，避免未来数据泄漏。

### 2. 按商品线性回归

- 10 个商品各自拟合一个 `LinearRegression`；
- 训练集实际 680 行（每商品 68 行，前 7 天预热剔除）；
- 测试集 150 行（每商品 15 行）；
- 训练集最大日期 2026-11-27，测试集最小日期 2026-11-28；
- 测试集不参与训练。

### 3. 评估与输出

- `result/model_metrics.md`：整体和分商品 MAE、RMSE、R²、lag1 基线对比；
- `result/prediction_sample.csv`：150 条测试集预测结果；
- `result/model_coefficients.csv`：10 个商品的截距和特征系数；
- `result/modeling_summary.json`：机器可读汇总。

### 4. 结果解释

总体 MAE 2.3297 低于 lag1 基线 3.6467，简单线性回归在该合成数据集上有一定预测价值。部分商品测试集 R² 为负，说明其最后 15 天销量波动大或线性关系弱；报告已如实保留，没有隐藏负值指标。

## 四、AI 使用边界

1. AI 生成的模型代码在 Week15 特征数据集上实际运行，不是只生成文本；
2. AI 未修改 Week15 原始数据；
3. AI 未创建 `prediction_run` / `prediction_result` 数据库表，这部分属于王鹏杰；
4. AI 未编写完整 `train_predict.py` 数据库写回主流程，这部分属于陈建宇；
5. AI 未实现 Week17 预测驱动补货事务；
6. 模型只使用课程实验合成数据，不代表真实门店经营预测结论。

## 五、本周交付清单

```text
session4/week16/
├── 第16周任务分工.md
├── 第16周黎子木任务结果.md
├── prediction_spec.md
├── tools/
│   └── modeling.py
├── result/
│   ├── model_metrics.md
│   ├── prediction_sample.csv
│   ├── model_coefficients.csv
│   └── modeling_summary.json
└── AI使用记录-week16.md
```

以上为黎子木端 Week16 的真实 AI 使用记录。
