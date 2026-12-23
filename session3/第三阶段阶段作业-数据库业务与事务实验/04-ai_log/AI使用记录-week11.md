# 第 11 周 AI 使用记录（黎子木、王鹏杰、陈建宇）

## 黎子木

**用户需求**：完成排名、累计值、移动平均三类窗口查询，并保存结果和业务解释。

**AI 辅助**：
- 读取第 11 周任务分工，确定窗口函数口径和输出列。
- 生成 `window_query.sql`、`test_window.sql`：
  - 排名：`RANK` / `DENSE_RANK` / `ROW_NUMBER`；
  - 累计：按订单日期 `ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW`；
  - 移动平均：最近 3 个有销售订单日 `ROWS BETWEEN 2 PRECEDING AND CURRENT ROW`。
- 实际执行并核对：11 个商品排名、20 个订单日累计、累计销售额 2432.00 / 83 杯；测试输出“窗口函数测试通过”。
- 整理 `result/window/` 和任务分工进度。

**人工确认**：黎子木执行查询、检查结果并提交窗口查询材料。

## 王鹏杰

**负责内容**：库存审计触发器、库存审计表和多行/回滚验证。

**AI 辅助/实现记录**：
- 设计 `inventory_audit` 表与 `trg_inventory_audit`，覆盖 INSERT/UPDATE/DELETE 和 inserted/deleted 多行。
- 记录前后数量、差额、变更类型、时间、员工和来源；设置审计触发器顺序为库存一致性检查之后。
- 处理 `SESSION_CONTEXT` 员工来源、回滚不留独立日志、重复安装等边界。

**验证**：库存审计专项通过，后续由陈建宇整合复核；第 11 周未单独保留王鹏杰原始 AI 对话，以上由脚本和交接记录汇总。

## 陈建宇

**负责内容**：订单完成规则触发器、整合与最终验证。

**AI 使用过程（原始记录摘要）**：
- 用户要求按第 11 周分工完成本人部分，AI 读取分工、任务书、既有 `trigger.sql`、库存审计说明、窗口脚本和第 10 周对象。
- 追加 `trg_orders_complete_guard`：`AFTER UPDATE` + `IF UPDATE(status)`，按 52001—52005 检查重复完成、无明细、商品/数量、金额、库存/批次；使用集合判断，多行整批失败。
- 新增 `test_order_complete.sql`（正向 5 + 拒绝 8）、`test_week11.sql`、`tools/verify_week11.py`，修复 QUOTED_IDENTIFIER、verify 路径、conftest 快照等问题。
- 整链 22 步 exit 0，`pytest` 326 passed；二次复跑 326 passed；正式库指纹不变。

**人工确认**：陈建宇确认触发器规则、测试结果和整合入口；原始记录保留在本周原始 AI 日志中。

## 本周结论

- 窗口查询、库存审计触发器、订单完成触发器和整合均完成；
- 两次 326 项回归通过，正式库指纹不变。## 真实对话摘录（黎子木端）

> **用户**：完成 week11 黎子木任务。
>
> **AI**：读取第 11 周分工，按“排名、累计值、移动平均”生成 `window_query.sql` 和 `test_window.sql`；实际执行得到 11 个商品、20 个订单日、累计 2432.00 / 83 杯，测试输出“窗口函数测试通过”。

> **用户**：检查 week11 整体完成度，并给出 week12 任务分工，依旧三人。
>
> **AI**：核对窗口、库存审计、订单完成触发器和 326 项回归，确认三块技术内容已具备；同时生成第 12 周三人分工文档，列出递归、订单事务、补货事务和整合。

> **用户**：帮我完成 week11 未完成的部分。
>
> **AI**：检查正式库仍只有旧 3 个触发器，先备份 `HeyTeaStoreDB`，再执行 `trigger.sql`；安装后正式库为 20 张用户表、5 个启用触发器，并完成对象、权限和审计回滚验证。

> **用户**：安装触发器，具体是在哪里做了什么？
>
> **AI**：说明是在 `.\SQLEXPRESS` 的 `HeyTeaStoreDB` 中创建 `inventory_audit`、`trg_inventory_audit`、`trg_orders_complete_guard`，设置触发器顺序和 `role_app` 权限，并用事务回滚测试验证“事务内 1 行、回滚后 0 行”。

> **用户**：那我需要在 SSMS 中做什么？
>
> **AI**：给出连接、刷新对象资源管理器、查询 20 表/5 触发器、检查 `role_app` 权限、执行事务回滚测试和截图留证的步骤。

> **用户**：把这些截图插入 week11 result 目录。
>
> **AI**：把 4 张 SSMS 验证截图放入 `result/`，新增 `SSMS截图说明.md`，并关联到正式库安装记录。

> **用户**：为什么现在 pull 不了？
>
> **AI**：检查后确认不是网络问题，而是本地未提交的 `session 2` 报告成果和未跟踪的 week12 文件会被远端提交覆盖；给出备份、stash、pull、对比的步骤。## 补充：本周详细执行记录

> 来源说明：`week11/` 目录内没有单独的 AI 日志文件；可提取的原始 AI 记录主要是 `session3/ai_log/AI使用记录-week11.md`（陈建宇），其余从任务分工、脚本、结果和交接记录汇总。

### 黎子木：三类窗口查询

- 排名：`RANK` / `DENSE_RANK` / `ROW_NUMBER`；P004 金额第一 390.00，P001/P005 并列 372.00，`RANK` 并列第 2。
- 累计：20 个有销售订单日，最后累计销售额 2432.00、销量 83；按 `order_date` 升序，`UNBOUNDED PRECEDING → CURRENT ROW`。
- 移动平均：最近 3 个有销售订单日，`2 PRECEDING → CURRENT ROW`；窗口不足 3 天按实际天数。
- 验证：11 个商品、排名并列、累计末行、空数据、单日 242.00 均通过。
- 排错：`test_window.sql` 不能写死 `USE HeyTeaStoreDB`，否则在一次性测试库会跳回正式库；改为上下文守卫。

### 王鹏杰：库存审计触发器

- 新建 `inventory_audit`：记录前后数量、差额、类型、时间、员工、来源。
- `trg_inventory_audit`：挂在 `inventory`，`AFTER INSERT/UPDATE/DELETE`，`inserted`/`deleted` 全外连接，支持多行。
- 触发器顺序：一致性触发器 First，审计触发器 Last；`role_app` 只读审计表。
- 验证：单行/多行插入、增加、减少、删除、员工上下文、回滚无残留；审计专项通过。
- 排错：真实原料挂批次后，反向死锁实验受批次一致性触发器影响；后续第 13 周改用无批次演示行。

### 陈建宇：订单完成触发器与整合

- `trg_orders_complete_guard`：`AFTER UPDATE`，仅 `UPDATE(status)` 时检查；52001 重复完成、52002 无明细、52003 商品/数量、52004 金额、52005 库存/批次。
- 测试：正向 5 + 拒绝 8，共 13 用例；多行更新整批失败，不在触发器内 `ROLLBACK`。
- 整链：22 步 exit 0，`pytest` 326 passed；二次复跑 326 passed；正式库 20 表 / 5 触发器，指纹不变。
- 排错：`verify_week11.py` 路径层级、sqlcmd `QUOTED_IDENTIFIER`、`conftest.py` 5 触发器快照、命名管道不可用时改用 `lpc:.\SQLEXPRESS`。
