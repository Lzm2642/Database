# 第 12 周：递归查询与两个业务事务（整合交付入口）

2026-12-07补充：页面已区分“下单交易完成”和“实际制作完成”，允许交易已完成但尚未制作的订单按原规则撤销、恢复库存；沿用原取消权限及前方超过三杯的门槛。撤销是新的补偿事务，不是回滚已经提交的原交易。详见[交易与制作状态说明](../week13/交易完成与制作进度及撤销说明.md)。此轮没有更改原下单扣库时点，教师要求仍须独立确认。

本周三块交付：分类层级递归查询（黎子木）、订单完成事务（陈建宇）、补货入库事务（王鹏杰）。陈建宇负责三段整合、统一测试与整链验证。依据为本目录 `第十二周任务讲解.docx` 与 `第12周任务分工.md`。

2026-12-05 最新整体复核见[整体验收复核](整体验收复核-20261205.md)。组内收口决定：**保留“下单预扣 + 完成核验”**，作为本次课程交付口径；已通过技术回归，但该口径与教师原文“扣减并入完成事务/下单即完成”存在差异，报告中如实说明，不宣称严格等价。整周报告素材见[阶段报告素材](阶段报告素材-第12周整体.md)。

组内讨论与决定：[库存扣减时点与任务要求对齐说明](库存扣减时点与任务要求对齐说明.md)，包含实际流程、调整影响和最终决定。本次保留现有扣减时点。

## 一、本周实现了什么

| 编号 | 内容 | 主责 | 核心对象 |
| --- | --- | --- | --- |
| 1 | 分类层级与递归查询 | 黎子木 | `category.parent_id`、`dbo.sp_category_descendants` |
| 2 | 订单完成事务 | 陈建宇 | `dbo.sp_complete_order` |
| 3 | 补货入库事务 | 王鹏杰 | `dbo.sp_restock_receive`、`dbo.sp_receive_batch` |
| 4 | 整合、统一测试、文档 | 陈建宇 | `test_week12.sql`、`tools/verify_week12.py` |

1. **递归查询**：`category` 增加 `parent_id` 自引用外码和“不能以自己为父级”检查；样例树 10 个分类（5 根 + 5 子），含 `1 → 6 → 7` 与 `2 → 8 → 9` 两条分支。递归 CTE 输出编号、父级、名称、层级、路径，根/中间/叶子/不存在编号四组调用均有断言。
2. **订单完成事务**：锁订单行 → 校验店长/店员岗位、状态、明细及金额 → 核验预扣清单完整性 → 已完整预扣则只更新状态，无预扣的可核验历史单按配方/明文杯型补扣 → 更新完成时间和状态。任一步失败回滚，网页完成入口已接入此过程。
3. **补货入库事务**：按核准数量整单入库，同一事务内写批次、加库存、写入库流水、写补货记录、把单据改为 `已入库` 并记录时间；重复调用同一单据拒绝，不重复加库存。原网页“新批次入库”改为调用 `sp_receive_batch`，与补货流程共用同一套批次/库存/流水写入逻辑。

## 二、文件怎么用

2026-12-05 交叉复核修正：网页“制作完成”现调用 `sp_complete_order`，岗位限正常店长/店员；应用订单按原耗料清单校验后沿用预扣，残缺记录拒绝；无预扣商品必须有配方。历史明文大杯按 1.3 倍补扣，缺少可靠清单的结构化定制单拒绝自动补扣。原 A2 已同步更正大杯耗料预期。修正过程与最新证据见[订单事务复核记录](订单事务复核记录-王鹏杰.md)，原 `final/`、`final-rerun/` 为修正前的组员验证历史。

**分类与递归（黎子木）**

- `migration_week12.sql`：加 `parent_id`、`FK_category_parent`、`CK_category_parent_not_self`，补样例层级；幂等。
- `recursive_query.sql`：`sp_category_descendants(@root_id)` 与四组演示调用。
- `test_recursive.sql`：结构、样例数量（10 分类 / 11 商品）与递归结果断言，只读。
- [result/recursive/](result/recursive/)：迁移日志与三份查询结果。

