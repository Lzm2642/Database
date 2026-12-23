/* ============================================================
   第 10 周 · 存储过程合集 procedure.sql
   ------------------------------------------------------------
   分段编写：A 黎子木（销售统计） / B 王鹏杰（库存调整） / C 陈建宇（折扣报价）
   合并人  ：C（组员三）—— 统一段落与错误码，不覆盖 A/B 的对象。
   数据库  ：HeyTeaStoreDB v1.0 + migration_week10.sql 字段
   执行顺序：… → role_app.sql → migration_week10.sql → function.sql
             → 【procedure.sql】→ test_*.sql
   执行身份：需要 dbo（CREATE OR ALTER PROCEDURE / GRANT EXECUTE）。
   幂等性  ：全部 CREATE OR ALTER；GRANT 可重复执行。
   ------------------------------------------------------------
   【D1 冻结口径】错误码：51001 参数为空/日期非法；51002 对象不存在；
     51003 数量/金额非法；51004 折扣规则非法；51005 重复调用/状态冲突。
   ============================================================ */

SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================
   C 段 · 折扣报价（任务 5）
   ------------------------------------------------------------
   设计说明（教学点登记，详见《交接记录.md》）：
     SQL Server 标量函数体内禁止 THROW / RAISERROR（错误 443），
     因此函数只做计算与校验（非法输入返回 NULL），错误处理统一
     收敛到本过程：校验失败抛 51001 / 51002 / 51003 / 51004。
     应用下单链路与 test_discount.sql 均通过本过程取折扣。
   ============================================================ */

CREATE OR ALTER PROCEDURE dbo.sp_discount_quote
    @member_id       INT,
    @order_amount    DECIMAL(10,2),
    @category_id     INT,
    @rate            DECIMAL(4,2)  OUTPUT,
    @discount_amount DECIMAL(10,2) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    /* --- 输入检查（错误码 D1 冻结） --- */
    IF @order_amount IS NULL
        THROW 51001, N'参数为空：订单原价不能为空', 1;
    IF @order_amount < 0
        THROW 51003, N'订单原价不能为负', 1;
    IF @order_amount > 99999999.99
        THROW 51003, N'订单原价超出可保存范围', 1;
    IF @member_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.member WHERE member_id = @member_id)
        THROW 51002, N'会员不存在', 1;
    IF @category_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_id = @category_id)
        THROW 51002, N'商品分类不存在', 1;

    /* --- 计算（规则只存在于 fn_discount_rate，页面不重复计算） --- */
    SET @rate = dbo.fn_discount_rate(@member_id, @order_amount, @category_id);
    SET @discount_amount = dbo.fn_discount_amount(@member_id, @order_amount, @category_id);

    /* --- 结果自检 --- */
    IF @rate IS NULL OR @rate NOT BETWEEN 0 AND 1
        THROW 51004, N'折扣规则非法或折扣率越界', 1;
    IF @discount_amount IS NULL OR @discount_amount < 0
       OR @discount_amount > @order_amount
        THROW 51004, N'折扣金额计算非法', 1;
END
GO

/* ============================================================
   C 段 · 折扣对象权限（最小权限：只授应用运行角色）
   ============================================================ */
GRANT EXECUTE ON dbo.sp_discount_quote TO role_app;
GO

/* ============================================================
   A 段 · 销售统计（任务 1 · 黎子木）
   ------------------------------------------------------------
   对象：sp_sales_statistics(@start_date DATE, @end_date DATE)
   结果集 1：订单数/销售数量/销售金额/优惠金额/实收金额
            （无销售返回 0 行口径；销售金额为折前销售额，见口径定案
              《交接记录.md》§九）；
   结果集 2：商品编号/名称/数量/金额/订单数（折前口径，与
            fn_sales_summary 完全一致，对拍见 test_week10_sales.py）。
   错误：空参数、开始 > 结束 → 51001。
   ============================================================ */
