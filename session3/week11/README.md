# 第 11 周 · 触发器与窗口函数（陈建宇整合）

2026-12-07窗口复现补齐：`test_week11.sql → test_window.sql → window_query.sql`现在直接执行原交付查询，继承当前连接，并核验三个实际结果集。专项两次重放一致，排名11行、累计20行、移动平均20行，20张业务表不变、事务清零、随机库删除；第10—12周SQL回归通过。本轮未重跑应用全量。[验证摘要](result/window-replay-a0044654/summary.json) · [实际结果](result/window-replay-a0044654/actual-window-results.json)。从仓库根目录可运行 `session 2/week7-9/.venv313/Scripts/python.exe session3/week11/tools/verify_window_replay.py`，路径有空格时请用PowerShell的 `& '解释器路径' '脚本路径'` 写法。

> 依据：同目录 `第11周任务讲解.docx`、`第11周任务分工.md`
> 数据库：`HeyTeaStoreDB v1.0`（19 表 / 3 触发器 / 4 视图）+ 第 10 周对象
> 成员：黎子木（窗口查询）、王鹏杰（库存审计触发器）、陈建宇（订单完成触发器 + 整合）
> 整合日期：2026-11-25

## 一、本周交付物

| 文件 | 负责人 | 内容 |
| --- | --- | --- |
| `trigger.sql` | 王鹏杰 + 陈建宇 | 库存审计段（`inventory_audit` 表、`trg_inventory_audit`）+ 订单完成段（`trg_orders_complete_guard`），陈建宇合并 |
| `window_query.sql` | 黎子木 | 排名 / 累计 / 移动平均三类窗口查询 |
| `test_inventory_audit.sql` | 王鹏杰 | 库存审计专项（插入/修改/删除、多行、员工来源、回滚） |
| `test_order_complete.sql` | 陈建宇 | 订单完成专项（正向 5 项 + 拒绝 8 项） |
| `test_window.sql` | 黎子木 | 窗口函数专项（并列名次、累计末行、窗口不足 3 天等） |
| `test_week11.sql` | 陈建宇 | 统一入口：顺序执行上述三个专项 |
| `tools/verify_week11.py` | 陈建宇 | 一次性测试库整链验证 + 全量应用回归 |
| `result/window/` | 黎子木 | 窗口查询结果与业务解释 |
| `result/inventory-audit-*/` | 王鹏杰 | 库存审计专项与回归证据 |
| `result/order_complete/` | 陈建宇 | 订单完成专项证据与结果记录 |
| `result/final/` | 陈建宇 | 整合验证全链证据（安装日志、统一测试、回归、正式库指纹） |

装入 `trigger.sql` 后，库内共 **20 张用户表**（19 业务表 + `inventory_audit`）、**5 个启用触发器**：
`trg_inv_batch_consistency`、`trg_material_new_inventory`、`trg_restore_requires_hold`、
`trg_inventory_audit`、`trg_orders_complete_guard`。

## 二、订单完成触发器（`trg_orders_complete_guard`）

挂在 `dbo.orders` 的 `AFTER UPDATE`，**仅当 `UPDATE(status)` 时检查**，不误伤备注修改、取消及其他状态流转。
只在订单被置为「已完成」时执行下列检查；一次更新多张订单时，任意一张不满足即 `THROW`，整条语句回滚（触发器内不写 `ROLLBACK`）。
全部判断基于 `inserted` / `deleted` 集合，不使用单变量保存一行。

| 顺序 | 错误号 | 检查内容 |
| --- | --- | --- |
| 1 | 52001 | 旧/新状态同为「已完成」且本次更新了 status（重复完成） |
| 2 | 52002 | 订单无 `order_item` 明细 |
| 3 | 52003 | 明细引用的商品不存在，或数量 ≤ 0 |
| 4 | 52004 | `original_amount ≠ Σ(quantity × unit_price)`，或 `amount ≠ original_amount − discount_amount` |
| 5 | 52005 | 配方原料库存为负、批次剩余为负、或有批次记录的原料「库存 ≠ Σ 批次剩余」 |

口径说明：

- 金额沿用第 10 周定案：`unit_price` 为折前单价快照，`original_amount` 为折前合计，`amount` 为实收。
- 订单相关原料取「基础配方原料」与「该订单实际预扣流水涉及的原料」的并集，覆盖加料及下单后配方变更前已扣用的原料；不会检查其他订单独有的原料。
- 库存一致性口径与 `trg_inv_batch_consistency` 相同：只核对「有批次记录（`material_batch` 中存在该原料行）」的原料；无批次记录的原料不参与 Σ 校验，避免误伤正常下单。此处「启用批次」即第 6 周 `migration.sql` 的「存在批次」口径。
- 库存/批次为负在常规写入时已被 CHECK 约束拦截，触发器内保留该判断作为第二道防线。
- 触发器以调用者身份执行；`role_app` 已具备 `orders / order_item / product / recipe / inventory / material_batch` 的 SELECT 权限，受限身份完成订单不受影响。

**范围与边界（答辩需说明）**：

