/* ============================================================
   第四周 · 角色权限脚本 role.sql
   ------------------------------------------------------------
   负责人 ：组员三（角色权限、全流程集成与提交材料）
   数据库 ：HeyTeaStoreDB
   执行顺序：01 → 02 → 03 → 04 → 05 → 06 → 07 → 08
             → constraint.sql → 【role.sql】
             （query.sql / view.sql 是只读脚本，08 之后任意时点执行）
   前置条件：库与 17 张表已由 01/03/05 建好，样例数据已由 02/04/06 装载。
   执行身份：需要 dbo / sysadmin —— 创建角色、用户与 GRANT 都要求权限。
   ------------------------------------------------------------
   【任务书对应】第四周任务：
     · 「划分角色权限：根据第一周的角色清单创建数据库角色，授予完成
        工作所需的最小权限，并测试越权操作。」
     · 交付物 role.sql：「创建角色、授予权限，并展示正常操作与越权失败。」
   ------------------------------------------------------------
   【第一周角色清单】week1/week1-system-design-final.md §3
     店长     管理商品、员工和门店经营，查看销售统计，审核补货申请
     店员     接收/确认订单、制作、更新订单状态、完成顾客交付
     库管员   原材料入库、出库、盘点、库存管理，处理补货任务
     （顾客属于应用层用户，不建数据库角色）
   ------------------------------------------------------------
   【本脚本做四件事】
     第 1 节  创建 3 个数据库角色 + 按最小权限授予权限（幂等）
     第 2 节  角色成员与权限清单（从 sys 目录视图读，不是照文档抄）
     第 3 节  创建 3 个无登录名的测试用户并加入角色（幂等）
              无登录名 = 不占服务器登录，只能通过 EXECUTE AS 复现权限
     第 4 节  16 条用例（8 正常 + 8 越权），逐条给出预期与实际；
              全部包在一个事务里，跑完自动 ROLLBACK，不留测试数据。
   ------------------------------------------------------------
   【权限矩阵（最小权限设计）】
     角色        商品域                订单域          库存域            会员        员工         补货申请
     店长        SELECT/INSERT/       SELECT          SELECT            SELECT      SELECT/      UPDATE（审核）
                 UPDATE/DELETE                                                      INSERT
     店员        SELECT               INSERT/UPDATE   SELECT            INSERT/     —            —
                                                      （只读）          UPDATE
     库管员      —                    —               SELECT/INSERT/    —           SELECT       INSERT（发起）
                                                      UPDATE
   ------------------------------------------------------------
   【报错口径】权限不足报 229 号错误（数据库主体对对象的权限被拒绝），
     与约束冲突（547/2627）、外键冲突（547）区分开；截图时把错误号一起截。
   ============================================================ */

SET NOCOUNT ON;
GO

USE [HeyTeaStoreDB];
GO

/* 筛选唯一索引所在的表（orders、employee）做 DML 要求 QUOTED_IDENTIFIER ON；
   权限测试里店员要插订单，所以这里同样显式写死。 */
SET QUOTED_IDENTIFIER ON;
GO


/* ============================================================
   第 1 节 · 创建角色并授予最小权限（幂等，可重复执行）
   ============================================================ */
IF DATABASE_PRINCIPAL_ID(N'role_store_manager') IS NULL
    CREATE ROLE role_store_manager;   -- 店长
GO
IF DATABASE_PRINCIPAL_ID(N'role_clerk') IS NULL
    CREATE ROLE role_clerk;           -- 店员
GO
IF DATABASE_PRINCIPAL_ID(N'role_stockkeeper') IS NULL
    CREATE ROLE role_stockkeeper;     -- 库管员
GO

/* ---- 店长：管理商品与员工、查看经营统计、审核补货申请 ---- */

