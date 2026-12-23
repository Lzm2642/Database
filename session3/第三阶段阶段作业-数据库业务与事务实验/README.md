# 第三阶段阶段作业：数据库业务与事务实验（v2.0）

> 覆盖周次：第 10—13 周  
> 内容来源：`session3/week10`、`week11`、`week12`、`week13`  
> 数据库：`HeyTeaStoreDB` + 第 10—13 周对象  
> 第 13 周并发/主验收：两次 `361 passed`；交易状态补充后最新应用回归：`369 passed`

## 当前完成度

| 周次 | 状态 |
| --- | --- |
| 第 10 周 | 已完成（对象、正式库安装、截图与结果收口） |
| 第 11 周 | 已完成（触发器、窗口、正式库安装、326 项回归） |
| 第 12 周 | 已完成（递归、订单、补货、361 项回归；库存扣减口径已收口） |
| 第 13 周 | 技术实验完成；两次 361 项并发验收通过；陈建宇任务 5、6 已由王鹏杰交叉复核；待黎子木复核王鹏杰隔离任务 3、4，成员签字 |

> 本交付目录已按当前 `session3/week10`—`week13` 重新汇总；第 13 周未完成的行政收尾不影响已归档的技术证据。

## 一、交付物与周次对应

| 交付物 | 第 10 周 | 第 11 周 | 第 12 周 | 第 13 周 |
| --- | --- | --- | --- | --- |
| `01-代码目录` | 存储过程、函数 | 触发器、窗口查询 | 递归查询、订单/补货事务 | 锁等待、隔离级别、死锁、抢库存脚本 |
| `02-结果目录` | 销售/折扣/库存对象结果 | 审计、订单完成、窗口结果 | 递归、订单/补货事务、整链结果 | 并发实验与最终验收结果 |
| `03-阶段报告` | Word 阶段报告 | Word 阶段报告 | Word 阶段报告 | 含截图 Word 阶段报告 |
| `04-ai_log` | 周记录 | 周记录 | 周记录 | 周记录（每周一个文件，已汇总三人内容） |
| `05-过程记录与分工` | 统一分工记录（第 10—13 周） | 同左 | 同左 | 同左 |

## 二、目录结构

```text
第三阶段阶段作业-数据库业务与事务实验/
├── README.md
├── 00-任务书/                 # 第 10—13 周任务讲解
├── 01-代码目录/
│   ├── 01-week10-存储过程与函数/
│   ├── 02-week11-触发器与窗口/
│   ├── 03-week12-递归与事务/
│   ├── 04-week13-并发控制/
│   ├── 05-测试脚本/
│   └── 06-验证工具/
├── 02-结果目录/
│   ├── week10/
│   ├── week11/
│   ├── week12/
│   └── week13/
├── 03-阶段报告/
│   └── 阶段报告-v2.0.docx
├── 04-ai_log/
└── 05-过程记录与分工/
```

## 三、数据库对象与职责

所有过程使用 `CREATE OR ALTER`，可重复安装；正式库对象由第 10、11 周脚本安装，第 12 周分类迁移已应用到正式库，订单/补货事务对象未覆盖正式库。

