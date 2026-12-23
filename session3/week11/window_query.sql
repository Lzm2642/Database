/* ============================================================
   第 11 周 · 窗口函数查询
   负责人：黎子木
   数据库：HeyTeaStoreDB（第 10 周对象已安装）
   统计口径：
     - 有效订单：orders.status <> N'已取消'
     - 销售数量：SUM(order_item.quantity)
     - 销售金额：SUM(order_item.quantity * order_item.unit_price)
     - 日期范围：包含开始和结束当天
   ============================================================ */

/* 继承sqlcmd -d或SSMS当前连接，不跳转正式库。
   三个临时结果表供test_window.sql核验本文件的实际输出，不写业务表。 */
SET NOCOUNT ON;
IF DB_NAME() <> N'HeyTeaStoreDB' AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 52100,N'请连接项目库或其随机实验副本',1;
GO

IF OBJECT_ID('tempdb..#w11_window_rank') IS NOT NULL DROP TABLE #w11_window_rank;
IF OBJECT_ID('tempdb..#w11_window_cumulative') IS NOT NULL DROP TABLE #w11_window_cumulative;
IF OBJECT_ID('tempdb..#w11_window_moving') IS NOT NULL DROP TABLE #w11_window_moving;
DECLARE @start_date DATE = '2026-09-01';
DECLARE @end_date   DATE = '2026-09-30';

/* ============================================================
   1. 排名查询
   ------------------------------------------------------------
   业务问题：哪些商品销售金额最高？并列时名次如何处理？
   RANK       ：并列后跳号（1,2,2,4）
   DENSE_RANK ：并列不跳号（1,2,2,3）
   ROW_NUMBER ：不并列，按订单数、商品编号给出唯一序号
   ============================================================ */
PRINT N'=== 1. 商品销售排名（RANK / DENSE_RANK / ROW_NUMBER） ===';

WITH product_sales AS
(
    SELECT
        p.product_code,
        p.product_name,
        SUM(i.quantity) AS sales_qty,
        CAST(SUM(i.quantity * i.unit_price) AS DECIMAL(10, 2)) AS sales_amount,
        COUNT(DISTINCT o.order_id) AS order_count
    FROM dbo.orders AS o
    INNER JOIN dbo.order_item AS i
        ON i.order_id = o.order_id
    INNER JOIN dbo.product AS p
        ON p.product_id = i.product_id
    WHERE o.status <> N'已取消'
      AND o.order_time >= @start_date
      AND o.order_time < DATEADD(day, 1, @end_date)
    GROUP BY p.product_code, p.product_name
)
SELECT
    product_code AS 商品编号,
    product_name AS 商品名称,
    sales_qty AS 销售数量,
    sales_amount AS 销售金额,
    order_count AS 订单数,
    RANK() OVER (ORDER BY sales_amount DESC) AS 金额名次_RANK,
    DENSE_RANK() OVER (ORDER BY sales_qty DESC) AS 数量名次_DENSE_RANK,
    ROW_NUMBER() OVER (ORDER BY order_count DESC, product_code) AS 订单数序号
INTO #w11_window_rank
FROM product_sales
;
SELECT * FROM #w11_window_rank ORDER BY 金额名次_RANK, 商品编号;

/* ============================================================
   2. 累计值查询
   ------------------------------------------------------------
   业务问题：截至每个订单日，累计销售额和累计销量是多少？
   排序字段：order_date 升序；
   窗口范围：UNBOUNDED PRECEDING → CURRENT ROW。
   ============================================================ */
PRINT N'=== 2. 按订单日累计销售金额/数量 ===';

WITH daily_sales AS
(
    SELECT
        CAST(o.order_time AS DATE) AS order_date,
        COUNT(DISTINCT o.order_id) AS order_count,
        SUM(i.quantity) AS sales_qty,
        CAST(SUM(i.quantity * i.unit_price) AS DECIMAL(10, 2)) AS sales_amount
    FROM dbo.orders AS o
    INNER JOIN dbo.order_item AS i
        ON i.order_id = o.order_id
    WHERE o.status <> N'已取消'
      AND o.order_time >= @start_date
      AND o.order_time < DATEADD(day, 1, @end_date)
    GROUP BY CAST(o.order_time AS DATE)
)
SELECT
    order_date AS 订单日期,
    order_count AS 当日订单数,
    sales_qty AS 当日销量,
    sales_amount AS 当日销售额,
    SUM(sales_amount) OVER (
        ORDER BY order_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS 累计销售额,
    SUM(sales_qty) OVER (
        ORDER BY order_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS 累计销量
INTO #w11_window_cumulative
FROM daily_sales
;
SELECT * FROM #w11_window_cumulative ORDER BY 订单日期;

/* ============================================================
   3. 移动平均查询
   ------------------------------------------------------------
   业务问题：最近 3 个“有销售的订单日”的平均销售额是多少？
   注意：这里是最近 3 个订单日，不是自然日历连续 3 天；
   窗口范围：2 PRECEDING → CURRENT ROW，共最多 3 行。
   ============================================================ */
PRINT N'=== 3. 最近 3 个订单日的销售额移动平均 ===';

WITH daily_sales AS
(
    SELECT
        CAST(o.order_time AS DATE) AS order_date,
        CAST(SUM(i.quantity * i.unit_price) AS DECIMAL(10, 2)) AS sales_amount
    FROM dbo.orders AS o
    INNER JOIN dbo.order_item AS i
        ON i.order_id = o.order_id
    WHERE o.status <> N'已取消'
      AND o.order_time >= @start_date
      AND o.order_time < DATEADD(day, 1, @end_date)
    GROUP BY CAST(o.order_time AS DATE)
), moving AS
(
    SELECT
        order_date,
        sales_amount,
        COUNT(*) OVER (
            ORDER BY order_date
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ) AS window_days,
        CAST(AVG(sales_amount) OVER (
            ORDER BY order_date
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ) AS DECIMAL(10, 2)) AS moving_avg_3
    FROM daily_sales
)
SELECT
    order_date AS 订单日期,
    sales_amount AS 当日销售额,
    window_days AS 窗口内订单日数,
    moving_avg_3 AS 最近3个订单日平均销售额
INTO #w11_window_moving
FROM moving
;
SELECT * FROM #w11_window_moving ORDER BY 订单日期;
GO
