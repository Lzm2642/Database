-- 查询在售商品中价格不低于29元的商品编码、名称和价格
SELECT 
    p.product_code,
    p.product_name,
    p.price
FROM 
    product p
JOIN 
    category c ON p.category_id = c.category_id
WHERE 
    p.status = '在售'
    AND p.price >= 29
ORDER BY 
    p.price DESC