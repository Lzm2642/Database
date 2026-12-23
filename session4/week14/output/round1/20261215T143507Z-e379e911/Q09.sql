-- 按天统计2026年9月7日至2026年9月13日已完成订单的订单数和实收金额
SELECT 
    DATEADD(DAY, -DAY(order_time), order_time) AS '统计日期',
    COUNT(order_id) AS '订单数',
    SUM(amount) AS '实收金额'
FROM 
    orders
WHERE 
    status = '已完成'
    AND order_time BETWEEN '2026-09-07' AND '2026-09-13'
GROUP BY 
    DATEADD(DAY, -DAY(order_time), order_time)