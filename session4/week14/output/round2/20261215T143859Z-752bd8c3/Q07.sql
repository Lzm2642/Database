-- 统计已完成订单中到店和外卖的订单数及实收金额合计
SELECT
    CASE WHEN orders.source = '到店' THEN '到店订单' ELSE '外卖订单' END AS 订单类型,
    COUNT(orders.order_id) AS 订单数,
    SUM(orders.amount) AS 实收金额合计
FROM
    orders
JOIN
    member ON orders.member_id = member.member_id
WHERE
    orders.status = '已完成'
GROUP BY
    CASE WHEN orders.source = '到店' THEN '到店订单' ELSE '外卖订单' END