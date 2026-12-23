# 第 12 周 AI使用记录（陈建宇）

> 范围：组员三（陈建宇）负责的「订单完成事务」与「整合、统一测试、文档」。
> 本文只记录本人本周的 AI 使用过程，不代填其他组员记录与签字。

## 2026-12-04 任务解读与口径冻结

**用户提示**：给出 `第12周任务分工.md`，说明「仍是这个项目，继续完成本周任务」。

**AI 输出摘要**：读取任务分工，确认本人负责任务 2（订单完成事务）与任务 4（整合与统一测试）。
核对既有实现后冻结三条口径：

① **完成时是否扣库存**：应用层下单时已按配方预扣并写「预扣」流水
（`app/services/order_service.py` 的 `_stock_plan` + `tx.log(..., '预扣', ...)`），
`advance_order` 完成时只改状态。因此 `sp_complete_order` 必须先查预扣流水：
有则只更新状态，无则补扣一次。

② **补扣的顺序**：`trg_inv_batch_consistency` 在 `inventory` 的 AFTER UPDATE 上强制
`quantity = Σ remaining_quantity`，所以必须「先批次、后库存」，且两者扣同一个数量；
批次只取 `status ∈ (在库, 已开封)`、`in_time ≤ now < expire_time`、余量 > 0 的行，
按 `expire_time` 先失效先出，与 week7-9 的 `_stock_plan` 同口径。

③ **错误号**：沿用任务书 §3.5 的 54001–54007，不新造号段。

**人工修改与确认**：无（用户未追加口径修改）。

**核对过的既有代码**：`03_create_order_tables.sql`、`05_create_inventory_tables.sql`、
`migration_week10.sql`（折扣字段与回填）、`week10/procedure.sql`（`sp_inventory_adjust`
的 `SAVE TRANSACTION` + `SESSION_CONTEXT` 写法）、`week11/trigger.sql`（审计来源与会话上下文）。

## 2026-12-04 实现：`sp_complete_order`

**用户提示**：（同上，未追加）

**AI 输出摘要**：新增 `order_transaction.sql`：

- `CREATE OR ALTER PROCEDURE dbo.sp_complete_order(@order_id, @operator_id, @simulate_failure)`；
- 锁订单（`UPDLOCK + HOLDLOCK`）→ 状态校验 → 明细/商品/数量 → 金额恒等式 → 预扣判定；
- 补扣路径：按配方聚合需求（`DECIMAL(18,4)` 中间量，`ROUND(...,2)` 落 2 位），
  逐原料按 `material_id` 升序加锁，用窗口函数做 FIFO 分摊（`SUM(...) OVER (ORDER BY expire_time, batch_id ROWS UNBOUNDED PRECEDING)`），
  批次 `remaining_quantity` 递减并在归零时置「已用完」，再写流水、再改库存；
- `@simulate_failure = 1` 的注入点放在扣减之后、状态更新之前；
- 嵌套调用用 `SAVE TRANSACTION`，不误提交外层事务；`SESSION_CONTEXT` 标记审计来源为 `sp_complete_order`；
- `GRANT EXECUTE ... TO role_app` 前判断角色是否存在。

**人工修改与确认**：无。

**设计取舍（答辩口径）**：补扣写 `预扣` 类型而非 `出库`，理由是保持「该订单是否已扣库存」的
判定自洽，且备注写明「完成订单时补扣」；若改用 `出库`，同一订单的「已预扣」判定会失真。

## 2026-12-04 测试：14 个用例与自证式回滚

**用户提示**：（同上）

**AI 输出摘要**：新增 `test_order_transaction.sql`：

- 夹具：补两条 2027 年到期的批次并同步抬库存（种子批次在 2026-09 全部过期，无法验证补扣路径）；
  造 9 张订单覆盖各拒绝场景，其中 2 张按应用口径预扣库存；
- 基线：把订单状态、库存、批次、流水与审计的水位拍进 `#base_*`，每条用例结束用
  `sp_w12_assert_baseline` 做双向 `EXCEPT` 对比；
- 正向用例**真提交**后断言，再 `sp_w12_restore_baseline` 复原，保证用例互不影响；
- 回滚证据不靠推测：用 `IDENT_CURRENT` 在回滚后仍前进这一特性，证明失败点确实落在
  「已写入流水/审计之后」，同时 `COUNT`、`MAX(id)` 回到基线，两条一起成立才算通过；
- 末尾反向清理夹具，脚本可在同一个库里重复执行。

