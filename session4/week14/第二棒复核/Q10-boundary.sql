WITH member AS (SELECT 901 AS member_id, N'测试会员' AS member_name),
orders AS (SELECT 1 AS order_id,901 AS member_id,N'已取消' AS status)
-- 查询从未产生过已完成订单的会员编号和姓名
SELECT
    m.member_id,
    COALESCE(m.member_name, '匿名会员') AS member_name
FROM
    member m
LEFT JOIN
    orders o ON m.member_id = o.member_id
GROUP BY
    m.member_id, m.member_name
HAVING
    COUNT(o.order_id) = 0;