**订单完成（陈建宇）**

- `order_transaction.sql`：`sp_complete_order(@order_id, @operator_id, @simulate_failure)`；嵌套调用用保存点，不提交外层事务；审计来源标记 `sp_complete_order`。
- `test_order_transaction.sql`：14 个用例（正向 3 + 拒绝 11），含重复完成、无明细、商品/数量非法、金额不一致、库存不足、预扣不重复扣、历史单补扣一次、中途注入失败回滚。
- [result/order_transaction/订单完成事务结果记录.md](result/order_transaction/订单完成事务结果记录.md)：用例矩阵与回滚证据。

**补货入库（王鹏杰）**

- `migration_restock_week12.sql`：补货表加 `received_time`、`restock_record.batch_id`，状态约束扩到 `已入库`。
- `restock_transaction.sql`：`sp_restock_receive` 为补货单入口；`sp_receive_batch` 为共用批次写入过程。
- `test_restock.sql`：正常提交、重复拒绝、中途失败后七表恢复、审计联动、会话上下文恢复。
- [补货事务说明与交接.md](补货事务说明与交接.md)、[阶段报告素材-补货事务.md](阶段报告素材-补货事务.md)、[result/restock_transaction/补货事务验证记录.md](result/restock_transaction/补货事务验证记录.md)。

**整合（陈建宇）**

- `test_transactions.sql`：两个事务的汇总入口（订单段 + 补货段）。
- `test_week12.sql`：全周统一入口，按 `递归 → 订单 → 补货` 顺序 `:r` 串联。
- `tools/verify_week12.py`：一次性库整链验证（建库 → v1.0 → 第 10 周 → 第 11 周 → 第 12 周三段对象 → SQL 专项 → pytest → 回归 → 删库 → 正式库指纹比对）。
- `tools/verify_restock.py`：王鹏杰补货段独立入口，保留用于单独复现。
- [result/final/](result/final/)：整链 `summary.json`、各步输出、pytest 日志与正式库前后指纹；`整合验证结果.md` 为结论记录。
- [result/final-rerun/](result/final-rerun/)：同日二次独立复跑的同类输出，用于比对可重复性。

## 三、安装顺序

```text
v1.0（session 1/sql 四件）
→ 第 6 周 migration.sql
→ 第 7–9 周 customization_names / customization_materials / crystal_boba / role_app
→ 第 10 周 migration_week10.sql → function.sql → procedure.sql
→ 第 11 周 trigger.sql
→ 第 12 周 migration_week12.sql → recursive_query.sql
→ order_transaction.sql
→ migration_restock_week12.sql → restock_transaction.sql
```

顺序有两处硬约束：

- `migration_week12.sql` 必须在 `recursive_query.sql` 与 `test_recursive.sql` 之前（`parent_id` 与约束）；
- `migration_restock_week12.sql` 必须在 `restock_transaction.sql` 之前（新列与 `已入库` 约束）；两者不能互相替代，分类迁移与补货迁移各管各的表。

对象全部 `CREATE OR ALTER`；`migration_week12.sql`、`order_transaction.sql`、`restock_transaction.sql` 在整链中均装两遍，验证重复安装不报错。

## 四、复现

整链（推荐，一次跑完三段 + 回归）：

```powershell
$env:W2_TEST_SERVER='.\SQLEXPRESS'
& 'session 2/week7-9/.venv313/Scripts/python.exe' 'session3/week12/tools/verify_week12.py'
```

脚本要求三段交付文件齐备，缺失立即失败；自动建随机库并在结束时删除。`W12_KEEP_DB=1`、`W12_SKIP_PYTEST=1` 仅用于排查，分别保留测试库或跳过应用回归；这两种模式不会标记完整验收通过。最终应检查 `full_validation_passed=true`、`skipped=[]`。`W2_TEST_RESULT_LABEL=<name>` 可换输出目录。

只跑 SQL 专项（对象已装好的一次性库，工作目录必须是 `session3/week12`）：