| 周次 | 对象 | 类型 | 职责与关键输入/输出 |
| --- | --- | --- | --- |
| 10 | `sp_sales_statistics` | 存储过程 | 按开始/结束日期返回汇总行和商品明细；无效日期抛 51001；无销售返回 0/空。 |
| 10 | `fn_sales_summary` | 内联表值函数 | 按日期返回商品销售数量、金额和订单数；无销售返回 0 行。 |
| 10 | `sp_discount_quote`、`fn_discount_rate`、`fn_discount_amount` | 过程/函数 | 按会员等级和原价计算折扣率、优惠金额、实收金额；非法输入由过程报错。 |
| 10 | `sp_inventory_adjust` | 存储过程 | 在事务中调整指定原料库存，校验原料、数量、原因和员工，维护批次一致性并写流水。 |
| 10 | `fn_replenishment_qty`、`sp_replenishment_quote` | 函数/过程 | 按目标库存计算补货缺口，包装单笔补货报价；达标返回 0。 |
| 11 | `trg_inventory_audit`、`inventory_audit` | 触发器/表 | 记录库存变更前后数量、差额、员工、来源和时间；支持单行/多行，随事务回滚。 |
| 11 | `trg_orders_complete_guard` | 触发器 | 完成订单的最后防线：检查状态、明细、商品/数量、金额和库存/批次；一次修改多单时整批失败。 |
| 11 | `trg_inv_batch_consistency` | 触发器 | 启用批次的原料必须满足账面库存 = 批次剩余合计；无批次原料按账面管理。 |
| 11 | `window_query.sql` | 查询脚本 | 商品销售排名、按订单日累计销售额/销量、最近 3 个订单日移动平均；只读，不建对象。 |
| 12 | `sp_category_descendants` | 存储过程 | 从指定分类递归返回编号、父级、名称、层级和完整路径；根/中间/叶子/不存在编号均可用。 |
| 12 | `sp_complete_order` | 存储过程 | 订单完成事务：锁定订单，校验岗位、状态、明细和金额；有预扣则核验完整性，无预扣则按配方补扣；成功更新完成状态，失败回滚。 |
| 12 | `sp_receive_batch` | 存储过程 | 共用批次入库核心：校验原料、数量、有效期、批次和操作者，写批次、库存、流水和审计。 |
| 12 | `sp_restock_receive` | 存储过程 | 补货单入库事务：锁定已审核单据，调用入库核心，写补货记录并关联批次，最后标记已入库；重复入库拒绝。 |
| 13 | `00_reset_week13_test.sql`、`prepare_*_week13.sql` | 测试准备脚本 | 只在随机测试副本中建立并发实验基线、业务订单或死锁演示行，不修改正式库。 |
| 13 | `exp_*_A.sql`、`exp_*_B.sql` | 双会话脚本 | 演示写等待、隔离级别、死锁/改进和抢库存；必须由两个会话按步骤交错执行。 |

## 四、结果与关键验收

| 周次 | 结果 |
| --- | --- |
| 第 10 周 | 销售统计 37 单 / 83 杯 / 2432.00；库存、折扣、函数测试通过；正式库安装验证。 |
| 第 11 周 | 库存审计、订单完成、三类窗口查询通过；两次 326 项回归。 |
| 第 12 周 | 递归、订单完成、补货入库通过；346/361 项应用回归。 |
| 第 13 周 | 写等待、隔离级别、死锁与改进、抢库存通过；两次 **361 passed**；交易状态补充后最新 **369 passed**。 |

关键结论：

- 库存扣减时点：保留当前“下单预扣 + 完成核验”作为本次交付口径；与教师原文“完成时扣减/下单即完成”的差异已如实登记；
- 死锁：捕获 1205、`XACT_STATE()=-1`；按 `material_id` 升序改进后，本例反向循环消失，普通等待仍存在；
- 抢库存：两会话各买 6，只有一单成功，失败单保持排队中；
- 正式库指纹未变，并发实验使用一次性测试库。

## 五、脚本执行顺序

### 5.1 正式库/基础数据库安装顺序

```text
v1.0（session 1/sql 四件）
→ 第 6 周 migration.sql
→ 第 7—9 周 customization_names / customization_materials / crystal_boba / role_app
→ 第 10 周 migration_week10.sql → function.sql → procedure.sql
→ 第 11 周 trigger.sql；window_query.sql 只读验证
→ 第 12 周 migration_week12.sql → recursive_query.sql
          → order_transaction.sql
          → migration_restock_week12.sql → restock_transaction.sql
```

硬性前置：`migration_week12.sql` 必须在 `recursive_query.sql` 前；`migration_restock_week12.sql` 必须在 `restock_transaction.sql` 前；第 10 周迁移必须先于函数/过程。

### 5.2 一键复现

```powershell
$env:W2_TEST_SERVER='.\SQLEXPRESS'
& 'session 2/week7-9/.venv313/Scripts/python.exe' 'session3/week12/tools/verify_week12.py'
& 'session 2/week7-9/.venv313/Scripts/python.exe' 'session3/week13/tools/verify_week13.py'
```

