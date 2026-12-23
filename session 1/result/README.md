# result/ · 证据清单与截图归档说明

> 课程要求：结果目录需归档「成功建库、正常用例、非法数据、越权访问和关键查询结果」截图；
> 截图需能对应到脚本或测试步骤。
>
> **说明**：截图必须在 SSMS 中人工截取（AI 只能跑 `sqlcmd` 验证，代跑不了界面截图）。
> 本清单给出每张截图的操作步骤、对应脚本与预期结果，按清单截完放入对应子目录即可。
>
> **2026-10-05 精简**：原清单按五个脚本逐节列了 **30 张**，实拍后精简为 **9 张** ——
> 课程硬要求是上面那**五类**、不是张数；这 9 张做到五类全覆盖，且关键报错（约束名 / 错误号 229）
> 都有原图。原 30 张的分节明细见本文件的 git 历史（`af76064` 及更早）。
>
> **2026-10-05 补 1 张**：课程原文还点了「**不同角色之间权限结果**截图」这一条，
> 原 9 张里只有总判定与单条越权、没有角色之间的横向对照，故补第 10 张
> （`role/03_三角色权限对照.png`）。现在共 **10 张**。

## 目录与命名

```text
result/
├─ build/         建库与装载证据
├─ crud/          CRUD 执行前后对照
├─ query_view/    关键查询与视图结果
├─ constraint/    合法数据成功 / 非法数据失败
└─ role/          角色权限正常 / 越权失败
```

命名建议：`<序号>_<内容>_<预期>.png`，例如 `constraint/02_外卖缺平台_被CK拒绝.png`。

**通用准备**：SSMS 连接本机实例（服务器名 `.`，Windows 身份验证）→ 打开对应 `.sql` →
按顺序执行 → 把 **「结果」和「消息」两个标签**一起截图（约束名、错误号只出现在「消息」里）。

> **截图前先关掉 SSMS 的「错误列表」面板**（面板右上角 ×）。那是 IntelliSense 静态检查，
> 常因缓存过期误报「对象名 `sys.tables` 无效」之类；混进图里容易被误判成执行失败。
> 判断执行成败看状态栏「查询已成功执行」和「消息」标签，不看「错误列表」。

---

## 截图清单（10 张）

| # | 存为 | 对应脚本 | 操作 | 预期 |
| --- | --- | --- | --- | --- |
| 1 | `build/01_建库成功_17张表.png` | `09_full_setup.sql` | 先删库（`sql/drop_database.sql`），整个跑 `09`；再执行 `SELECT name FROM sys.tables WHERE is_ms_shipped=0 ORDER BY name;` | **17 行**，字母序 `category` … `spec` |
| 2 | `build/02_数据齐全性.png` | `08_verify_queries.sql` | 执行第 1 节 | **17 行**，行数全对：订单 42 / 明细 71 / 流水 46 / 批次 12 / 损耗 8 / 申请 8 / 记录 5 … |
| 3 | `crud/01_CRUD前后对照.png` | `07_crud.sql` | 执行任一段（商品 / 订单 / 库存），把执行**前**的计数与执行**后**的计数截在同一张里 | 如库存段 18 → 19 → 18；孤儿明细 0 |
| 4 | `constraint/01_总判定31.png` | `constraint.sql` | 执行到结尾 | 用例总数 **31 / 符合预期 31 / 不符合预期 0** |
| 5 | `constraint/02_非法插入被拒_约束名.png` | 手工片段（见下） | 见「第 5 张片段」 | 错误 **547**，约束 `CK_orders_source_platform` |
| 6 | `role/01_总判定16.png` | `role.sql` | 执行到结尾 | 用例总数 **16 / 符合预期 16 / 不符合预期 0** |
| 7 | `role/02_越权被拒_229.png` | 手工片段（见下） | 见「第 7 张片段」 | 错误 **229**，`product` 的 UPDATE 权限被拒 |
| 8 | `query_view/01_商品销量排行.png` | `query.sql` | 执行第 2.1 节 | **11 行**，芝芝绿妍 **14 杯 372.00** 居首；下架的 P011 仍在列 |
| 9 | `query_view/02_视图结果.png` | `view.sql` | 执行脚本，看内置验证查询 | `v_product_sales` 11 行；`v_inventory_status` 首行芝士奶盖粉预警；`v_member_consumption` 10 行 |
| 10 | `role/03_三角色权限对照.png` | 手工片段（见下） | 见「第 10 张片段」 | 每个角色 **15 / 19 / 38** 条授权；17 张表逐表列出三个角色各自被授的权限 |

### 第 5 张片段 · 跨字段 CHECK：外卖订单必须带平台

```sql
USE HeyTeaStoreDB;
BEGIN TRAN;
INSERT INTO dbo.orders (order_no, source, amount)
VALUES ('TESTSHOT', N'外卖', 20.00);   -- 外卖却没有 platform / platform_order_no
ROLLBACK;                               -- 无论成败都回滚，样例数据不留痕迹
```

