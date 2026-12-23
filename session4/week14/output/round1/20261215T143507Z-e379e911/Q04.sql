-- 查询订单号20260921002对应的会员姓名和当前积分，非会员显示空会员信息
SELECT 
    o.order_no AS 订单号,
    m.member_name AS 会员姓名,
    m.points AS 当前积分
FROM 
    orders o
LEFT JOIN 
    member m ON o.member_id = m.member_id
WHERE 
    o.order_no = '20260921002'