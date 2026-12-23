# 第 14 周结果目录（陈建宇 · C1—C4 汇总）

本目录是第 14 周「自然语言转换为 SQL」中**陈建宇**负责部分的证据与汇总：C1 首轮 SQL 人工检查与测试库执行、C2 首轮问题类型归纳、C3 两轮对比统计、C4 报告/截图/归档。黎子木（模式、15 题、核对 SQL）与王鹏杰（提示模板、调用脚本、两轮生成）的产物保持原样，未改动。

## 一、文件清单

| 文件 | 内容 |
| --- | --- |
| `README.md` | 本文件：汇总、结论速览、复现说明、边界 |
| `阶段报告素材-第14周.md` | 可直接粘进阶段报告的文字素材（背景、方法、结果、结论、边界） |
| `execution-evidence.json` | **原始执行证据**：在一次性测试库上对 15 题的参考 SQL、两轮模型原文逐条执行的结果（列名、行、错误号/消息、只读静态检查、SQL 文件 sha256） |
| `boundary-results.json` | Q10、Q12 边界反例的独立复跑结果（只读 CTE，不改业务表） |
| `judgments.json` | 逐题逐轮人工判定：可执行、正确、问题类型（多标签）、主类型、文字说明、人工修改、两轮变化 |
| `statistics.json` | 由 judgments 汇总的统计：可执行/正确数、改进/退化/保持清单、各问题类型题号 |
| `build-database.json` | 测试库的建库记录：用第 12 周建库工具新建 `HeyTeaStoreDB_W2Test_41b915a8880a`，31 个 SQL 步骤的退出码均为 0，另有 1 项正式库状态比对通过 |

上级目录的 `evaluation.md`、`results.csv`、`screenshots/` 是本目录数据的呈现层：

```text
session4/week14/
├── evaluation.md            ← C1/C2/C3/C4 报告（逐题：问题、两轮 SQL、执行结果、判定、问题类型、人工修改、结论）
├── results.csv              ← 逐题结构化结果（15 行，UTF-8 BOM，可直接 Excel 打开）
├── screenshots/             ← 6 张代表截图（首轮错误、优化后正确、首轮对/二轮错、首轮错/二轮对）
├── 第14周结果/              ← 本目录（证据 JSON + 报告素材 + 复现说明）
├── tools/eval_rounds.py     ← 测试库执行工具（本次新增）
├── tools/build_report.py    ← judgments → results.csv / statistics.json（本次新增）
├── tools/build_evaluation_md.py ← 生成 evaluation.md（本次新增）
├── tools/make_screenshots.py ← 生成截图（本次新增）
└── 第三棒AI使用记录-week14.md ← 陈建宇本周 AI 使用记录（本次新增）
```

## 二、结论速览

| 指标 | 第一轮（prompt v1） | 第二轮（prompt v2） |
| --- | ---: | ---: |
| 收到非空原文 | 15/15 | 15/15 |
| 直接执行成功 | 11/15 | 11/15 |
| 业务正确 | **9/15** | **6/15** |
| 可执行但业务不符 | 2（Q08、Q09） | 5（Q03、Q07、Q09、Q10、Q12） |
| 改进（错→对） | — | 2：Q08、Q13 |
| 退化（对→错） | — | 5：Q03、Q04、Q06、Q07、Q10 |
| 保持正确 | — | 4：Q01、Q02、Q11、Q14 |
| 持续错误 | — | 4：Q05、Q09、Q12、Q15 |

- **可执行 ≠ 正确**：两轮都有能跑通但业务不符的题（首轮 2 题、二轮 5 题），只看执行率会高估模型。
- **退化多于改进**：第二版提示针对首轮的五类错误加规则，修好了 Q08、Q13（Q12 修好列名与连接但边界仍错），却让 5 道首轮正确的题出错；两轮同时改多条规则，**无法把退化归因到某一句提示**。
- **Q10、Q12 靠边界反例判错**：当前快照上第二轮与参考结果一致，但“仅取消单会员”与“恰在 09-22 00:00 到期的批次”两个反例会暴露语义/边界错误（`boundary-results.json`）。

## 三、复现步骤

### 复查已提交的证据

在仓库根目录打开 PowerShell。Python 3.10 及以上可重建统计和报告。数据库预检与复跑还需要 pyodbc 和 Microsoft ODBC Driver 18。以下命令使用本机项目虚拟环境，可将 `$py` 换成其他符合要求的解释器。

```powershell
$py = (Resolve-Path 'session 2/week7-9/.venv313/Scripts/python.exe').Path
& $py -X utf8 session4/week14/tools/check_evidence.py
& $py -X utf8 session4/week14/tools/test_eval_rounds.py
```

复查结束后，如需从第三棒的固定归档重建展示文件，可运行下列命令。它们会重新写入判定表、统计表、CSV、报告和截图。判定与分析对应本次归档，其他批次需另行核对。CSV 的 SQL 字段保留原始换行，使用 Excel 或 Python csv 模块读取。首轮 Q13 仍带代码围栏，以保留实际报错原因。

```powershell
& $py -X utf8 session4/week14/tools/build_report.py
& $py -X utf8 session4/week14/tools/build_evaluation_md.py
# 仅重建截图时需要 Pillow 和本机 Chrome 或 Edge
python -X utf8 session4/week14/tools/make_screenshots.py
```

