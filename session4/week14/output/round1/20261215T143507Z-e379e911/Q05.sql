-- 查询2026年9月已完成订单中各商品分类的销售数量和销售金额
SELECT 
    c.category_name,
    SUM(o.quantity * oi.unit_price) AS total_sales_amount,
    COUNT(o.order_id) AS total_sales_count
FROM 
    product p
JOIN 
    category c ON p.category_id = c.category_id
JOIN 
    orders o ON p.product_id = oi.product_id
JOIN 
    order_item oi ON o.order_id = oi.order_id
WHERE 
    o.status = '已完成' AND 
    YEAR(o.order_time) = 2026 AND 
    MONTH(o.order_time) = 9
GROUP BY 
    c.category_name
ORDER BY 
    total_sales_amount DESC