-- 查询已完成订单中实收金额最高的5笔订单
SELECT TOP 5
    o.order_no AS 订单号,
    o.amount AS 实收金额,
    m.member_name AS 会员姓名,
    o.order_time AS 下单时间
FROM
    orders o
LEFT JOIN
    member m ON o.member_id = m.member_id
WHERE
    o.status = '已完成'
ORDER BY
    o.amount DESC,
    o.order_id ASC