/* ============================================================
   第 7–9 周 · 应用与顾客数据库角色脚本 role_app.sql
   ------------------------------------------------------------
   负责人 ：组员三（第 3 棒 · 权限/异常/日志 + 集成与交付）
   数据库 ：HeyTeaStoreDB（v1.0，19 表 / 3 触发器 / 4 视图）
   执行顺序：09_full_setup.sql → constraint.sql → role.sql → view.sql
             → week6/migration.sql → customization_materials.sql
             → 【role_app.sql】
   前置条件：库已迁移到 v1.0；加料原料档案已补齐。
   执行身份：需要 dbo / sysadmin —— 创建角色、用户与 GRANT 都要求权限。
   ------------------------------------------------------------
   【任务书对应】ch8 应用开发：
     · 「关键数据库操作还应使用受限数据库账户，确保界面权限和
        后端、数据库权限保持一致。」
   ------------------------------------------------------------
   【与第四周 role.sql 的关系】
     role.sql 建的是门店员工三角色（role_clerk / role_store_manager /
     role_stockkeeper）；本脚本补两个**应用运行角色**：
       role_customer  顾客：只读商品域（商品/分类/规格/选项/配方/规格价）
       role_app       应用运行身份：完成 Web 应用所需的最小 DML
     应用账号与员工/顾客记录绑定在应用层（app/accounts.py），
     数据库侧不新增任何表，保持 v1.0 的 19 表口径。
   ------------------------------------------------------------
   【权限矩阵（最小权限设计）】
     角色            商品域        订单域            库存域          其他
     role_customer   SELECT       —                 —               —
     role_app        SELECT/      SELECT/INSERT/    SELECT/         SELECT 会员/员工/
                     INSERT/UPDATE
                                 UPDATE（禁 DELETE） UPDATE          原料/流水
   ------------------------------------------------------------
   【报错口径】权限不足报 229（对象权限被拒绝）或 262（无 CREATE TABLE
     权限），与约束冲突（547/2627）、触发器（50001/50003）区分开；
     截图时把错误号一起截。
   ============================================================ */

SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

/* 本脚本不写 USE，由 sqlcmd -d <库名> 指定目标库，避免误作用于主库。 */

/* ============================================================
   第 1 节  创建 2 个应用角色 + 按最小权限授予权限（幂等）
   ============================================================ */
IF DATABASE_PRINCIPAL_ID(N'role_app') IS NULL
    CREATE ROLE role_app;
IF DATABASE_PRINCIPAL_ID(N'role_customer') IS NULL
    CREATE ROLE role_customer;
GO

/* --- role_customer：只读商品域 --- */
GRANT SELECT ON dbo.product           TO role_customer;
GRANT SELECT ON dbo.category          TO role_customer;
GRANT SELECT ON dbo.[option]          TO role_customer;
GRANT SELECT ON dbo.spec              TO role_customer;
GRANT SELECT ON dbo.product_spec_price TO role_customer;
GRANT SELECT ON dbo.recipe            TO role_customer;
GO

/* --- role_app：应用登录最小 DML（无 DDL、无 DELETE 历史订单） --- */
/* 只读域：商品/规格/选项/配方/会员/员工/原料/库存/批次/订单/明细/流水 */
GRANT SELECT ON dbo.product           TO role_app;
GRANT SELECT ON dbo.category          TO role_app;
GRANT SELECT ON dbo.[option]          TO role_app;
GRANT SELECT ON dbo.spec              TO role_app;
GRANT SELECT ON dbo.product_spec_price TO role_app;
GRANT SELECT ON dbo.recipe            TO role_app;
GRANT SELECT ON dbo.member            TO role_app;
GRANT SELECT ON dbo.employee          TO role_app;
GRANT SELECT ON dbo.material          TO role_app;
GRANT SELECT ON dbo.inventory         TO role_app;
GRANT SELECT ON dbo.material_batch    TO role_app;
GRANT SELECT ON dbo.orders            TO role_app;
GRANT SELECT ON dbo.order_item        TO role_app;
GRANT SELECT ON dbo.inventory_log     TO role_app;