CREATE OR ALTER PROCEDURE dbo.sp_sales_statistics
    @start_date DATE,
    @end_date   DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    /* ---------- 输入检查 ---------- */
    IF @start_date IS NULL OR @end_date IS NULL
        THROW 51001, N'开始日期和结束日期不能为空', 1;

    IF @start_date > @end_date
        THROW 51001, N'开始日期不能晚于结束日期', 1;

    /* ---------- 结果集 1：汇总行 ----------
       销售金额 = 折前销售额（SUM original_amount，历史订单按无折扣
       回填后即成交金额）；优惠金额 = SUM discount_amount；
       实收金额 = SUM amount。三者恒满足 折前 − 优惠 = 实收。 ---------- */
    SELECT
        COUNT_BIG(*) AS 订单数,
        (SELECT COALESCE(SUM(i.quantity), 0)
         FROM dbo.order_item AS i
         JOIN dbo.orders AS o2 ON o2.order_id = i.order_id
         WHERE o2.status <> N'已取消'
           AND o2.order_time >= @start_date
           AND o2.order_time < DATEADD(day, 1, @end_date)) AS 销售数量,
        CAST(COALESCE(SUM(o.original_amount), 0) AS DECIMAL(10, 2)) AS 销售金额,
        CAST(COALESCE(SUM(o.discount_amount), 0) AS DECIMAL(10, 2)) AS 优惠金额,
        CAST(COALESCE(SUM(o.amount), 0) AS DECIMAL(10, 2)) AS 实收金额
    FROM dbo.orders AS o
    WHERE o.status <> N'已取消'
      AND o.order_time >= @start_date
      AND o.order_time < DATEADD(day, 1, @end_date);

    /* ---------- 结果集 2：商品明细 ---------- */
    SELECT
        p.product_code AS 商品编号,
        p.product_name AS 商品名称,
        SUM(i.quantity) AS 销售数量,
        CAST(SUM(i.quantity * i.unit_price) AS DECIMAL(10, 2)) AS 销售金额,
        COUNT(DISTINCT o.order_id) AS 订单数
    FROM dbo.orders AS o
    INNER JOIN dbo.order_item AS i
        ON i.order_id = o.order_id
    INNER JOIN dbo.product AS p
        ON p.product_id = i.product_id
    WHERE o.status <> N'已取消'
      AND o.order_time >= @start_date
      AND o.order_time < DATEADD(day, 1, @end_date)
    GROUP BY p.product_code, p.product_name
    ORDER BY p.product_code;
END
GO

GRANT EXECUTE ON dbo.sp_sales_statistics TO role_app;
GO


/* ============================================================
   B 段 · 库存调整（任务 2 · 王鹏杰）
   ------------------------------------------------------------
   对象：sp_inventory_adjust(@material_id INT, @adjust_qty DECIMAL(10,2),
                             @reason NVARCHAR(100), @employee_id INT,
                             @batch_id INT = NULL)
   口径：原料/员工不存在 → 51002；数量为 0 / 负调整超可用库存 → 51003；
         同事务调整批次 + 汇总 + 流水，返回调整后库存。
   ============================================================ */