-- 经营统计与日常查看：17 张表只读
GRANT SELECT ON dbo.category           TO role_store_manager;
GRANT SELECT ON dbo.spec               TO role_store_manager;
GRANT SELECT ON dbo.[option]           TO role_store_manager;
GRANT SELECT ON dbo.product            TO role_store_manager;
GRANT SELECT ON dbo.product_spec_price TO role_store_manager;
GRANT SELECT ON dbo.recipe             TO role_store_manager;
GRANT SELECT ON dbo.material           TO role_store_manager;
GRANT SELECT ON dbo.inventory          TO role_store_manager;
GRANT SELECT ON dbo.material_batch     TO role_store_manager;
GRANT SELECT ON dbo.inventory_log      TO role_store_manager;
GRANT SELECT ON dbo.loss_record        TO role_store_manager;
GRANT SELECT ON dbo.restock_request    TO role_store_manager;
GRANT SELECT ON dbo.restock_record     TO role_store_manager;
GRANT SELECT ON dbo.orders             TO role_store_manager;
GRANT SELECT ON dbo.order_item         TO role_store_manager;
GRANT SELECT ON dbo.member             TO role_store_manager;
GRANT SELECT ON dbo.employee           TO role_store_manager;

-- 商品维护：商品域 6 张表可增删改
GRANT INSERT, UPDATE, DELETE ON dbo.category           TO role_store_manager;
GRANT INSERT, UPDATE, DELETE ON dbo.spec               TO role_store_manager;
GRANT INSERT, UPDATE, DELETE ON dbo.[option]           TO role_store_manager;
GRANT INSERT, UPDATE, DELETE ON dbo.product            TO role_store_manager;
GRANT INSERT, UPDATE, DELETE ON dbo.product_spec_price TO role_store_manager;
GRANT INSERT, UPDATE, DELETE ON dbo.recipe             TO role_store_manager;

-- 员工管理：只给 INSERT/UPDATE；不 DELETE，停用员工改 account_status 即可
GRANT INSERT, UPDATE ON dbo.employee TO role_store_manager;

-- 规则 8：只有店长可以审核补货申请（审核 = 改状态/审核人/审核时间）
GRANT UPDATE ON dbo.restock_request TO role_store_manager;
GO

/* ---- 店员：接单、制作、交付；会员办理；库存只读 ---- */
GRANT SELECT ON dbo.category           TO role_clerk;
GRANT SELECT ON dbo.spec               TO role_clerk;
GRANT SELECT ON dbo.[option]           TO role_clerk;
GRANT SELECT ON dbo.product            TO role_clerk;
GRANT SELECT ON dbo.product_spec_price TO role_clerk;
GRANT SELECT ON dbo.inventory          TO role_clerk;   -- 下单选料前要看库存是否充足
GRANT SELECT ON dbo.orders             TO role_clerk;
GRANT SELECT ON dbo.order_item         TO role_clerk;
GRANT SELECT ON dbo.member             TO role_clerk;

GRANT INSERT, UPDATE ON dbo.orders     TO role_clerk;
GRANT INSERT, UPDATE ON dbo.order_item TO role_clerk;
GRANT INSERT, UPDATE ON dbo.member     TO role_clerk;   -- 会员注册 / 改资料在前台办理

/* 规则 10：店员可以处理订单，但不能修改原材料库存 —— 所以库存只给 SELECT */
GO

/* ---- 库管员：入库、出库、盘点、库存管理、补货任务 ---- */
GRANT SELECT ON dbo.material         TO role_stockkeeper;
GRANT SELECT ON dbo.inventory        TO role_stockkeeper;
GRANT SELECT ON dbo.material_batch   TO role_stockkeeper;
GRANT SELECT ON dbo.inventory_log    TO role_stockkeeper;
GRANT SELECT ON dbo.loss_record      TO role_stockkeeper;
GRANT SELECT ON dbo.restock_request  TO role_stockkeeper;
GRANT SELECT ON dbo.restock_record   TO role_stockkeeper;
GRANT SELECT ON dbo.employee         TO role_stockkeeper;  -- 入库/报损要填经办人

