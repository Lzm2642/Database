-- 统计已完成订单数和实收金额，日期范围为2026年9月7日至2026年9月13日
SELECT
    COUNT(DISTINCT o.order_id) AS completed_order_count,
    CAST(SUM(o.amount) AS decimal(18,2)) AS total_receipt_amount
FROM
    orders o
WHERE
    o.status = '已完成'
    AND o.order_time >= '2026-09-07'
    AND o.order_time < '2026-09-14'