截图脚本通过浏览器无头模式渲染本地 HTML，Pillow 负责裁边。若浏览器未安装在默认目录，请在脚本开头的 BROWSER 列表中填写实际路径。生成报告正文只需 Python 标准库。

### 在独立测试库复跑

沿用上面的 PowerShell 窗口，从仓库根目录运行。需要本机 SQL Server Express、sqlcmd 和创建临时库的权限。脚本预检会校对题目、参考语句、模式、配置、批次关联和原文摘要。若检测到写操作、多个顶层查询或不支持的格式，会在连接数据库前停止。此检查只支持本实验用到的查询子集，不能代替逐题审阅和测试库权限隔离。

```powershell
$pair = @('--round1','20261215T143507Z-e379e911','--round2','20261215T143859Z-752bd8c3')
$env:W12_KEEP_DB = '1'
$env:W12_SKIP_PYTEST = '1'
$env:W2_TEST_RESULT_LABEL = 'w14-' + [guid]::NewGuid().ToString('N')
$env:W2_TEST_SERVER = 'lpc:.\SQLEXPRESS'
& $py -X utf8 session3/week12/tools/verify_week12.py
if ($LASTEXITCODE) { throw '建库未完成，请检查建库日志' }
$info = Get-Content -Raw -Encoding utf8 "session3/week12/result/$env:W2_TEST_RESULT_LABEL/summary.json" | ConvertFrom-Json
$db = $info.database
if (!$info.database_retained -or $db -cnotmatch '^HeyTeaStoreDB_W2Test_[0-9a-f]{12}$') { throw '测试库名不符合要求' }
try {
    & $py -X utf8 session4/week14/tools/eval_rounds.py $db @pair
    if ($LASTEXITCODE) { throw '复跑失败' }
} finally {
    sqlcmd -S $env:W2_TEST_SERVER -E -C -b -Q "DROP DATABASE [$db]"
}
```

每轮仅有一个完整批次时可以省略编号。只想预检可加 `--check-only`，无需实际建库，可使用占位库名 `HeyTeaStoreDB_W2Test_000000000000`。复跑自动写入 `session4/week14/.local/reviews/<独立编号>/execution-evidence.json`，也可用 `--out` 指定一个不存在的文件。原始归档保持不变。对比新旧 JSON 的 questions 节点即可核对执行结果。原批次两轮各有 11 题可直接执行。

补充说明：

- 本次实际使用的测试库为 `HeyTeaStoreDB_W2Test_41b915a8880a`（已删除）；正式库 `HeyTeaStoreDB` 只做指纹比对，未执行任何生成 SQL。
- Q10、Q12 的边界反例脚本在 `第二棒复核/Q10-boundary.sql`、`Q12-boundary.sql`，只读 CTE、不改业务表；本次独立复跑的结果在 `boundary-results.json`。
- `eval_rounds.py` 会自动校验每题原文的 sha256 与 `summary.json` 一致，防止拿错版本；模型原文不做任何改写。

## 四、口径与边界

1. **测试库快照**：本次评测用的测试库由第 12 周建库工具新建，与正式库 2026-12-12 快照**不同**（正式库多了一笔已完成外卖订单 `20260927002`：外卖 10 单/615.00、芝士茶 20/535.00、孙七 6 单/440.00）；两轮 SQL 与参考 SQL 都在同一个测试库同一次执行，互相对比成立，不能用正式库的新值去判这次对错。
2. **模型**：`qwen2.5-3b-instruct-q4_k_m`（本机 llama.cpp，temperature 0、max_tokens 1536、两轮一致）；`actual_models` 两轮都是同一名称。结论只针对本模型、本提示、本测试库，不外推。
3. **不改他人产物**：`questions.json`、`expected_checks.*`、`schema_context.md`、`prompts/`、`output/`、`第二棒复核/`、`sql执行结果-20261212/` 均未修改；本次只新增陈建宇负责的 `evaluation.md`、`results.csv`、`screenshots/`、`第14周结果/`、本人 AI 记录和工具脚本。
4. **不代签**：分工验收清单里只勾本人已交付并可复现的项；周次总验收、三人交叉复核与提交由全组确认。
5. **未做的事**：没有让 AI 改模型输出再判对错；没有跳过边界反例；没有把“首轮 9/15、二轮 6/15”写成“提示 v2 全面变好”——报告如实说明退化多于改进，并给出原因分析。

## 五、第二棒交叉复核补记（2026-12-16）

基于第三棒提交 `b25ade9`，用独立测试库 `HeyTeaStoreDB_W2Test_b52fa43aa129` 重放 15 条参考 SQL 和两轮 30 条模型原文。新旧执行证据中全部 questions 节点一致，含结果集、错误号和语句摘要。复跑后已删除本次测试库。组员原始执行证据、判定、模型原文与截图保持不变。

- CSV 导出改为保留换行，消除 22 条以行注释开头的原文被压成单行的问题。30 个 SQL 单元格读回后均与原文件字节一致。
- 调用脚本 8 项测试、评估与归档 6 项测试通过。临时副本重建的报告、统计、判定表和 CSV 与修订版一致，六张截图均能生成，HTML 内容及图片尺寸与归档一致。
- 两轮分别正确 9 题和 6 题。此记录只覆盖第二棒对第三棒材料的技术复核，其他成员的确认由本人完成。
