SELECT 
    o.order_no,
    p.product_name,
    oi.quantity,
    oi.unit_price,
    oi.quantity * oi.unit_price AS detail_amount
FROM 
    orders o
JOIN 
    order_item oi ON o.order_id = oi.order_id
JOIN 
    product p ON oi.product_id = p.product_id
WHERE 
    o.order_no = '20260921002'