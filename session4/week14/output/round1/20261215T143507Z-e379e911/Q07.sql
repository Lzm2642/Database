SELECT 
    CASE 
        WHEN orders.source = '到店' THEN '到店订单数'
        ELSE '外卖订单数'
    END AS 订单类型,
    COUNT(orders.order_id) AS 订单数,
    SUM(orders.amount) AS 实收金额合计
FROM 
    orders
WHERE 
    orders.status = '已完成'
GROUP BY 
    CASE 
        WHEN orders.source = '到店' THEN '到店订单数'
        ELSE '外卖订单数'
    END