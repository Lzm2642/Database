/* 第 15 周基线占位特征 SQL（参考实现，不是黎子木的正式交付）。
   正式交付以 sql/feature_dataset.sql 为准；该文件入库后 tools/verify_week15.py 自动改用它。
   口径见 第15周任务分工.md §三：
     · 日期 2026-09-14 ~ 2026-12-12，递归 CTE 生成 90 个连续自然日；
     · 商品范围：在售且 P001—P010，共 10 个；
     · 商品 × 日期笛卡尔积成网格，LEFT JOIN 已完成订单明细的聚合，无销售补 0；
     · 销量只统计 orders.status = N'已完成'；sales_amount = Σ(quantity × order_item.unit_price)；
     · 周末用 1900-01-01（周一）起的日期差模 7 判定，不依赖 DATEFIRST / 语言设置；
     · 节假日为手工固定映射：2026-09-25 中秋节、2026-10-01 ~ 10-07 国庆节；
     · 库存特征 stock_qty 未纳入（分工 §3.2 允许不纳入时在说明中注明），不输出该列。

   输出 12 列 × 900 行，按 sale_date, product_id 排序。只读，不修改任何表。 */
SET NOCOUNT ON;

DECLARE @start_date date = CONVERT(date, '2026-09-14');
DECLARE @end_date   date = CONVERT(date, '2026-12-12');

WITH dates AS (
    SELECT @start_date AS sale_date
    UNION ALL
    SELECT DATEADD(DAY, 1, sale_date)
    FROM dates
    WHERE sale_date < @end_date
),
products AS (
    SELECT p.product_id, p.product_code, p.product_name, p.category_id, p.price
    FROM dbo.product AS p
    WHERE p.status = N'在售'
      AND p.product_code IN ('P001', 'P002', 'P003', 'P004', 'P005',
                             'P006', 'P007', 'P008', 'P009', 'P010')
),
grid AS (
    SELECT d.sale_date, p.product_id, p.product_code, p.product_name, p.category_id, p.price
    FROM dates AS d
    CROSS JOIN products AS p
),
completed AS (
    SELECT CONVERT(date, o.order_time) AS sale_date,
           oi.product_id,
           SUM(oi.quantity) AS sales_qty,
           COUNT(DISTINCT o.order_id) AS order_count,
           SUM(oi.quantity * oi.unit_price) AS sales_amount
    FROM dbo.orders AS o
    INNER JOIN dbo.order_item AS oi ON oi.order_id = o.order_id
    WHERE o.status = N'已完成'
    GROUP BY CONVERT(date, o.order_time), oi.product_id
),
holidays AS (
    SELECT v.holiday_date, v.holiday_name
    FROM (VALUES
        (CONVERT(date, '2026-09-25'), N'中秋节'),
        (CONVERT(date, '2026-10-01'), N'国庆节'),
        (CONVERT(date, '2026-10-02'), N'国庆节'),
        (CONVERT(date, '2026-10-03'), N'国庆节'),
        (CONVERT(date, '2026-10-04'), N'国庆节'),
        (CONVERT(date, '2026-10-05'), N'国庆节'),
        (CONVERT(date, '2026-10-06'), N'国庆节'),
        (CONVERT(date, '2026-10-07'), N'国庆节')
    ) AS v(holiday_date, holiday_name)
)
SELECT g.sale_date,
       g.product_id,
       g.product_code,
       g.product_name,
       g.category_id,
       g.price,
       CONVERT(INT, COALESCE(c.sales_qty, 0)) AS sales_qty,
       CONVERT(INT, COALESCE(c.order_count, 0)) AS order_count,
       CONVERT(DECIMAL(12, 2), COALESCE(c.sales_amount, 0)) AS sales_amount,
       CASE WHEN DATEDIFF(DAY, CONVERT(date, '1900-01-01'), g.sale_date) % 7 IN (5, 6)
            THEN 1 ELSE 0 END AS is_weekend,
       CASE WHEN h.holiday_name IS NULL THEN 0 ELSE 1 END AS is_holiday,
       h.holiday_name
FROM grid AS g
LEFT JOIN completed AS c
       ON c.sale_date = g.sale_date AND c.product_id = g.product_id
LEFT JOIN holidays AS h
       ON h.holiday_date = g.sale_date
ORDER BY g.sale_date, g.product_id
OPTION (MAXRECURSION 100);