CREATE OR ALTER PROCEDURE dbo.sp_inventory_adjust
    @material_id INT,
    @adjust_qty DECIMAL(10, 2),
    @reason NVARCHAR(100),
    @employee_id INT,
    @batch_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @material_id IS NULL OR @employee_id IS NULL OR @adjust_qty IS NULL
       OR NULLIF(TRIM(@reason), N'') IS NULL
        THROW 51001, N'原料、员工、调整量和调整原因必填', 1;
    IF @adjust_qty = 0
        THROW 51003, N'调整量不能为零', 1;

    DECLARE @outer_transaction BIT = CASE WHEN @@TRANCOUNT > 0 THEN 1 ELSE 0 END;
    DECLARE @before DECIMAL(10, 2), @after DECIMAL(11, 2);
    DECLARE @batch_count BIGINT, @batch_total DECIMAL(38, 2);
    DECLARE @remaining DECIMAL(10, 2), @received DECIMAL(10, 2);
    DECLARE @updated DECIMAL(11, 2), @batch_status NVARCHAR(10);
    DECLARE @opened DATETIME, @received_at DATETIME, @expires DATETIME;
    DECLARE @previous_employee SQL_VARIANT = SESSION_CONTEXT(N'employee_id');
    DECLARE @previous_source SQL_VARIANT = SESSION_CONTEXT(N'inventory_source');

    IF @outer_transaction = 1
        SAVE TRANSACTION week10_inventory_adjust;
    ELSE
        BEGIN TRANSACTION;

    BEGIN TRY
        IF NOT EXISTS (
            SELECT 1 FROM dbo.employee WITH (HOLDLOCK)
            WHERE employee_id = @employee_id AND account_status = N'正常'
              AND role IN (N'库管员', N'店长')
        )
            THROW 51002, N'员工不存在、已停用或无库存调整权限', 1;

        SELECT @before = quantity
        FROM dbo.inventory WITH (UPDLOCK, HOLDLOCK)
        WHERE material_id = @material_id;
        IF @before IS NULL
            THROW 51002, N'原料库存不存在', 1;

        SELECT @batch_count = COUNT_BIG(*), @batch_total = SUM(remaining_quantity)
        FROM dbo.material_batch WITH (UPDLOCK, HOLDLOCK)
        WHERE material_id = @material_id;

        SET @after = @before + @adjust_qty;
        IF @after < 0 OR @after > 99999999.99
            THROW 51003, N'调整后库存超出允许范围', 1;

        IF @batch_count > 0
        BEGIN
            IF @batch_total <> @before
                THROW 51005, N'库存与批次数量不一致，请先核对', 1;

            SELECT @remaining = remaining_quantity, @received = in_quantity,
                   @batch_status = status, @opened = opened_time,
                   @received_at = in_time, @expires = expire_time
            FROM dbo.material_batch
            WHERE material_id = @material_id AND batch_id = @batch_id;
            IF @remaining IS NULL
                THROW 51001, N'请指定属于该原料的批次', 1;

            SET @updated = @remaining + @adjust_qty;
            IF @batch_status = N'已报损'
                THROW 51005, N'已报损批次不能盘点调整', 1;
            DECLARE @now DATETIME = GETDATE();
            IF @updated < 0 OR @updated > @received
               OR (@adjust_qty < 0 AND (@received_at > @now OR @expires <= @now
                                        OR @batch_status NOT IN (N'在库', N'已开封')))
                THROW 51003, N'批次可用库存不足或调整后超出批次数量范围', 1;

            UPDATE dbo.material_batch
            SET remaining_quantity = @updated,
                status = CASE WHEN @updated = 0 THEN N'已用完'
                              WHEN @opened IS NOT NULL THEN N'已开封' ELSE N'在库' END
            WHERE batch_id = @batch_id;
        END
        ELSE IF @batch_id IS NOT NULL
            THROW 51001, N'该原料没有指定批次', 1;

        EXEC sys.sp_set_session_context @key=N'employee_id', @value=@employee_id;
        EXEC sys.sp_set_session_context @key=N'inventory_source', @value=N'sp_inventory_adjust';
        UPDATE dbo.inventory SET quantity = @after WHERE material_id = @material_id;
        INSERT dbo.inventory_log(material_id, batch_id, change_type, quantity, employee_id, remark)
        VALUES (@material_id, @batch_id, N'盘点调整', @adjust_qty, @employee_id, TRIM(@reason));

        EXEC sys.sp_set_session_context @key=N'employee_id', @value=@previous_employee;
        EXEC sys.sp_set_session_context @key=N'inventory_source', @value=@previous_source;
        IF @outer_transaction = 0
            COMMIT TRANSACTION;

        SELECT @material_id AS material_id, @before AS quantity_before,
               CAST(@after AS DECIMAL(10, 2)) AS quantity_after, @adjust_qty AS delta;
    END TRY
    BEGIN CATCH
        IF @outer_transaction = 0 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        ELSE IF @outer_transaction = 1 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION week10_inventory_adjust;
        EXEC sys.sp_set_session_context @key=N'employee_id', @value=@previous_employee;
        EXEC sys.sp_set_session_context @key=N'inventory_source', @value=@previous_source;
        THROW;
    END CATCH
END;
GO

GRANT EXECUTE ON dbo.sp_inventory_adjust TO role_app;
GO

-- 补货查询的单笔调用入口。列表仍可直接在 SELECT 中使用标量函数。
CREATE OR ALTER PROCEDURE dbo.sp_replenishment_quote
    @material_id INT,
    @target_stock DECIMAL(10, 2),
    @replenishment_qty DECIMAL(10, 2) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @replenishment_qty = NULL;

    IF @material_id IS NULL OR @target_stock IS NULL
        THROW 51001, N'原料编号和目标库存必填', 1;
    IF @target_stock < 0
        THROW 51003, N'目标库存不能为负数', 1;

    SET @replenishment_qty = dbo.fn_replenishment_qty(@material_id, @target_stock);
    IF @replenishment_qty IS NULL
        THROW 51002, N'原料库存不存在', 1;
END;
GO

GRANT EXECUTE ON dbo.sp_replenishment_quote TO role_app;
GO
