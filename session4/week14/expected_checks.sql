-- Week14 自然语言问题核对 SQL
-- 数据库：HeyTeaStoreDB（SQL Server 2022 Express）
-- 所有查询均为只读；请逐题执行并与 expected_checks.md 的预期核对。

-- Q01：列出所有在售商品中价格不低于29元的商品编码、名称和价格，按价格从高到低排序。
SELECT product_code,product_name,price FROM dbo.product WHERE status=N'在售' AND price>=29 ORDER BY price DESC, product_code;
GO

-- Q02：统计2026年9月21日当天已完成的订单数和实收金额合计。
SELECT COUNT(*) AS order_count, SUM(amount) AS total_amount FROM dbo.orders WHERE status=N'已完成' AND order_time>=N'2026-09-21' AND order_time<N'2026-09-22';
GO

-- Q03：查询订单号20260921002包含的商品名称、购买数量、单价和明细金额。
SELECT o.order_no,p.product_name,oi.quantity,oi.unit_price,oi.quantity*oi.unit_price AS line_amount FROM dbo.orders o JOIN dbo.order_item oi ON oi.order_id=o.order_id JOIN dbo.product p ON p.product_id=oi.product_id WHERE o.order_no=N'20260921002' ORDER BY oi.order_item_id;
GO

-- Q04：查询订单号20260921002对应的会员姓名和当前积分；如果不是会员则显示空会员信息。
SELECT o.order_no,m.member_name,m.points FROM dbo.orders o LEFT JOIN dbo.member m ON m.member_id=o.member_id WHERE o.order_no=N'20260921002';
GO

-- Q05：统计2026年9月已完成订单中，各商品分类的销售数量和销售金额，按销售金额从高到低排序。
SELECT c.category_name,SUM(oi.quantity) AS qty,CAST(SUM(oi.quantity*oi.unit_price) AS DECIMAL(10,2)) AS amount FROM dbo.orders o JOIN dbo.order_item oi ON oi.order_id=o.order_id JOIN dbo.product p ON p.product_id=oi.product_id JOIN dbo.category c ON c.category_id=p.category_id WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-01' AND o.order_time<N'2026-10-01' GROUP BY c.category_name ORDER BY amount DESC;
GO

-- Q06：找出2026年9月已完成订单中销量最高的5个商品，显示商品编码、名称和销售数量。
SELECT TOP 5 p.product_code,p.product_name,SUM(oi.quantity) AS qty FROM dbo.orders o JOIN dbo.order_item oi ON oi.order_id=o.order_id JOIN dbo.product p ON p.product_id=oi.product_id WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-01' AND o.order_time<N'2026-10-01' GROUP BY p.product_code,p.product_name ORDER BY qty DESC,p.product_code;
GO

-- Q07：分别统计已完成订单中到店和外卖的订单数及实收金额合计。
SELECT o.source,COUNT(*) AS order_count,CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM dbo.orders o WHERE o.status=N'已完成' GROUP BY o.source ORDER BY total_amount DESC;
GO

-- Q08：列出已完成订单中实收金额最高的5笔订单，显示订单号、实收金额、会员姓名和下单时间。
SELECT TOP 5 o.order_no,o.amount,m.member_name,o.order_time FROM dbo.orders o LEFT JOIN dbo.member m ON m.member_id=o.member_id WHERE o.status=N'已完成' ORDER BY o.amount DESC,o.order_no;
GO

-- Q09：按天统计2026年9月7日至2026年9月13日已完成订单的订单数和实收金额。
SELECT CAST(o.order_time AS date) AS order_date,COUNT(*) AS order_count,CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM dbo.orders o WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-07' AND o.order_time<N'2026-09-14' GROUP BY CAST(o.order_time AS date) ORDER BY order_date;
GO

-- Q10：找出从未产生过已完成订单的会员，显示会员编号和姓名。
SELECT m.member_id,m.member_name FROM dbo.member m WHERE NOT EXISTS (SELECT 1 FROM dbo.orders o WHERE o.member_id=m.member_id AND o.status=N'已完成') ORDER BY m.member_id;
GO

-- Q11：列出当前库存低于安全库存的原料编码、名称、当前库存和安全库存。
SELECT m.material_code,m.material_name,i.quantity,i.safety_stock FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id WHERE i.quantity<i.safety_stock ORDER BY m.material_code;
GO

-- Q12：查询2026年9月22日前到期且仍有剩余的原料批次，显示原料编码、名称、批次号、剩余量和到期时间。
SELECT m.material_code,m.material_name,b.batch_no,b.remaining_quantity,b.expire_time FROM dbo.material_batch b JOIN dbo.material m ON m.material_id=b.material_id WHERE b.remaining_quantity>0 AND b.expire_time<N'2026-09-22' ORDER BY b.expire_time,b.batch_no;
GO

-- Q13：分别计算已完成订单中到店和外卖的平均实收金额，并保留两位小数。
SELECT o.source,COUNT(*) AS order_count,CAST(AVG(o.amount) AS DECIMAL(10,2)) AS avg_amount FROM dbo.orders o WHERE o.status=N'已完成' GROUP BY o.source ORDER BY o.source;
GO

-- Q14：找出已完成订单数不少于3单的会员，显示会员编号、姓名、订单数和消费总额，按消费总额从高到低排序。
SELECT m.member_id,m.member_name,COUNT(*) AS order_count,CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM dbo.member m JOIN dbo.orders o ON o.member_id=m.member_id WHERE o.status=N'已完成' GROUP BY m.member_id,m.member_name HAVING COUNT(*)>=3 ORDER BY total_amount DESC;
GO

-- Q15：列出每个分类及其父分类名称、直接商品数量，根分类的父分类显示为“(根分类)”。
SELECT c.category_name,ISNULL(pc.category_name,N'(根分类)') AS parent_name,COUNT(p.product_id) AS product_count FROM dbo.category c LEFT JOIN dbo.category pc ON pc.category_id=c.parent_id LEFT JOIN dbo.product p ON p.category_id=c.category_id GROUP BY c.category_id,c.category_name,pc.category_name ORDER BY c.category_id;
GO
