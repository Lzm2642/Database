-- 查询订单号20260921002包含的商品名称、购买数量、单价和明细金额
SELECT
    o.order_no AS 订单号,
    p.product_name AS 商品名称,
    oi.quantity AS 购买数量,
    p.price AS 单价,
    oi.quantity * p.price AS 明细金额
FROM
    orders o
LEFT JOIN
    order_item oi ON o.order_id = oi.order_id
LEFT JOIN
    product p ON oi.product_id = p.product_id
WHERE
    o.order_id = 20260921002