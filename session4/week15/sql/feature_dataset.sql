/* Week15 商品每日销量特征数据集
   粒度：一个在售商品一天一行。
   口径：仅统计已完成订单；无销售日期保留并补 0。
   日期：2026-09-14 至 2026-12-12（90 天）。
   商品：当前在售商品（P001—P010，共 10 个）。
   说明：库存是当前状态数据，不作为本查询的每日历史特征；库存数据由历史数据生成脚本单独保存。
*/
SET NOCOUNT ON;

DECLARE @start_date date = '2026-09-14';
DECLARE @end_date date = '2026-12-12';

WITH dates AS (
    SELECT @start_date AS sale_date
    UNION ALL
    SELECT DATEADD(day, 1, sale_date)
    FROM dates
    WHERE sale_date < @end_date
),
products AS (
    SELECT
        product_id,
        product_code,
        product_name,
        category_id,
        price
    FROM dbo.product
    WHERE status = N'在售'
),
holidays AS (
    SELECT holiday_date, holiday_name
    FROM (VALUES
        (CONVERT(date, '2026-09-25'), N'中秋节'),
        (CONVERT(date, '2026-10-01'), N'国庆节'),
        (CONVERT(date, '2026-10-02'), N'国庆节'),
        (CONVERT(date, '2026-10-03'), N'国庆节'),
        (CONVERT(date, '2026-10-04'), N'国庆节'),
        (CONVERT(date, '2026-10-05'), N'国庆节'),
        (CONVERT(date, '2026-10-06'), N'国庆节'),
        (CONVERT(date, '2026-10-07'), N'国庆节')
    ) AS h(holiday_date, holiday_name)
),
order_lines AS (
    SELECT
        CONVERT(date, o.order_time) AS sale_date,
        oi.product_id,
        o.order_id,
        SUM(oi.quantity) AS qty,
        SUM(oi.quantity * oi.unit_price) AS amount
    FROM dbo.orders AS o
    JOIN dbo.order_item AS oi ON oi.order_id = o.order_id
    WHERE o.status = N'已完成'
      AND o.order_time >= @start_date
      AND o.order_time < DATEADD(day, 1, @end_date)
    GROUP BY CONVERT(date, o.order_time), oi.product_id, o.order_id
),
sales AS (
    SELECT
        sale_date,
        product_id,
        SUM(qty) AS sales_qty,
        COUNT(*) AS order_count,
        CAST(SUM(amount) AS decimal(12, 2)) AS sales_amount
    FROM order_lines
    GROUP BY sale_date, product_id
)
SELECT
    d.sale_date,
    p.product_id,
    p.product_code,
    p.product_name,
    p.category_id,
    p.price,
    CAST(COALESCE(s.sales_qty, 0) AS int) AS sales_qty,
    CAST(COALESCE(s.order_count, 0) AS int) AS order_count,
    CAST(COALESCE(s.sales_amount, 0.00) AS decimal(12, 2)) AS sales_amount,
    CAST(CASE WHEN DATEDIFF(day, '1900-01-01', d.sale_date) % 7 IN (5, 6) THEN 1 ELSE 0 END AS bit) AS is_weekend,
    CAST(CASE WHEN h.holiday_date IS NOT NULL THEN 1 ELSE 0 END AS bit) AS is_holiday,
    ISNULL(h.holiday_name, N'') AS holiday_name
FROM dates AS d
CROSS JOIN products AS p
LEFT JOIN sales AS s
    ON s.sale_date = d.sale_date
   AND s.product_id = p.product_id
LEFT JOIN holidays AS h
    ON h.holiday_date = d.sale_date
ORDER BY d.sale_date, p.product_code
OPTION (MAXRECURSION 0);
