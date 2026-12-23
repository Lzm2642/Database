```sql
SELECT
    CASE
        WHEN orders.source = '到店' THEN FORMAT(SUM(orders.amount) / COUNT(DISTINCT orders.order_id), '0.00')
        ELSE FORMAT(SUM(orders.amount) / COUNT(DISTINCT orders.order_id), '0.00')
    END AS AverageAmount
FROM
    orders
WHERE
    orders.status = '已完成'
GROUP BY
    CASE
        WHEN orders.source = '到店' THEN '到店'
        ELSE '外卖'
    END
```