-- 计算已完成订单中到店和外卖的平均实收金额
SELECT
    CASE
        WHEN orders.source = '到店' THEN CAST(AVG(orders.amount) AS decimal(18,2))
        ELSE NULL
    END AS 店到平均实收金额,
    CASE
        WHEN orders.source = '外卖' THEN CAST(AVG(orders.amount) AS decimal(18,2))
        ELSE NULL
    END AS 外卖平均实收金额
FROM
    orders
LEFT JOIN
    member ON orders.member_id = member.member_id
WHERE
    orders.status = '已完成'
GROUP BY
    orders.source