- 本触发器只覆盖 `UPDATE`。直接 `INSERT` 一条 `status='已完成'` 的订单不经过检查——任务书要求是「订单状态改为已完成时」检查，正常下单先落「排队中」，生产数据由应用流程保证。
- 状态迁移的合法性（如「排队中」直接跳「已完成」、「已取消」改「已完成」）由应用层 `advance_order` 控制；数据库触发器只校验完成条件，不越权规定迁移路径。
- 「已完成」订单改为其他状态（如改回「已取消」）不触发本触发器校验，同样属应用层职责。

## 三、安装顺序（一次性测试库，正式库不受影响）

```text
session 1/sql: 09_full_setup.sql → constraint.sql → role.sql → view.sql
session 2/week6/migration.sql
session 2/week7-9/sql: customization_names.sql → customization_materials.sql
                       → crystal_boba.sql → role_app.sql
session3/week10: migration_week10.sql → function.sql → procedure.sql
session3/week11: trigger.sql（审计段 + 订单完成段，可重复执行）
```

`trigger.sql` 使用 `CREATE OR ALTER`，审计段设置触发器顺序（一致性检查 First、审计 Last），订单完成段装在 `orders` 上，不与其他触发器冲突。

## 四、复现命令

从仓库根目录运行（本机 SQL Server Express 使用共享内存协议 `lpc:.\\SQLEXPRESS`；按实际实例替换 `W2_TEST_SERVER`）：

```powershell
$env:W2_TEST_SERVER='.\SQLEXPRESS'
& 'session 2/week7-9/.venv313/Scripts/python.exe' 'session3/week11/tools/verify_week11.py'
```

链路（全部在随机一次性测试库 `HeyTeaStoreDB_W2Test_*` 中执行，结束自动删除，正式库只做前后指纹比对）：

```text
00-11 第 10 周验证链 → 11_week11_triggers（全量 trigger.sql）
→ 11_week11_triggers_idempotent（重复安装验证幂等）
→ 11_test_order_complete → 12_test_week11（统一入口：审计 + 订单完成 + 窗口）
→ 13_test_week10（第 10 周统一 SQL 回归）→ pytest（全量应用回归）
→ 99_cleanup + formal-database-check.json
```

单独跑 SQL 专项（在已安装对象的一次性测试库中）：

```powershell
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d <一次性测试库> -i 'session3/week11/test_week11.sql'
```

> 工作目录必须是 `session3/week11`，因为 `test_week11.sql` 用 `:r` 按相对路径加载三个专项文件。
> sqlcmd 默认 `QUOTED_IDENTIFIER OFF`，`orders` 有筛选唯一索引；脚本内已显式 `SET QUOTED_IDENTIFIER ON`。

## 五、整合期修订（陈建宇）

1. `test_window.sql`：移除硬编码 `USE HeyTeaStoreDB`（在一次性测试库中会跳回正式库），改为「正式库或 `HeyTeaStoreDB_W2Test_*`」上下文守卫；SSMS / `sqlcmd -d` 用法不变。
2. `session3/week10/tools/verify_week10.py`：新增 `W11_VERIFY_WEEK11=1` 分支，`sql()` 支持 `cwd`（`:r` 相对路径解析），默认（第 10 周）行为完全不变；`W11_VERIFY_INVENTORY_AUDIT=1` 旧分支保留。
3. `session 2/week7-9/tests/conftest.py`：结构快照检查支持第 11 周整合状态（20 表 / 5 触发器 + 订单完成触发器就位断言）；未设置 `W11_VERIFY_WEEK11` 时行为不变，不改动任何测试逻辑。
4. `trigger.sql` 订单完成段与王鹏杰审计段同文件分段提交，未覆盖其原有对象与触发器顺序设置。

## 六、结果记录约定

每次测试记录：输入、预期、实际、错误号、是否部分写入。
订单完成专项矩阵见 `result/order_complete/订单完成结果记录.md`；
统一测试输出见 `result/final/12_test_week11.txt`；
应用回归明细见 `result/final/pytest.txt` 与 `pytest.xml`；
测试库汇总见 `result/final/summary.json`。

签字页见 `第11周任务分工.md` 第九节，由各成员本人填写。

## 七、王鹏杰交叉复核补充

合入后的复核补充覆盖两处边界：完成校验纳入订单预扣流水中的加料原料；原库存审计入口与整合入口均按合并后的 20 表、5 触发器核对，并检查两个新增触发器均存在。

订单专项现为 **15 个用例**（原 13 个加 A6、B9）：新增「仅加料原料批次一致且零库存仍可完成」与「仅加料原料库存/批次不一致按 52005 拒绝」两项。组员 `result/final/`、`final-rerun/` 保留原验证版本；本次复核、修复与验证另见[订单完成与整合复核记录](订单完成与整合复核记录-王鹏杰.md)。


## 八、正式库安装记录

2026-11-30 已在正式库 `HeyTeaStoreDB` 安装 `trigger.sql`：

- 20 张用户表（19 业务表 + `inventory_audit`）
- 5 个启用触发器
- 安装前备份、安装日志、对象核对与审计回滚测试见
  `result/install-formal/`

正式库安装后可直接用于演示；测试库全量证据仍以 `result/final/`、
`result/final-rerun/` 为准。