/* 店长商品维护也必须在受限身份下运行，权限不扩大到整个schema。 */
GRANT INSERT, UPDATE ON dbo.product   TO role_app;
/* 店长配方维护：仅限recipe表，不授予订单或其他对象的删除权限。 */
GRANT INSERT, UPDATE, DELETE ON dbo.recipe TO role_app;

/* 写域：下单（头/明细/流水）、取消与备注（头/明细）、库存与批次调整 */
GRANT INSERT ON dbo.orders            TO role_app;
GRANT INSERT ON dbo.order_item        TO role_app;
GRANT INSERT ON dbo.inventory_log     TO role_app;
GRANT INSERT ON dbo.material_batch    TO role_app;
GRANT UPDATE ON dbo.orders            TO role_app;
GRANT UPDATE ON dbo.order_item        TO role_app;
GRANT UPDATE ON dbo.inventory         TO role_app;
GRANT UPDATE ON dbo.material_batch    TO role_app;

/* 口径明确化：应用一律不物理删除订单与明细（取消=状态改「已取消」） */
DENY DELETE ON dbo.orders             TO role_app;
DENY DELETE ON dbo.order_item         TO role_app;
DENY UPDATE ON dbo.employee           TO role_app;
DENY CREATE TABLE TO role_app;
GO

/* ============================================================
   第 2 节  无登录名测试用户（幂等；可 EXECUTE AS 复现权限）
   ------------------------------------------------------------
   本机为 Windows 集成认证时，应用以当前 Windows 身份建立连接，
   app/db.py 随即 EXECUTE AS USER='app_user' WITH NO REVERT；
   所有业务 SQL 都在受限身份下执行。禁用连接池，关闭即销毁会话；
   身份切换失败时关闭连接，不回退为管理员执行。
   若演示机启用混合认证，可用下方注释里的 CREATE LOGIN 建立
   SQL 登录并把登录映射为用户，再执行 ALTER ROLE 加入角色。
   ============================================================ */
IF USER_ID(N'app_user') IS NULL
    CREATE USER app_user WITHOUT LOGIN;
IF USER_ID(N'customer_user') IS NULL
    CREATE USER customer_user WITHOUT LOGIN;
GO

ALTER ROLE role_app      ADD MEMBER app_user;
ALTER ROLE role_customer ADD MEMBER customer_user;
GO

/*
-- 部署用（可选，第 3 棒可砍项）：启用混合认证后创建 SQL 登录。
-- 演示口令仅用于课程演示，正式环境必须替换。
CREATE LOGIN app_login WITH PASSWORD = N'App@Demo123', CHECK_POLICY = OFF;
CREATE USER  app_dbuser FOR LOGIN app_login;
ALTER ROLE role_app ADD MEMBER app_dbuser;
GO
*/

/* ============================================================
   第 3 节  权限用例（每个用例独立事务，逐例回滚）
   ------------------------------------------------------------
   设计说明：
   · 权限不足的 DDL（262 CREATE TABLE 拒绝）会把当前事务置为
     不可提交状态（XACT_STATE=-1）；此时 REVERT 与写临时表都会
     报 3930，还会把 EXECUTE AS 身份泄漏到后续用例。因此每个
     用例单独 BEGIN TRAN，出错即回滚，用例之间互不影响。
   · 结果用表变量 @R：不写事务日志，既不受 ROLLBACK 影响，
     也不受不可提交事务影响（与 regression.sql 同款做法）。
   · CATCH 内先记结果、再 ROLLBACK、最后 REVERT：先回滚消除
     不可提交状态，REVERT 才能成功，身份不会泄漏到收尾自检。
   每条输出：用例 | 主体 | 操作 | 预期 | 实际 | 判定
   最后输出汇总行；与 role.sql、regression.sql 输出风格一致。
   ============================================================ */
DECLARE @R TABLE (用例 NVARCHAR(10), 主体 NVARCHAR(20), 操作 NVARCHAR(40),
                 预期 NVARCHAR(40), 实际 NVARCHAR(40), 判定 NVARCHAR(4));