`verify_week12.py` 自动建随机库、安装第 10—12 周对象、跑 SQL 专项和应用回归；`verify_week13.py` 再覆盖并发实验、隔离专项和全量回归。正式库只做前后指纹比对。

## 六、测试数据准备方法

1. **正式库 `HeyTeaStoreDB`**：使用前阶段冻结数据；第 10/11 周对象已安装，第 12 周已执行分类迁移。不得在正式库运行 `00_reset_week13*.sql`、`prepare_*_week13.sql` 或并发 A/B 脚本。
2. **随机一次性库**：直接运行 `verify_week12.py`、`verify_week13.py`，工具自动创建 `HeyTeaStoreDB_W2Test_<随机值>` 并安装全部对象。
3. **手工保留测试库**：
   - Week12：设置 `W12_KEEP_DB=1`、可选 `W12_SKIP_PYTEST=1`，运行 `verify_week12.py`，按输出 `[keep] database ...` 连接。
   - Week13：设置 `W13_PREPARE_ONLY=1`、`W13_KEEP_DB=1`，运行 `verify_week13.py`，按输出 `[manual] database ...` 连接。
4. **Week10/11 数据**：销售测试使用 2026-09-01 至 2026-09-30，基线为 37 单 / 83 杯 / 2432.00；窗口查询使用同一批订单日；无需额外造数。
5. **Week12 数据**：`test_recursive.sql` 依赖 10 个分类、11 个商品；`test_order_transaction.sql` 自建有效批次和订单夹具；`test_restock.sql` 自建 `W12R-M1` 原料、补货单和失败注入数据，执行完清理。
6. **Week13 数据**：
   - `00_reset_week13_test.sql`：原料 P(2)=10、Q(3)=8，清理上一轮实验数据；
   - `prepare_business_week13.sql`：建立 `W13-P6`、`W13-P2` 演示商品和 `W13-BIZ-A/B`、`W13-WAIT` 订单；
   - `prepare_deadlock_week13.sql`：建立无批次演示行 P(90)=10、Q(89)=8；
   - `isolation_reset.sql`：隔离专项专用 P/Q 批次与补货单，不能和固定演示库混用。

所有重置/准备脚本都带 `DB_NAME() LIKE 'HeyTeaStoreDB_W2Test_%'` 守卫；守卫不通过就停止。

## 七、两个业务事务的完整流程

### 7.1 订单完成事务 `sp_complete_order`

输入：`@order_id`、`@operator_id`、可选 `@simulate_failure`。

流程：

1. 检查操作者是否为正常店长/店员，锁定订单行。
2. 检查订单状态必须是 `排队中` 或 `制作中`；已完成、已取消、不存在分别拒绝。
3. 检查订单明细、商品/数量、`original_amount` 与明细合计、`amount` 与优惠关系。
4. 有预扣流水：核验预扣清单完整性、配方/明细对应和库存一致性；只更新订单状态与完成时间，不重复扣减。
5. 无预扣流水：按当前可追踪配方形成需求，按 `material_id` 升序锁定批次和库存，检查后扣减并写出库流水。
6. 有外层事务时使用保存点，不擅自提交调用方事务；失败按事务状态回滚。
7. 成功判据：订单已完成、库存/批次/流水匹配、无部分写入；失败常见错误为 54001—54007。

### 7.2 补货入库事务 `sp_restock_receive`

输入：`@request_id`、`@quantity`、`@operator_id`、`@batch_no`、`@expire_time`、可选失败注入。

流程：

1. 检查操作者和补货单，锁定单据；状态必须为 `已通过`。
2. 核对补货单原料、核准数量和本次入库数量；重复入库拒绝 54006。
3. 调用 `sp_receive_batch`：校验原料、数量、有效期和批次号，建立批次，增加库存，写出库流水和审计。
4. 写 `restock_record` 并关联 `batch_id`。
5. 将补货单标记为 `已入库`，记录 `received_time`。
6. 任一步失败整体回滚；`@simulate_failure=1` 在部分写入后注入 54007，验证批次、库存、流水、补货记录、单据、审计等表恢复。

## 八、双会话并发实验操作步骤

### 8.1 通用准备

