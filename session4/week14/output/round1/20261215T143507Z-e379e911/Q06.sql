-- 查询2026年9月已完成订单中销量最高的5个商品
SELECT TOP 5
    p.product_code,
    p.product_name,
    SUM(o.quantity) AS total_quantity
FROM
    product p
JOIN
    order_item o ON p.product_id = o.product_id
JOIN
    orders ON o.order_id = orders.order_id
WHERE
    orders.status = '已完成'
    AND YEAR(orders.order_time) = 2026
    AND MONTH(orders.order_time) = 9
GROUP BY
    p.product_code,
    p.product_name
ORDER BY
    total_quantity DESC