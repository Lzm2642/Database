-- 统计2026年9月21日当天已完成的订单数和实收金额合计
SELECT
    COUNT(DISTINCT o.order_id) AS completed_order_count,
    CAST(SUM(o.amount) AS decimal(18,2)) AS total_receipt_amount
FROM
    orders o
WHERE
    o.status = '已完成'
    AND o.order_time >= '2026-09-21'
    AND o.order_time < '2026-09-22'