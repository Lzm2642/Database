-- 查询2026年9月已完成订单中销量最高的5个商品
SELECT TOP 5
    p.product_code,
    p.product_name,
    SUM(o.quantity) AS total_sales
FROM
    orders o
JOIN
    product p ON o.product_id = p.product_id
WHERE
    o.status = '已完成'
    AND YEAR(o.order_time) = 2026
    AND MONTH(o.order_time) = 9
GROUP BY
    p.product_code,
    p.product_name
ORDER BY
    total_sales DESC,
    p.product_code ASC