```powershell
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d <一次性测试库名> -i test_week12.sql
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d <一次性测试库名> -i test_transactions.sql
```

单独跑某一段：`test_recursive.sql` / `test_order_transaction.sql` / `test_restock.sql`，三者各自带一次性库守卫，可独立执行。

单独验证补货及完成入口的应用测试（仍由工具准备一次性库）：

```powershell
$env:W2_TEST_SERVER='.\SQLEXPRESS'
& 'session 2/week7-9/.venv313/Scripts/python.exe' 'session3/week12/tools/verify_restock.py' tests/test_week12_restock.py tests/test_week12_order_completion.py
```

## 五、验证结果

2026-12-05 修复后独立复验：整周 SQL、第 10/11 周回归及 **361 项应用测试全部通过（358.10 秒）**。新增 15 项订单边界测试，结果在 `result/wang-order-fix-final/`；测试库清理成功，本机该实例没有正式库。下方 12-04 数字保留为修复前的组员历史记录。

2026-12-04 整链一次通过（`W2_TEST_SERVER=lpc:.\SQLEXPRESS`）：

| 项目 | 结果 |
| --- | --- |
| 整链步骤 | 34 步全部 `exit_code = 0`（对象安装 23 步 + SQL 专项 5 步 + 回归 2 步 + pytest + 删库 + 指纹比对） |
| 跳过的步骤 | `skipped = []`（三段文件齐备） |
| SQL 专项 | `test_recursive`、`test_order_transaction`、`test_restock`、`test_transactions`、`test_week12` 全部通过 |
| 应用回归 | **346 passed**（285.08s），含补货段 20 项 |
| 第 10/11 周回归 | `16_test_week11`、`17_test_week10` 均通过 |
| 正式库 | `formal_database_modified = false`，`unchanged = true`（本机正式库 19 张表逐表行数与校验和一致） |
| 测试库 | 随机库 `HeyTeaStoreDB_W2Test_27f3554dec9c` 已删除，实例无 `HeyTeaStoreDB_W2Test_%` 残留 |

二次独立复跑（`W2_TEST_RESULT_LABEL=final-rerun`）结果一致：34 步 exit 0、`skipped = []`、**346 passed in 281.55s**、正式库指纹与首次相同；除 `CHECKSUM_AGG` 值与耗时外，`test_order_transaction`、`test_recursive`、第 10/11 周回归输出逐行一致，补货段七表行数前后均为 2/2、47/47、13/13、6/6、10/10。

判读要点：

- `steps`：每一步 `exit_code` 应为 0；
- `skipped`：应为空数组（三段文件齐备后没有跳过项）；
- `formal_database_modified`：应为 `false`，同名文件 `formal-database-check.json` 中 `unchanged` 为 `true`。

## 六、当前边界

**口径收口决定**：教师原文要求把下单扣减并入订单完成事务或明确“下单即完成”，组内分工采用“下单预扣、完成核验”。本次决定保留后者；它已通过技术回归，但与教师原文不是同一时点，报告中如实登记，不把两者写成等价。见[整体验收复核](整体验收复核-20261205.md)。

- 订单完成事务只处理 `排队中`/`制作中` → `已完成`；直接插入已完成订单、状态迁移合法性仍属应用层，第 11 周触发器继续作为最后防线。
- 已有预扣流水须先验证完整性；应用签名清单保留实际下单耗料，后续修改配方不会导致再次扣料。无预扣的历史订单按基础配方及明文杯型补扣一次；无法确定耗料的定制订单拒绝并要求核查。
- 补货不支持部分到货或临时改量；历史有入库记录但状态仍为 `已通过` 的单据拒绝再次入库。
- 补货段独立入口只启用 `W12_VERIFY_RESTOCK=1` 时的 20 项专项；其余应用回归在整链中一并跑。
- 分类样例数据中的“多肉葡萄系列”会出现在商品页分类下拉里，`tests/test_product.py::test_keyword_filter` 因此改为只比对商品名链接，避免把分类名误判为商品命中。
- 本周验证不部署正式库，正式库只做前后指纹比对；签字由各成员本人填写。