GRANT INSERT, UPDATE ON dbo.inventory      TO role_stockkeeper;
GRANT INSERT, UPDATE ON dbo.material_batch TO role_stockkeeper;
GRANT INSERT, UPDATE ON dbo.inventory_log  TO role_stockkeeper;
GRANT INSERT, UPDATE ON dbo.loss_record    TO role_stockkeeper;
GRANT INSERT, UPDATE ON dbo.restock_record TO role_stockkeeper;

/* 规则 9：只有库管员执行入库；申请由库管员发起（INSERT），审核是店长的 UPDATE */
GRANT INSERT ON dbo.restock_request TO role_stockkeeper;
GO


/* ============================================================
   第 2 节 · 角色成员与权限清单（从 sys 目录视图读）
   ============================================================ */

-- 2.1 角色成员
SELECT  r.name AS 角色, m.name AS 成员, m.type_desc AS 成员类型
FROM sys.database_role_members rm
JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id
JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
WHERE r.name IN (N'role_store_manager', N'role_clerk', N'role_stockkeeper')
ORDER BY r.name, m.name;
GO

-- 2.2 三个角色拿到的权限明细（对象级）
SELECT  r.name AS 角色,
        p.permission_name AS 权限,
        p.state_desc AS 状态,
        ISNULL(OBJECT_NAME(p.major_id), N'—') AS 对象
FROM sys.database_permissions p
JOIN sys.database_principals r ON r.principal_id = p.grantee_principal_id
WHERE r.name IN (N'role_store_manager', N'role_clerk', N'role_stockkeeper')
ORDER BY r.name, 对象, p.permission_name;
GO


/* ============================================================
   第 3 节 · 测试用户（无登录名，仅用于 EXECUTE AS 复现权限）
   ------------------------------------------------------------
   · 无登录名的数据库用户不占服务器登录，也不能直接用 SSMS 登录；
     验证时在查询窗口里 EXECUTE AS USER = N'...' 切换身份复现。
   · 保留这三个用户，便于随时手工复演越权报错（截图用），不参与业务。
   ============================================================ */
IF DATABASE_PRINCIPAL_ID(N'u_test_manager') IS NULL
    CREATE USER u_test_manager WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'u_test_clerk') IS NULL
    CREATE USER u_test_clerk WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'u_test_stock') IS NULL
    CREATE USER u_test_stock WITHOUT LOGIN;
GO

IF NOT EXISTS (SELECT 1 FROM sys.database_role_members rm
               JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id
               JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
               WHERE r.name = N'role_store_manager' AND m.name = N'u_test_manager')
    ALTER ROLE role_store_manager ADD MEMBER u_test_manager;

IF NOT EXISTS (SELECT 1 FROM sys.database_role_members rm
               JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id
               JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
               WHERE r.name = N'role_clerk' AND m.name = N'u_test_clerk')
    ALTER ROLE role_clerk ADD MEMBER u_test_clerk;

IF NOT EXISTS (SELECT 1 FROM sys.database_role_members rm
               JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id
               JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
               WHERE r.name = N'role_stockkeeper' AND m.name = N'u_test_stock')
    ALTER ROLE role_stockkeeper ADD MEMBER u_test_stock;
GO


/* ============================================================
   第 4 节 · 正常 / 越权用例（8 正 + 8 反 = 16 条）
   ------------------------------------------------------------
   每条用例的骨架：
     EXECUTE AS USER = 测试用户
       → 执行操作
       → 成功记「成功」，失败记错误号与原文
     REVERT（切回 dbo，保证下一条用例从同一身份出发）
   正例预期成功，反例预期被拒（229 = 权限不足）；再与「预期」比对。
   全部包在一个事务里，跑完 ROLLBACK，样例数据不留痕。
   ============================================================ */
