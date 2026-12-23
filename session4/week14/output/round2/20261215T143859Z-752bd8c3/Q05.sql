-- 查询2026年9月已完成订单中各商品分类的销售数量和销售金额
SELECT
    c.category_name,
    SUM(o.quantity) AS 销售数量,
    CAST(SUM(o.quantity * oi.unit_price) AS decimal(18,2)) AS 销售金额
FROM
    orders o
JOIN
    product p ON o.product_id = p.product_id
JOIN
    category c ON p.category_id = c.category_id
WHERE
    o.status = '已完成'
    AND YEAR(o.order_time) = 2026
    AND MONTH(o.order_time) = 9
GROUP BY
    c.category_name
ORDER BY
    销售金额 DESC