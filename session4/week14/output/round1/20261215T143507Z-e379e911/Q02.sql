SELECT COUNT(*) AS 订单数, SUM(orders.amount) AS 实收金额
FROM orders
WHERE orders.status = '已完成' AND orders.order_time >= '2026-09-21' AND orders.order_time < '2026-09-22'