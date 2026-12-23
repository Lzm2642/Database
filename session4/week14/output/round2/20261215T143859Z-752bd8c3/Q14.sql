-- 查询已完成订单数不少于3单的会员信息
SELECT
    m.member_id,
    m.member_name,
    COUNT(o.order_id) AS order_count,
    CAST(SUM(o.amount) AS decimal(18,2)) AS total_amount
FROM
    member m
LEFT JOIN
    orders o ON m.member_id = o.member_id AND o.status IN ('已完成')
GROUP BY
    m.member_id, m.member_name
HAVING
    COUNT(o.order_id) >= 3
ORDER BY
    total_amount DESC