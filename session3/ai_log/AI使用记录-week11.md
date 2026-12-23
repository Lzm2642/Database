# 第 11 周 AI使用记录（陈建宇）

> 范围：组员三（陈建宇）负责的「订单完成规则触发器」与「整合与最终验证」。
> 本文只记录本人本周的 AI 使用过程，不代填其他组员记录与签字。

## 2026-11-25 任务解读与分工核对

**用户提示**：给出小组 GitHub 仓库，说明现在进行第 11 周任务，要求「按照任务分工完成我的部分，注意一定要仔细检查不要出差错」。

**AI 输出摘要**：克隆仓库，读取 `session3/week11/第11周任务分工.md`、`第11周任务讲解.docx`、既有 `trigger.sql`、`库存审计说明与交接.md`、`window_query.sql`、`test_inventory_audit.sql`、第 10 周对象与建表脚本，确认本人为组员三陈建宇，负责：
① `trg_orders_complete_guard`（6 类拒绝条件、错误号 52001–52005、多行整批失败）；
② 整合与最终验证（合并 `trigger.sql`、统一入口 `test_week11.sql`、回归、结果记录与 README）。
其余窗口查询（黎子木）与库存审计触发器（王鹏杰）已完成，不重复实现、不覆盖其代码。

**人工修改与确认**：无（用户未追加修改意见）。

**验证方式与结果**：读取 `03_create_order_tables.sql`、`05_create_inventory_tables.sql`、`01_create_base_tables.sql`、`migration_week10.sql` 核对字段口径；读取 `app/services/order_service.py`、`tests/test_order_production.py`、`role_app.sql` 排查触发器与既有应用流程、受限身份权限的兼容性。确认：
- `original_amount = Σ(quantity × unit_price)`、`amount = original_amount − discount_amount`（第 10 周口径）；
- 库存与批次一致性只核对启用批次的原料（与 `trg_inv_batch_consistency` 一致）；
- `role_app` 具备触发器所需全部 SELECT 权限；
- 应用 `advance_order` 的「已完成」重复调用在 SQL 前短路，不会误触发 52001。

## 2026-11-25 实现、测试环境与整链验证

**用户提示**：继续完成未完成的任务（后台链路失败后）。

**AI 输出摘要**：
- 在 `trigger.sql` 追加订单完成段：`CREATE OR ALTER TRIGGER`，`AFTER UPDATE` + `IF UPDATE(status)`，按 52001→52005 顺序用 `inserted`/`deleted` 集合检查，`THROW` 拒绝，不在触发器内 `ROLLBACK`。
- 新增 `test_order_complete.sql`：正向 5 用例（单行完成、多行完成、备注修改、非完成状态流转、无明细订单改状态）+ 拒绝 8 用例（重复完成、无明细、商品不存在、数量为 0、原价不一致、实收不一致、库存批次不一致、多行一张非法整批拒绝），每个用例记录预期错误号与是否部分写入，全部数据回滚。
- 新增 `test_week11.sql` 统一入口与 `tools/verify_week11.py` 整链验证；扩展 `verify_week10.py` 的 `W11_VERIFY_WEEK11` 分支与 `sql(cwd=...)`；修订 `test_window.sql` 的 `USE HeyTeaStoreDB` 跳库问题；同步 `conftest.py` 结构快照检查（20 表 / 5 触发器）。
- 新增 `result/order_complete/`、`result/final/` 结果记录、`README.md`、本 AI 使用记录、进度表更新。

**排障记录（真实失败与修复）**：
1. `verify_week11.py` 中 `here.parents[2]` 指向仓库根而非 `session3`，`FileNotFoundError` → 改为 `here.parents[1]`。
2. sqlcmd 默认 `QUOTED_IDENTIFIER OFF`，`orders` 有筛选唯一索引，`INSERT/UPDATE` 报 1934 → 在 `test_order_complete.sql` 与 `test_week11.sql` 显式 `SET QUOTED_IDENTIFIER ON`。
3. `conftest.py` 硬编码「启用触发器 = 3 + 审计」，整合后为 5 个，326 项 pytest 在 setup 全部失败 → 新增 `W11_VERIFY_WEEK11` 分支期望值，旧行为保持不变。
4. 本机 SQL Server Express 命名管道因非提升令牌被拒（`[5]`），TCP 未启用 → 用共享内存 `lpc:.\SQLEXPRESS` 连接，正式库指纹前后比对不变。
5. 自查发现 `test_order_complete.sql` 结果行 `COUNT_BIG(*)` 无 `FROM` 恒为 1，已改为子查询；触发器初稿用 `ISNULL(...,'?')` 会让消息恒非空，已改为聚合子查询返回 NULL 的写法。

**验证方式与结果**：一次性测试库整链（v1.0 → 第 10 周对象 → `trigger.sql` 重复安装 → 订单完成专项 → 统一入口三专项 → 第 10 周统一 SQL 回归 → pytest 全量应用回归 → 删除测试库）。
实测：`summary.json` 22 个步骤全部 exit 0、`formal_database_modified=false`；`pytest.txt` 为 **326 passed in 234.05s**（0 失败 / 0 错误 / 0 跳过）；`12_test_week11.txt` 输出审计专项、订单完成专项、窗口专项与统一入口全部通过；正式库 `HeyTeaStoreDB` 前后指纹一致（unchanged=true）。证据见 `result/final/`。

为排除偶然性，随后在全新随机一次性库上**完整复跑一次**（`result/final-rerun/`）：22 步同样 exit 0、`pytest` **326 passed in 259.49s**、正式库指纹与首次逐字段一致、测试库无残留；`11_week11_triggers`、`11_test_order_complete`、`13_test_week10` 三份输出去时间戳后逐字节一致。复核过程中另修正两处表述：README 与结果记录中的「启用批次」统一为「有批次记录（`material_batch` 存在该原料行）」，并补充触发器范围边界（只覆盖 `UPDATE(status)` 置为「已完成」，不负责直接 `INSERT` 与状态迁移合法性）。

**边界**：只改本人负责的文件与整合必需的共享脚手架（`verify_week10.py` 新增分支、`conftest.py` 新增分支、`test_window.sql` 上下文守卫），未覆盖其他组员的业务实现；未修改正式库；签字页由各成员本人填写。