**排障记录**：

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `INSERT 与 FK_order_item_product 冲突` | 把「指向不存在商品」的明细放进了正常多行插入 | 该行改到 `NOCHECK` 段单独插入 |
| `在此上下文中不允许使用子查询` | `PRINT` 里嵌了 `CAST((SELECT ...) AS ...)` | 先算到变量再 `PRINT` |
| `'(' 附近有语法错误`（B4–B11） | `EXEC ... @order_id = (SELECT ...)` 不允许子查询传参 | 改为 `DECLARE @oid INT = (SELECT ...)` |
| 清理夹具后触发 50001 | 回退库存写死 −300，预扣已消耗 60 | 改为按批次实际剩余量回退 |
| pytest 326 项在 setup 全错（`assert 20 == 19`） | 整链已装第 11 周触发器，pytest 期望值是 20 表/5 触发器 | 在 `verify_week12.py` 的 pytest 环境里显式设 `W11_VERIFY_WEEK11=1` |

## 2026-12-04 整合与整链验证

**用户提示**：（同上）

**AI 输出摘要**：

- `test_transactions.sql`（订单段已接、补货段留 `:r` 占位）、`test_week12.sql`（三段入口，
  递归与补货段以注释形式待并入）、`tools/verify_week12.py`（一次性测试库整链，队友文件
  「存在即安装」，缺失时记入 `summary.json.skipped` 而不是让整链失败）；
- 结果记录 `result/order_transaction/订单完成事务结果记录.md`、`README.md`、
  进度表更新。

**验证结果**：整链 26 步全部 exit 0；订单完成专项 14 用例通过；事务汇总入口与第 12 周统一入口通过；
第 11 周统一测试（审计/订单完成/窗口）通过；第 10 周统一 SQL 回归通过；
`pytest` **326 passed in 235.29s**；正式库 `HeyTeaStoreDB` 前后指纹一致（`unchanged = true`）。
`skipped` 5 项均为队友尚未提交的文件。

**边界**：只新增第 12 周本人的文件与本人的结果记录、README、AI 留痕；
未改第 10、11 周对象与他人脚本；未写正式库；签字页由各成员本人填写。

## 2026-12-04 收尾：队友交付并入后的二次整合

**用户提示**：（同上，未追加）

**AI 输出摘要**：远端 `main` 已含黎子木（`migration_week12.sql`、`recursive_query.sql`、
`test_recursive.sql`、`result/recursive/`）与王鹏杰（`migration_restock_week12.sql`、
`restock_transaction.sql`、`test_restock.sql`、`tools/verify_restock.py`、
`result/restock_transaction/`）的提交，原 `verify_week12.py` 与两个汇总入口均需按其真实文件名重接：

- `test_week12.sql`：`递归 → 订单 → 补货` 三段全部 `:r` 实接，去掉注释占位；
- `test_transactions.sql`：订单段 + 补货段（原引用 `test_restock_transaction.sql`，实际文件是 `test_restock.sql`）；
- `verify_week12.py`：安装顺序改为 `migration_week12`（含幂等）→ `recursive_query` →
  `order_transaction`（含幂等）→ `migration_restock_week12` → `restock_transaction`（含幂等），
  测试段改为 `test_recursive / test_order_transaction / test_restock`，再跑两个汇总入口与第 10、11 周回归；
- `README.md`：由「补货段入口」改写为全周整合入口，含安装顺序、复现命令、验证结果与边界。

**排障记录**：

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| pytest `test_keyword_filter` 失败：`assert '多肉葡萄' not in body` | 新增分类「多肉葡萄系列」出现在商品页分类下拉，原断言比对整页 HTML | 断言收窄为商品名链接 `>多肉葡萄</a>`，未改业务数据与过滤逻辑 |
| pytest 显示 `20 skipped` | `tests/test_week12_restock.py` 需 `W12_VERIFY_RESTOCK=1`，整链未传 | `verify_week12.py` 的 pytest 环境增加该变量 |
| `optional_sql('13_test_restock', ... 'test_restock_transaction.sql')` | 引用的是旧文件名 | 改为 `test_restock.sql`；补装 `migration_restock_week12.sql` |

**验证结果**：整链 34 步全部 exit 0，`skipped` 为空；三专项与两个汇总入口全部通过；
第 10、11 周回归通过；`pytest` **346 passed in 285.08s**（含补货段 20 项）；
正式库 19 表行数与校验和前后一致（`unchanged = true`，本机正式库为 v1.0 基线，仅比对不部署）；
随机测试库已删，无残留。以 `W2_TEST_RESULT_LABEL=final-rerun` 二次复跑结论相同
（34 步 exit 0、346 passed in 281.55s、正式库指纹与首次相同）。
证据：`result/final/`（含 `整合验证结果.md`）。

**人工修改与确认**：两处 pytest 相关改动经逐条核对后确认——断言只改比对范围，
`W12_VERIFY_RESTOCK` 仅影响是否执行补货专项，均未削弱任何业务校验。