DECLARE @case NVARCHAR(10);
DECLARE @body NVARCHAR(20);
DECLARE @op   NVARCHAR(40);
DECLARE @want NVARCHAR(40);
DECLARE @n INT;

/* 01 顾客读商品 —— 允许 */
SET @case=N'01'; SET @body=N'customer_user'; SET @op=N'SELECT product'; SET @want=N'成功';
BEGIN TRAN;
BEGIN TRY
    EXECUTE AS USER = N'customer_user';
    SET @n = (SELECT COUNT(*) FROM dbo.product);
    REVERT;
    INSERT INTO @R VALUES (@case,@body,@op,@want,N'成功',N'符合');
    ROLLBACK;
END TRY
BEGIN CATCH
    INSERT INTO @R VALUES (@case,@body,@op,@want,CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
    ROLLBACK;
    IF CURRENT_USER = N'customer_user' REVERT;
END CATCH

/* 02 顾客读订单 —— 拒绝（229） */
SET @case=N'02'; SET @body=N'customer_user'; SET @op=N'SELECT orders'; SET @want=N'229 拒绝';
BEGIN TRAN;
BEGIN TRY
    EXECUTE AS USER = N'customer_user';
    SET @n = (SELECT COUNT(*) FROM dbo.orders);
    REVERT;
    INSERT INTO @R VALUES (@case,@body,@op,@want,N'意外成功',N'不符合');
    ROLLBACK;
END TRY
BEGIN CATCH
    INSERT INTO @R VALUES (@case,@body,@op,@want,CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER()=229 THEN N'符合' ELSE N'不符合' END);
    ROLLBACK;
    IF CURRENT_USER = N'customer_user' REVERT;
END CATCH

/* 03 顾客写商品 —— 拒绝（229） */
SET @case=N'03'; SET @body=N'customer_user'; SET @op=N'INSERT product'; SET @want=N'229 拒绝';
BEGIN TRAN;
BEGIN TRY
    EXECUTE AS USER = N'customer_user';
    INSERT INTO dbo.product(product_code,product_name,category_id,price,status)
    VALUES (N'W2R-禁止',N'越权商品',1,1,N'在售');
    REVERT;
    INSERT INTO @R VALUES (@case,@body,@op,@want,N'意外成功',N'不符合');
    ROLLBACK;
END TRY
BEGIN CATCH
    INSERT INTO @R VALUES (@case,@body,@op,@want,CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER()=229 THEN N'符合' ELSE N'不符合' END);
    ROLLBACK;
    IF CURRENT_USER = N'customer_user' REVERT;
END CATCH

/* 04 应用读商品 —— 允许 */
SET @case=N'04'; SET @body=N'app_user'; SET @op=N'SELECT product'; SET @want=N'成功';
BEGIN TRAN;
BEGIN TRY
    EXECUTE AS USER = N'app_user';
    SET @n = (SELECT COUNT(*) FROM dbo.product);
    REVERT;
    INSERT INTO @R VALUES (@case,@body,@op,@want,N'成功',N'符合');
    ROLLBACK;
END TRY
BEGIN CATCH
    INSERT INTO @R VALUES (@case,@body,@op,@want,CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
    ROLLBACK;
    IF CURRENT_USER = N'app_user' REVERT;
END CATCH

/* 05 应用下单（订单头）—— 允许（本例事务回滚，不留数据） */
SET @case=N'05'; SET @body=N'app_user'; SET @op=N'INSERT orders'; SET @want=N'成功';
BEGIN TRAN;
BEGIN TRY
    EXECUTE AS USER = N'app_user';
    INSERT INTO dbo.orders(order_no,pickup_no,source)
    VALUES (N'W2R-ROLEAPP',N'R9-001',N'到店');
    REVERT;
    INSERT INTO @R VALUES (@case,@body,@op,@want,N'成功',N'符合');
    ROLLBACK;
END TRY
BEGIN CATCH
    INSERT INTO @R VALUES (@case,@body,@op,@want,CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
    ROLLBACK;
    IF CURRENT_USER = N'app_user' REVERT;
END CATCH

/* 06 应用物理删除订单 —— 拒绝（229，DENY 生效） */
SET @case=N'06'; SET @body=N'app_user'; SET @op=N'DELETE orders'; SET @want=N'229 拒绝';
BEGIN TRAN;
BEGIN TRY
    EXECUTE AS USER = N'app_user';
    DELETE FROM dbo.orders WHERE order_no = N'W2R-ROLEAPP';
    REVERT;
    INSERT INTO @R VALUES (@case,@body,@op,@want,N'意外成功',N'不符合');
    ROLLBACK;
END TRY
BEGIN CATCH
    INSERT INTO @R VALUES (@case,@body,@op,@want,CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER()=229 THEN N'符合' ELSE N'不符合' END);
    ROLLBACK;
    IF CURRENT_USER = N'app_user' REVERT;
END CATCH

/* 07 应用执行 DDL —— 拒绝（262，无 CREATE TABLE 权限；262 会把
   事务置为不可提交，靠「先 ROLLBACK 后 REVERT」正确恢复身份） */
SET @case=N'07'; SET @body=N'app_user'; SET @op=N'CREATE TABLE'; SET @want=N'262 拒绝';
BEGIN TRAN;
BEGIN TRY
    EXECUTE AS USER = N'app_user';
    CREATE TABLE dbo.W2R_forbidden(id INT);
    REVERT;
    INSERT INTO @R VALUES (@case,@body,@op,@want,N'意外成功',N'不符合');
    ROLLBACK;
END TRY
BEGIN CATCH
    INSERT INTO @R VALUES (@case,@body,@op,@want,CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER() IN (262,229) THEN N'符合' ELSE N'不符合' END);
    ROLLBACK;
    IF CURRENT_USER = N'app_user' REVERT;
END CATCH

/* 08 应用写员工表 —— 拒绝（229） */
SET @case=N'08'; SET @body=N'app_user'; SET @op=N'UPDATE employee'; SET @want=N'229 拒绝';
BEGIN TRAN;
BEGIN TRY
    EXECUTE AS USER = N'app_user';
    UPDATE dbo.employee SET account_status=N'正常' WHERE employee_id=-1;
    REVERT;
    INSERT INTO @R VALUES (@case,@body,@op,@want,N'意外成功',N'不符合');
    ROLLBACK;
END TRY
BEGIN CATCH
    INSERT INTO @R VALUES (@case,@body,@op,@want,CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER()=229 THEN N'符合' ELSE N'不符合' END);
    ROLLBACK;
    IF CURRENT_USER = N'app_user' REVERT;
END CATCH

/* ============================================================
   输出结果与汇总（自检不合格直接抛错，配合 sqlcmd -b 非零退出）
   ============================================================ */
SELECT * FROM @R ORDER BY 用例;
SELECT (SELECT COUNT(*) FROM @R WHERE 判定=N'符合') AS 符合, COUNT(*) AS 总数 FROM @R;

/* 收尾自检：角色与成员已存在、无残留测试数据 */
SELECT (SELECT COUNT(*) FROM sys.database_principals
        WHERE name IN (N'role_app',N'role_customer')) AS 角色数,       -- 期望 2
       (SELECT COUNT(*) FROM dbo.orders WHERE order_no=N'W2R-ROLEAPP') AS 残留订单, -- 期望 0
       OBJECT_ID(N'dbo.W2R_forbidden') AS 残留表;                       -- 期望 NULL

IF EXISTS (SELECT 1 FROM @R WHERE 判定=N'不符合')
    THROW 50030, N'role_app.sql：存在权限用例不符合预期', 1;
IF (SELECT COUNT(*) FROM sys.database_principals
    WHERE name IN (N'role_app',N'role_customer')) <> 2
    THROW 50031, N'role_app.sql：应用角色数量异常', 1;
IF EXISTS (SELECT 1 FROM dbo.orders WHERE order_no=N'W2R-ROLEAPP')
    THROW 50032, N'role_app.sql：存在残留测试订单', 1;
IF OBJECT_ID(N'dbo.W2R_forbidden') IS NOT NULL
    THROW 50033, N'role_app.sql：存在残留测试表', 1;
GO