1. 用 `W13_PREPARE_ONLY=1`、`W13_KEEP_DB=1` 创建随机测试库。
2. SSMS 开 A、B、监控三个窗口，连接同一测试库；A/B 各执行 `SELECT @@SPID`，确认不同。
3. 每轮开始：A/B 各执行 `isolation_cleanup.sql`；初始化窗口执行 `cleanup_week13_test.sql`、`00_reset_week13_test.sql`，再按场景执行 `prepare_business_week13.sql` 或 `prepare_deadlock_week13.sql`。
4. A 文件有 A1/A2/A3 多个块，**每次只选中一段执行**，不能整份 F5；每轮结束清理事务。

### 8.2 写等待、隔离、死锁与抢库存

| 场景 | 脚本与交错顺序 | 观察点与预期 |
| --- | --- | --- |
| 真实写等待 | `exp_lock_wait_biz_A.sql` A1 → `exp_lock_wait_biz_B.sql` B1 → A2 提交 | B 被 A 阻塞，监控见 `blocking_session_id`、`LCK_M_X`；提交后 P=13。 |
| 真实写等待回滚 | 重新 reset/prepare → A1 → B1 → A3 回滚 | 不执行 A2；回滚后 P=15。 |
| 脏读 / RU | `isolation_reset.sql` → `exp_dirty_A.sql` A1 → `exp_dirty_B.sql` B1 → A2 回滚 → B2 | B1 读 15；回滚后 B2 读 10。 |
| READ COMMITTED | reset → A1 → B3 | RCSI 关闭时 B3 等待，A2 回滚后读 10。 |
| RC + `READCOMMITTEDLOCK` | reset → A1 → B4 | B4 显式等待，A2 回滚后读 10。 |
| RC 不可重复读 | `exp_repeatable_A.sql` A1 首读 10 → `exp_repeatable_B.sql` B1 提交 → A2 二读 | A2 读 15，证明同一 RC 事务内两次读不同。 |
| REPEATABLE READ | reset → `exp_repeatable_A.sql` A3 首读 10 → `exp_repeatable_B.sql` B2 等待 → A4 二读 10 并提交 → B2 | A3/A4 均 10；B2 放行后最终 15。 |
| 死锁反例 | reset/prepare_deadlock → `exp_deadlock_A.sql` A1 → `exp_deadlock_B.sql` B1 → A2 → B2 | 一方收到 1205，`XACT_STATE()=-1`，按牺牲方记录终值。 |
| 死锁改进 | reset/prepare_deadlock → `exp_deadlock_fixed_A.sql` A1 → fixed B1 等待 → fixed A2 → fixed B2 | 无 1205，普通等待；最终 P(90)=14、Q(89)=5。 |
| 抢库存 10/6/4 | reset/prepare_business → `exp_stock_race_biz_A.sql` A1 → `exp_stock_race_biz_B.sql` B 等待 → A2 提交 | A 成功、B 返回 54004 并保持排队；最终 P(2)=4。 |

### 8.3 监控查询

```sql
SELECT session_id, blocking_session_id, wait_type, wait_time, wait_resource
FROM sys.dm_exec_requests
WHERE session_id IN (<A的SPID>, <B的SPID>);

SELECT request_session_id, resource_type, request_mode, request_status, resource_description
FROM sys.dm_tran_locks
WHERE resource_database_id = DB_ID()
  AND request_session_id IN (<A的SPID>, <B的SPID>);
```

实验结束后 A/B 各执行 `isolation_cleanup.sql`，确认 `@@TRANCOUNT=0` 和隔离级别恢复为 RC；确认随机库名后删除测试库。

## 九、材料入口

- 阶段报告 Word：`03-阶段报告/阶段报告-v2.0.docx`（含附录 14 张运行截图）
- 代码：`01-代码目录/`
- 结果：`02-结果目录/`
- AI 记录：`04-ai_log/`
- 分工与复核：`05-过程记录与分工/第三阶段分工记录.md`

> 并发/主验收以第 13 周 `result/final/`、`final-rerun/` 的 361 项为准，交易状态补充后最新应用回归见 `week12/result/trade-state-20261207/` 的 369 项。