预期「消息」：`INSERT 语句与 CHECK 约束"CK_orders_source_platform"冲突…`

> 在 SSMS 里 `QUOTED_IDENTIFIER` 默认 ON，直接跑即可；
> 若改用 `sqlcmd` 跑，需先 `SET QUOTED_IDENTIFIER ON;`，否则会先撞错误 1934（筛选唯一索引要求）。

### 第 7 张片段 · 店员改商品价格（应属店长）

```sql
USE HeyTeaStoreDB;
EXECUTE AS USER = N'u_test_clerk';
UPDATE dbo.product SET price = 0.01 WHERE product_id = 1;
REVERT;
```

预期「消息」：`拒绝了对对象 'product' (数据库 'HeyTeaStoreDB'，架构 'dbo')的 UPDATE 权限。`（错误 229）

> **顺序**：这张要在跑完 `role.sql`（第 6 张）**之后**再拍 ——
> `EXECUTE AS` 里的 `u_test_clerk` 是 `role.sql` 建的（脚本结束后测试用户保留）。
> 该语句会被拒绝，不会改动任何数据。

### 第 10 张片段 · 三个角色「各自能做什么」横向对照

课程原文要的是「**不同角色之间权限结果**」。这张把 17 张业务表逐表列出三个角色各自被授的权限，
一眼能看出最小权限边界（只读 `SELECT` 的行、只有店长 `DELETE` 的行、库管员碰不到订单的行）。

```sql
USE HeyTeaStoreDB;

-- ① 三个角色的授权条数（应与 38 / 15 / 19 = 72 一致）
SELECT r.name AS 角色, COUNT(*) AS 授权条数
FROM sys.database_permissions p
JOIN sys.database_principals r ON r.principal_id = p.grantee_principal_id
WHERE r.name IN (N'role_store_manager', N'role_clerk', N'role_stockkeeper')
GROUP BY r.name
ORDER BY 授权条数 DESC;

-- ② 逐表对照：每个角色在这张表上被授了什么
SELECT o.name AS 对象,
  ISNULL((SELECT STRING_AGG(p.permission_name, ',') WITHIN GROUP (ORDER BY p.permission_name)
          FROM sys.database_permissions p
          WHERE p.grantee_principal_id = USER_ID(N'role_store_manager')
            AND p.major_id = o.object_id), N'—') AS 店长,
  ISNULL((SELECT STRING_AGG(p.permission_name, ',') WITHIN GROUP (ORDER BY p.permission_name)
          FROM sys.database_permissions p
          WHERE p.grantee_principal_id = USER_ID(N'role_clerk')
            AND p.major_id = o.object_id), N'—') AS 店员,
  ISNULL((SELECT STRING_AGG(p.permission_name, ',') WITHIN GROUP (ORDER BY p.permission_name)
          FROM sys.database_permissions p
          WHERE p.grantee_principal_id = USER_ID(N'role_stockkeeper')
            AND p.major_id = o.object_id), N'—') AS 库管员
FROM sys.objects o
WHERE o.type = 'U' AND o.is_ms_shipped = 0
ORDER BY o.name;
```

预期「结果」是两格：授权条数 **3 行**（38 / 15 / 19），逐表对照 **17 行**。对照表里几处能说明设计意图：

| 对象 | 店长 | 店员 | 库管员 | 说明 |
| --- | --- | --- | --- | --- |
| `product` | DELETE,INSERT,SELECT,UPDATE | SELECT | — | 改价/上下架是店长的活（越权用例 9、10） |
| `inventory` | SELECT | SELECT | INSERT,SELECT,UPDATE | 店员不能碰库存（规则 10 / 越权用例 11） |
| `orders` | SELECT | INSERT,SELECT,UPDATE | — | 店员改订单状态可以，删订单不行（越权用例 13） |
| `restock_request` | SELECT,**UPDATE** | — | INSERT,SELECT | 只有店长能**审核**补货申请（规则 8 / 越权用例 12） |
| `employee` | INSERT,SELECT,UPDATE | — | SELECT | 人事是店长的活（越权用例 15） |

> 这张不改任何数据，纯 `SELECT`，什么时候跑都行；跑完直接截「结果」标签。

---

> 截图对应关系：每张图的结果行 / 报错应能与 `sql/07_crud.sql`、
> `sql/query.sql`、`view.sql`、`constraint.sql`、`role.sql` 中的用例编号对上；
> 报错截图务必把**约束名 / 错误号**一起截进去。
> 完整执行步骤与逐条核对见 `week1-4 内容/week4/` 下的三份验证记录
> （`约束验证结果.md`、`查询与视图验证结果.md`、`角色权限验证结果.md`）
> 与两份复核结论（`查询与视图复核结论.md`、`角色权限复核结论.md`）。
