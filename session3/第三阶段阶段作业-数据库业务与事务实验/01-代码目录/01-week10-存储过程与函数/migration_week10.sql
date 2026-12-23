/* ============================================================
   第 10 周 · 折扣字段迁移脚本 migration_week10.sql
   ------------------------------------------------------------
   负责人 ：组员三 陈建宇（任务 5：折扣计算业务）
   数据库 ：HeyTeaStoreDB v1.0（19 表 / 3 触发器 / 4 视图）
   执行顺序：09_full_setup.sql → constraint.sql → role.sql → view.sql
             → week6/migration.sql → customization_names.sql
             → customization_materials.sql → crystal_boba.sql
             → role_app.sql → 【migration_week10.sql】
             → function.sql → procedure.sql → test_*.sql
   执行身份：需要 dbo —— ALTER TABLE / 加约束都要求权限。
   幂等性  ：本脚本可重复执行；字段/约束存在时跳过，回填条件只命中
             尚未回填的历史行。
   ------------------------------------------------------------
   【迁移内容】
     · dbo.orders 增加 3 列（订单级折扣快照）：
         original_amount  DECIMAL(10,2) NOT NULL DEFAULT (0)     原价合计
         discount_rate    DECIMAL(4,2)  NOT NULL DEFAULT (1.00)  折扣率 0–1
         discount_amount  DECIMAL(10,2) NOT NULL DEFAULT (0)     优惠金额
     · 历史订单回填口径：历史订单视为「无折扣」——原价 = 成交金额、
       折扣率 1.00、优惠金额 0（保守且可核对，见《第10周任务分工》3.2-6）。
     · order_item 不增加 original_unit_price：折扣是订单级（按订单原价
       总额计算），明细 unit_price 保存折前单价快照（2026-11-18 口径
       定案，见《交接记录.md》§九），回填口径自洽。
     · 不新增 CHECK(amount = original_amount - discount_amount)：
       该恒等式由应用层与 sp_discount_quote 保证；数据库只加范围约束，
       避免误伤存量脚本对 amount 的写入（见交接记录）。
   ------------------------------------------------------------
   【自检口径】失败抛 50040–50043（脚本级错误码，与业务错误码 51001–51005 区分）。
   ============================================================ */

SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

/* 本脚本不写 USE，由 sqlcmd -d <库名> 指定目标库，避免误作用于主库。 */

/* ============================================================
   第 1 节  字段（幂等）
   ============================================================ */
IF COL_LENGTH('dbo.orders','original_amount') IS NULL
    ALTER TABLE dbo.orders ADD original_amount DECIMAL(10,2) NOT NULL
        CONSTRAINT DF_orders_original_amount DEFAULT (0);
IF COL_LENGTH('dbo.orders','discount_rate') IS NULL
    ALTER TABLE dbo.orders ADD discount_rate DECIMAL(4,2) NOT NULL
        CONSTRAINT DF_orders_discount_rate DEFAULT (1.00);
IF COL_LENGTH('dbo.orders','discount_amount') IS NULL
    ALTER TABLE dbo.orders ADD discount_amount DECIMAL(10,2) NOT NULL
        CONSTRAINT DF_orders_discount_amount DEFAULT (0);
GO

/* ============================================================
   第 2 节  历史订单回填（幂等：只命中「未回填」的默认值行）
   ============================================================ */
UPDATE dbo.orders
SET original_amount = amount
WHERE original_amount = 0 AND discount_rate = 1.00 AND discount_amount = 0;
GO

/* ============================================================
   第 3 节  范围约束（幂等）
   ============================================================ */
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints
               WHERE name = N'CK_orders_original_amount_nonneg'
                 AND parent_object_id = OBJECT_ID('dbo.orders'))
    ALTER TABLE dbo.orders ADD CONSTRAINT CK_orders_original_amount_nonneg
        CHECK (original_amount >= 0);

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints
               WHERE name = N'CK_orders_discount_rate_range'
                 AND parent_object_id = OBJECT_ID('dbo.orders'))
    ALTER TABLE dbo.orders ADD CONSTRAINT CK_orders_discount_rate_range
        CHECK (discount_rate BETWEEN 0 AND 1);

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints
               WHERE name = N'CK_orders_discount_amount_range'
                 AND parent_object_id = OBJECT_ID('dbo.orders'))
    ALTER TABLE dbo.orders ADD CONSTRAINT CK_orders_discount_amount_range
        CHECK (discount_amount >= 0 AND discount_amount <= original_amount);
GO

/* ============================================================
   第 4 节  自检与汇总输出
   ============================================================ */
SELECT
    (SELECT COUNT(*) FROM sys.columns
     WHERE object_id = OBJECT_ID('dbo.orders')
       AND name IN (N'original_amount',N'discount_rate',N'discount_amount')) AS 折扣字段数,   -- 期望 3
    (SELECT COUNT(*) FROM dbo.orders
     WHERE discount_rate = 1.00 AND original_amount <> amount)   AS 无折扣订单回填不一致,   -- 期望 0
    (SELECT COUNT(*) FROM dbo.orders
     WHERE discount_rate < 1.00 AND amount <> original_amount - discount_amount) AS 折扣订单恒等式破坏, -- 期望 0
    (SELECT COUNT(*) FROM dbo.orders)                            AS 订单总数;
GO

IF (SELECT COUNT(*) FROM sys.columns
    WHERE object_id = OBJECT_ID('dbo.orders')
      AND name IN (N'original_amount',N'discount_rate',N'discount_amount')) <> 3
    THROW 50040, N'migration_week10.sql：折扣字段数量异常', 1;

IF EXISTS (SELECT 1 FROM dbo.orders
           WHERE discount_rate = 1.00 AND original_amount <> amount)
    THROW 50041, N'migration_week10.sql：无折扣历史订单回填不一致', 1;

IF EXISTS (SELECT 1 FROM dbo.orders
           WHERE discount_rate < 1.00 AND amount <> original_amount - discount_amount)
    THROW 50042, N'migration_week10.sql：折扣订单金额恒等式被破坏', 1;

IF EXISTS (SELECT 1 FROM sys.check_constraints
           WHERE parent_object_id = OBJECT_ID('dbo.orders')
             AND name NOT LIKE N'CK_orders_discount%' AND name NOT LIKE N'%discount%'
             AND definition LIKE N'%discount_rate%')
    THROW 50043, N'migration_week10.sql：存在来源不明的折扣约束', 1;
GO

PRINT N'migration_week10.sql 执行完成：orders 已具备原价/折扣率/优惠金额三列，历史订单按无折扣口径回填。';
GO