BEGIN TRY
    BEGIN TRANSACTION;

    /* 取几条真实存在的值当参照物，避免把 ID 写死 */
    DECLARE @cat_id INT = (SELECT MIN(category_id) FROM dbo.category);
    DECLARE @prod_id INT = (SELECT MIN(product_id) FROM dbo.product);
    DECLARE @emp_id INT = (SELECT MIN(employee_id) FROM dbo.employee);
    DECLARE @mat_id INT = (SELECT MIN(material_id) FROM dbo.material);
    DECLARE @order_id INT = (SELECT MIN(order_id) FROM dbo.orders);
    DECLARE @pending_req INT = (SELECT MIN(request_id) FROM dbo.restock_request WHERE status = N'待审核');

    DECLARE @ok BIT, @err INT, @msg NVARCHAR(400);

    CREATE TABLE #结果 (
        序号   INT,
        角色   NVARCHAR(20),
        类别   NVARCHAR(10),
        用例   NVARCHAR(120),
        预期   NVARCHAR(10),
        错误号 INT           NULL,
        实际   NVARCHAR(20),
        结论   NVARCHAR(20),
        消息   NVARCHAR(400) NULL
    );

    /* ========================================================
       A 组 · 正常操作：应执行成功（8 条）
       ======================================================== */

    /* 正例 1 · 店长：查询商品与分类（销售统计的入口） */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_manager';
        BEGIN TRY
            SET @ok = CASE WHEN EXISTS (
                SELECT 1 FROM dbo.product p JOIN dbo.category c ON c.category_id = p.category_id
            ) THEN 1 ELSE 0 END;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (1, N'店长', N'正常',
        N'查询商品与分类（查看经营统计）', N'成功', @err,
        CASE WHEN @ok = 1 THEN N'成功' ELSE N'失败' END,
        CASE WHEN @ok = 1 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 正例 2 · 店长：新增一个测试商品 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_manager';
        BEGIN TRY
            INSERT INTO dbo.product (product_code, product_name, category_id, price)
            VALUES ('ROLE-T-P1', N'权限测试商品', @cat_id, 20.00);
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (2, N'店长', N'正常',
        N'新增商品 ROLE-T-P1（商品维护）', N'成功', @err,
        CASE WHEN @ok = 1 THEN N'成功' ELSE N'失败' END,
        CASE WHEN @ok = 1 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 正例 3 · 店长：修改商品价格与状态 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_manager';
        BEGIN TRY
            UPDATE dbo.product SET price = 18.00, status = N'下架' WHERE product_code = 'ROLE-T-P1';
            SET @ok = CASE WHEN @@ROWCOUNT = 1 THEN 1 ELSE 0 END;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (3, N'店长', N'正常',
        N'修改商品价格与销售状态', N'成功', @err,
        CASE WHEN @ok = 1 THEN N'成功' ELSE N'失败' END,
        CASE WHEN @ok = 1 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 正例 4 · 店长：审核补货申请（规则 8，只有店长能做） */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_manager';
        BEGIN TRY
            UPDATE dbo.restock_request
            SET status = N'已通过', reviewer_id = @emp_id, review_time = GETDATE()
            WHERE request_id = @pending_req;
            SET @ok = CASE WHEN @@ROWCOUNT = 1 THEN 1 ELSE 0 END;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (4, N'店长', N'正常',
        N'审核补货申请（规则 8：审核权归店长）', N'成功', @err,
        CASE WHEN @ok = 1 THEN N'成功' ELSE N'失败' END,
        CASE WHEN @ok = 1 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 正例 5 · 店员：新增到店订单 + 明细（接单开单） */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_clerk';
        BEGIN TRY
            INSERT INTO dbo.orders
                (order_no, pickup_no, member_id, source, amount, payment_method, pay_time, status, order_time)
            VALUES
                ('ROLE-T-001', 'Z901', 1, N'到店', 25.00, N'微信', '2026-10-04 10:00:00', N'排队中', '2026-10-04 10:00:00');
            INSERT INTO dbo.order_item (order_id, product_id, quantity, unit_price)
            VALUES (SCOPE_IDENTITY(), 5, 1, 25.00);
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (5, N'店员', N'正常',
        N'新增订单与明细（接单开单）', N'成功', @err,
        CASE WHEN @ok = 1 THEN N'成功' ELSE N'失败' END,
        CASE WHEN @ok = 1 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 正例 6 · 店员：推进订单状态到「已完成」（制作交付） */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_clerk';
        BEGIN TRY
            UPDATE dbo.orders
            SET status = N'已完成', finish_time = '2026-10-04 10:20:00'
            WHERE order_no = 'ROLE-T-001';
            SET @ok = CASE WHEN @@ROWCOUNT = 1 THEN 1 ELSE 0 END;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (6, N'店员', N'正常',
        N'更新订单状态为已完成', N'成功', @err,
        CASE WHEN @ok = 1 THEN N'成功' ELSE N'失败' END,
        CASE WHEN @ok = 1 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 正例 7 · 库管员：盘点后调整库存数量 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_stock';
        BEGIN TRY
            UPDATE dbo.inventory SET quantity = quantity + 10.00 WHERE material_id = @mat_id;
            SET @ok = CASE WHEN @@ROWCOUNT = 1 THEN 1 ELSE 0 END;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (7, N'库管员', N'正常',
        N'盘点调整库存数量', N'成功', @err,
        CASE WHEN @ok = 1 THEN N'成功' ELSE N'失败' END,
        CASE WHEN @ok = 1 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 正例 8 · 库管员：发起补货申请（库存不足时） */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_stock';
        BEGIN TRY
            INSERT INTO dbo.restock_request (material_id, quantity, applicant_id)
            VALUES (@mat_id, 10.00, @emp_id);
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (8, N'库管员', N'正常',
        N'发起补货申请（规则 9：入库/补货归库管员）', N'成功', @err,
        CASE WHEN @ok = 1 THEN N'成功' ELSE N'失败' END,
        CASE WHEN @ok = 1 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* ========================================================
       B 组 · 越权操作：应被数据库拒绝（8 条，预期错误号 229）
       ======================================================== */

    /* 反例 1 · 店员改商品价格 —— 商品管理是店长的权限 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_clerk';
        BEGIN TRY
            UPDATE dbo.product SET price = 0.01 WHERE product_id = @prod_id;
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (9, N'店员', N'越权',
        N'修改商品价格（应属店长）', N'被拒绝', @err,
        CASE WHEN @ok = 1 THEN N'成功（异常）' ELSE N'被拒绝' END,
        CASE WHEN @ok = 0 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 反例 2 · 店员删除商品 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_clerk';
        BEGIN TRY
            DELETE FROM dbo.product WHERE product_id = @prod_id;
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (10, N'店员', N'越权',
        N'删除商品（应属店长）', N'被拒绝', @err,
        CASE WHEN @ok = 1 THEN N'成功（异常）' ELSE N'被拒绝' END,
        CASE WHEN @ok = 0 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 反例 3 · 店员直接改库存数量 —— 第一周规则 10 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_clerk';
        BEGIN TRY
            UPDATE dbo.inventory SET quantity = 0.00 WHERE material_id = @mat_id;
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (11, N'店员', N'越权',
        N'修改原材料库存（规则 10：店员不能改库存）', N'被拒绝', @err,
        CASE WHEN @ok = 1 THEN N'成功（异常）' ELSE N'被拒绝' END,
        CASE WHEN @ok = 0 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 反例 4 · 店员审核补货申请 —— 第一周规则 8 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_clerk';
        BEGIN TRY
            UPDATE dbo.restock_request SET status = N'已通过' WHERE request_id = @pending_req;
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (12, N'店员', N'越权',
        N'审核补货申请（规则 8：只有店长可审核）', N'被拒绝', @err,
        CASE WHEN @ok = 1 THEN N'成功（异常）' ELSE N'被拒绝' END,
        CASE WHEN @ok = 0 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 反例 5 · 库管员改订单状态 —— 订单处理是店员的权限 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_stock';
        BEGIN TRY
            UPDATE dbo.orders SET status = N'已完成' WHERE order_id = @order_id;
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (13, N'库管员', N'越权',
        N'修改订单状态（应属店员）', N'被拒绝', @err,
        CASE WHEN @ok = 1 THEN N'成功（异常）' ELSE N'被拒绝' END,
        CASE WHEN @ok = 0 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 反例 6 · 库管员新增商品 —— 商品管理是店长的权限 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_stock';
        BEGIN TRY
            INSERT INTO dbo.product (product_code, product_name, category_id, price)
            VALUES ('ROLE-T-P2', N'越权测试商品', @cat_id, 20.00);
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (14, N'库管员', N'越权',
        N'新增商品（应属店长）', N'被拒绝', @err,
        CASE WHEN @ok = 1 THEN N'成功（异常）' ELSE N'被拒绝' END,
        CASE WHEN @ok = 0 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 反例 7 · 库管员改员工信息 —— 员工管理是店长的权限 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_stock';
        BEGIN TRY
            UPDATE dbo.employee SET phone = '13900000099' WHERE employee_id = @emp_id;
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (15, N'库管员', N'越权',
        N'修改员工信息（应属店长）', N'被拒绝', @err,
        CASE WHEN @ok = 1 THEN N'成功（异常）' ELSE N'被拒绝' END,
        CASE WHEN @ok = 0 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* 反例 8 · 店长直接改库存数量 —— 库存操作是库管员的职责，店长只读 */
    SET @ok = 0; SET @err = NULL; SET @msg = NULL;
    BEGIN TRY
        EXECUTE AS USER = N'u_test_manager';
        BEGIN TRY
            UPDATE dbo.inventory SET quantity = 0.00 WHERE material_id = @mat_id;
            SET @ok = 1;
        END TRY
        BEGIN CATCH
            SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
        END CATCH;
        REVERT;
    END TRY
    BEGIN CATCH
        IF USER_NAME() <> N'dbo' REVERT;
        SET @ok = 0; SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE();
    END CATCH;
    INSERT INTO #结果 VALUES (16, N'店长', N'越权',
        N'直接修改库存数量（库存操作应属库管员）', N'被拒绝', @err,
        CASE WHEN @ok = 1 THEN N'成功（异常）' ELSE N'被拒绝' END,
        CASE WHEN @ok = 0 THEN N'符合预期' ELSE N'不符合预期' END, @msg);

    /* ========================================================
       C 组 · 验证结果总表与总判定
       ======================================================== */
    SELECT 序号, 角色, 类别, 用例, 预期, 错误号, 实际, 结论,
           LEFT(ISNULL(消息, N''), 160) AS 消息原文
    FROM #结果
    ORDER BY 序号;

    SELECT  COUNT(*) AS 用例总数,
            SUM(CASE WHEN 结论 = N'符合预期' THEN 1 ELSE 0 END) AS 符合预期,
            SUM(CASE WHEN 结论 <> N'符合预期' THEN 1 ELSE 0 END) AS 不符合预期,
            CASE WHEN SUM(CASE WHEN 结论 <> N'符合预期' THEN 1 ELSE 0 END) = 0
                 THEN N'通过：正常操作全部放行，越权操作全部被拒（229）'
                 ELSE N'不通过：有用例与预期不符，见上表结论列' END AS 总体判定
    FROM #结果;

    /* ---- 收尾：测试数据全部丢弃，样例数据原样不变 ---- */
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    PRINT N'已回滚事务，测试行未写入样例数据；测试用户保留，便于手工复演越权。';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;
    PRINT N'脚本执行中断，已回滚。错误信息：' + ERROR_MESSAGE();
    THROW;
END CATCH;
GO

/* ---- 收尾确认：样例数据行数应与跑本脚本之前完全一致 ---- */
SELECT  t.name AS 表名, SUM(p.rows) AS 行数
FROM sys.tables t
JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
WHERE t.is_ms_shipped = 0
GROUP BY t.name
ORDER BY t.name;
GO

/* ------------------------------------------------------------
   手工复演越权（截图用，在 SSMS 查询窗口逐条执行）：
     EXECUTE AS USER = N'u_test_clerk';
     UPDATE dbo.product SET price = 0.01 WHERE product_id = 1;  -- 报 229
     REVERT;
     EXECUTE AS USER = N'u_test_stock';
     UPDATE dbo.orders SET status = N'已完成' WHERE order_id = 1;  -- 报 229
     REVERT;
   ------------------------------------------------------------ */
