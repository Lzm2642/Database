/* ============================================================
   第 10 周 · 用户定义函数合集 function.sql
   ------------------------------------------------------------
   分段编写：A 黎子木（销售汇总） / B 王鹏杰（补货量） / C 陈建宇（折扣）
   合并人  ：C（组员三）—— 统一段落与错误码，不覆盖 A/B 的对象。
   数据库  ：HeyTeaStoreDB v1.0 + migration_week10.sql 字段
   执行顺序：… → role_app.sql → migration_week10.sql → 【function.sql】
             → procedure.sql → test_*.sql
   执行身份：需要 dbo（CREATE OR ALTER FUNCTION / GRANT EXECUTE）。
   幂等性  ：全部 CREATE OR ALTER；GRANT 可重复执行。
   ------------------------------------------------------------
   【D1 冻结口径】（见《第10周任务分工》3.1 / 3.2）
     错误码：51001 参数为空/日期非法；51002 对象不存在；51003 数量/金额非法；
             51004 折扣规则非法；51005 重复调用/状态冲突。
     日期范围：>= start AND < end + 1（包含结束当天）。
   ------------------------------------------------------------
   【标量函数错误处理约定（SQL Server 限制，教学点登记）】
     标量函数体内禁止 THROW / RAISERROR / TRY…CATCH（错误 443：函数内
     对带副作用的运算符使用无效）。因此本文件的标量函数对非法输入一律
     RETURN NULL；错误码 51001–51004 由调用方 procedure.sql 的
     sp_discount_quote 统一抛出，测试脚本按「函数返回 NULL + 过程抛
     5100X」两个层面验证。详见《交接记录.md》。
   ============================================================ */

SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================
   C 段 · 折扣（任务 5）
   ------------------------------------------------------------
   规则（D1 冻结，取最低不叠加；分类折扣暂不启用）：
     非会员（@member_id 为 NULL）      → 1.00
     会员且订单原价 < 100.00           → 0.95
     会员且订单原价 >= 100.00          → 0.90
   @category_id 仅做存在性校验（NULL 表示未提供，跳过校验），
   不影响折扣率 —— 分类折扣作为可扩展点，启用需组内另行确认。
   ============================================================ */

/* ------------------------------------------------------------
   fn_discount_rate：折扣率（0–1），非法输入返回 NULL
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_discount_rate
(
    @member_id     INT,
    @order_amount  DECIMAL(10,2),
    @category_id   INT
)
RETURNS DECIMAL(4,2)
AS
BEGIN
    DECLARE @rate DECIMAL(4,2);

    -- 输入检查（函数内不能 THROW/RAISERROR，非法输入返回 NULL，
    -- 对应错误码：金额为空 51001 / 金额为负或越界 51003 /
    -- 会员或分类不存在 51002，由 sp_discount_quote 统一抛出）。
    IF @order_amount IS NULL OR @order_amount < 0 OR @order_amount > 99999999.99
        RETURN NULL;
    IF @member_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.member WHERE member_id = @member_id)
        RETURN NULL;
    IF @category_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_id = @category_id)
        RETURN NULL;

    -- 折扣规则（D1 冻结）
    IF @member_id IS NULL
        SET @rate = 1.00;
    ELSE IF @order_amount >= 100.00
        SET @rate = 0.90;
    ELSE
        SET @rate = 0.95;

    RETURN @rate;
END
GO

/* ------------------------------------------------------------
   fn_discount_amount：优惠金额 = ROUND(原价 × (1 − 折扣率), 2)
   非法输入返回 NULL（与 fn_discount_rate 同一校验链）
   ------------------------------------------------------------ */
CREATE OR ALTER FUNCTION dbo.fn_discount_amount
(
    @member_id     INT,
    @order_amount  DECIMAL(10,2),
    @category_id   INT
)
RETURNS DECIMAL(10,2)
AS
BEGIN
    DECLARE @rate DECIMAL(4,2) = dbo.fn_discount_rate(@member_id, @order_amount, @category_id);
    IF @rate IS NULL
        RETURN NULL;
    RETURN ROUND(@order_amount * (1 - @rate), 2);
END
GO

/* ============================================================
   C 段 · 折扣对象权限（最小权限：只授应用运行角色）
   ------------------------------------------------------------
   应用在 app_user（role_app）身份下通过 sp_discount_quote 调用折扣
   函数；role_customer 不直接执行数据库对象，不授予。所有权链使
   函数/过程按 dbo 权限访问 member/category，无需扩大角色表权限。
   ============================================================ */
GRANT EXECUTE ON dbo.fn_discount_rate   TO role_app;
GRANT EXECUTE ON dbo.fn_discount_amount TO role_app;
GO

/* ============================================================
   A 段 · 销售汇总（任务 4 · 黎子木）
   ------------------------------------------------------------
   对象：fn_sales_summary(@start_date DATE, @end_date DATE)
   口径：与 sp_sales_statistics 商品明细完全一致（折前口径，见
         《交接记录.md》§九）；日期包含结束当天；无销售返回空结果集。
   ============================================================ */
CREATE OR ALTER FUNCTION dbo.fn_sales_summary
(
    @start_date DATE,
    @end_date   DATE
)
RETURNS TABLE
AS
RETURN
(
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
    WHERE @start_date IS NOT NULL
      AND @end_date IS NOT NULL
      AND @start_date <= @end_date
      AND o.status <> N'已取消'
      AND o.order_time >= @start_date
      AND o.order_time < DATEADD(day, 1, @end_date)
    GROUP BY p.product_code, p.product_name
);
GO

GRANT SELECT ON dbo.fn_sales_summary TO role_app;
GO


/* ============================================================
   B 段 · 补货量（任务 3 · 王鹏杰）
   ------------------------------------------------------------
   对象：fn_replenishment_qty(@material_id INT, @target_stock DECIMAL(10,2))
   口径：可用库存 >= 目标返回 0；不足返回差额；
         无效原料、空目标和负目标返回 NULL，由调用端解释。
   ============================================================ */
CREATE OR ALTER FUNCTION dbo.fn_replenishment_qty
(
    @material_id INT,
    @target_stock DECIMAL(10, 2)
)
RETURNS DECIMAL(10, 2)
AS
BEGIN
    IF @target_stock IS NULL OR @target_stock < 0
        RETURN NULL;

    DECLARE @book DECIMAL(10, 2), @available DECIMAL(10, 2);
    DECLARE @now DATETIME = GETDATE();

    SELECT @book = i.quantity,
           @available = CASE
               WHEN b.batch_count = 0 THEN i.quantity
               WHEN b.batch_remaining <> i.quantity THEN 0
               ELSE b.available_quantity
           END
    FROM dbo.inventory AS i
    CROSS APPLY (
        SELECT COUNT_BIG(*) AS batch_count,
               SUM(remaining_quantity) AS batch_remaining,
               SUM(CASE WHEN in_time <= @now AND expire_time > @now
                            AND status IN (N'在库', N'已开封')
                        THEN remaining_quantity ELSE 0 END) AS available_quantity
        FROM dbo.material_batch
        WHERE material_id = i.material_id
    ) AS b
    WHERE i.material_id = @material_id;

    IF @book IS NULL
        RETURN NULL;

    RETURN CASE WHEN @available < @target_stock THEN @target_stock - @available ELSE 0 END;
END;
GO

GRANT EXECUTE ON dbo.fn_replenishment_qty TO role_app;
GO
