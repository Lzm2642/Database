# Week14 自然语言问题预期核对

> 数据库：`HeyTeaStoreDB`；以下核对 SQL 已在本机 SQL Server 2022 Express 实际执行。

## Q01 列出所有在售商品中价格不低于29元的商品编码、名称和价格，按价格从高到低排序。

- 难度：简单
- 覆盖：单表筛选、排序
- 业务含义：用于筛选高价位在售商品，排除已下架商品。
- 预期核对：核对返回 3 行：P001/P003 为 32.00，P002 为 29.00；P011 已下架不应出现。

```sql
SELECT product_code,product_name,price FROM dbo.product WHERE status=N'在售' AND price>=29 ORDER BY price DESC, product_code;
```

## Q02 统计2026年9月21日当天已完成的订单数和实收金额合计。

- 难度：简单
- 覆盖：单表筛选、日期范围、聚合
- 业务含义：查看单日有效营业单量和实收，排除已取消订单。
- 预期核对：核对返回 1 行：订单数 6，实收合计 242.00。

```sql
SELECT COUNT(*) AS order_count, SUM(amount) AS total_amount FROM dbo.orders WHERE status=N'已完成' AND order_time>=N'2026-09-21' AND order_time<N'2026-09-22';
```

## Q03 查询订单号20260921002包含的商品名称、购买数量、单价和明细金额。

- 难度：中等
- 覆盖：多表连接、明细计算
- 业务含义：核对订单明细与金额构成，确认订单商品和数量。
- 预期核对：核对返回 2 行：多肉葡萄和多肉芒芒甘露各 1 件，单价 32.00，明细金额各 32.00。

```sql
SELECT o.order_no,p.product_name,oi.quantity,oi.unit_price,oi.quantity*oi.unit_price AS line_amount FROM dbo.orders o JOIN dbo.order_item oi ON oi.order_id=o.order_id JOIN dbo.product p ON p.product_id=oi.product_id WHERE o.order_no=N'20260921002' ORDER BY oi.order_item_id;
```

## Q04 查询订单号20260921002对应的会员姓名和当前积分；如果不是会员则显示空会员信息。

- 难度：简单
- 覆盖：多表连接、LEFT JOIN
- 业务含义：检查订单与会员的关联，保留非会员订单。
- 预期核对：核对返回 1 行：会员姓名为李四，积分为 580。

```sql
SELECT o.order_no,m.member_name,m.points FROM dbo.orders o LEFT JOIN dbo.member m ON m.member_id=o.member_id WHERE o.order_no=N'20260921002';
```

## Q05 统计2026年9月已完成订单中，各商品分类的销售数量和销售金额，按销售金额从高到低排序。

- 难度：中等
- 覆盖：多表连接、分组统计、日期范围
- 业务含义：分析各分类的销售贡献，金额按明细数量乘下单单价计算。
- 预期核对：核对返回 5 行：水果茶 44 件/1390.00，芝士茶 20/535.00，抹茶 6/184.00，奶茶 5/116.00，纯茶 3/56.00。

```sql
SELECT c.category_name,SUM(oi.quantity) AS qty,CAST(SUM(oi.quantity*oi.unit_price) AS DECIMAL(10,2)) AS amount FROM dbo.orders o JOIN dbo.order_item oi ON oi.order_id=o.order_id JOIN dbo.product p ON p.product_id=oi.product_id JOIN dbo.category c ON c.category_id=p.category_id WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-01' AND o.order_time<N'2026-10-01' GROUP BY c.category_name ORDER BY amount DESC;
```

## Q06 找出2026年9月已完成订单中销量最高的5个商品，显示商品编码、名称和销售数量。

- 难度：中等
- 覆盖：分组统计、Top N、排序
- 业务含义：识别本月畅销商品，作为备货和推荐依据。
- 预期核对：核对返回 5 行：P004 13 件、P001 11、P005 11、P002 10、P010 6；数量并列按商品编码排序。

```sql
SELECT TOP 5 p.product_code,p.product_name,SUM(oi.quantity) AS qty FROM dbo.orders o JOIN dbo.order_item oi ON oi.order_id=o.order_id JOIN dbo.product p ON p.product_id=oi.product_id WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-01' AND o.order_time<N'2026-10-01' GROUP BY p.product_code,p.product_name ORDER BY qty DESC,p.product_code;
```

## Q07 分别统计已完成订单中到店和外卖的订单数及实收金额合计。

- 难度：中等
- 覆盖：分组统计、聚合
- 业务含义：比较到店和外卖渠道的经营规模。
- 预期核对：核对返回 2 行：到店 26 单/1666.00，外卖 10 单/615.00。

```sql
SELECT o.source,COUNT(*) AS order_count,CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM dbo.orders o WHERE o.status=N'已完成' GROUP BY o.source ORDER BY total_amount DESC;
```

## Q08 列出已完成订单中实收金额最高的5笔订单，显示订单号、实收金额、会员姓名和下单时间。

- 难度：中等
- 覆盖：多表连接、Top N、排序
- 业务含义：查看高客单价订单，会员为空时保留订单。
- 预期核对：核对返回 5 行，金额依次为 149.00、134.00、122.00、121.00、105.00。

```sql
SELECT TOP 5 o.order_no,o.amount,m.member_name,o.order_time FROM dbo.orders o LEFT JOIN dbo.member m ON m.member_id=o.member_id WHERE o.status=N'已完成' ORDER BY o.amount DESC,o.order_no;
```

## Q09 按天统计2026年9月7日至2026年9月13日已完成订单的订单数和实收金额。

- 难度：中等
- 覆盖：日期范围、分组统计、日期函数
- 业务含义：观察一周内每天的有效营业趋势。
- 预期核对：核对返回 7 行；首日 2026-09-07 为 1 单/29.00，2026-09-12 为 3 单/255.00，末日 2026-09-13 为 2 单/137.00。

```sql
SELECT CAST(o.order_time AS date) AS order_date,COUNT(*) AS order_count,CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM dbo.orders o WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-07' AND o.order_time<N'2026-09-14' GROUP BY CAST(o.order_time AS date) ORDER BY order_date;
```

## Q10 找出从未产生过已完成订单的会员，显示会员编号和姓名。

- 难度：中等
- 覆盖：子查询、NOT EXISTS、反连接
- 业务含义：识别尚未形成有效消费的会员，便于运营跟进。
- 预期核对：核对返回 1 行：会员编号 10，姓名刘二。

```sql
SELECT m.member_id,m.member_name FROM dbo.member m WHERE NOT EXISTS (SELECT 1 FROM dbo.orders o WHERE o.member_id=m.member_id AND o.status=N'已完成') ORDER BY m.member_id;
```

## Q11 列出当前库存低于安全库存的原料编码、名称、当前库存和安全库存。

- 难度：中等
- 覆盖：多表连接、筛选
- 业务含义：发现需要补货的原料，库存不足会影响制作。
- 预期核对：核对返回 1 行：M007 芝士奶盖粉，当前 260.00，安全库存 500.00。

```sql
SELECT m.material_code,m.material_name,i.quantity,i.safety_stock FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id WHERE i.quantity<i.safety_stock ORDER BY m.material_code;
```

## Q12 查询2026年9月22日前到期且仍有剩余的原料批次，显示原料编码、名称、批次号、剩余量和到期时间。

- 难度：中等
- 覆盖：多表连接、日期范围、筛选
- 业务含义：发现临期批次，优先使用或安排报损。
- 预期核对：核对返回 6 行，包括 M006/B20260907006、M013/B20260909013、M016/B20260921016B、M008/B20260921008、M007/B20260910007、M009/B20260919009。

```sql
SELECT m.material_code,m.material_name,b.batch_no,b.remaining_quantity,b.expire_time FROM dbo.material_batch b JOIN dbo.material m ON m.material_id=b.material_id WHERE b.remaining_quantity>0 AND b.expire_time<N'2026-09-22' ORDER BY b.expire_time,b.batch_no;
```

## Q13 分别计算已完成订单中到店和外卖的平均实收金额，并保留两位小数。

- 难度：中等
- 覆盖：分组统计、AVG、类型转换
- 业务含义：比较不同渠道的客单价水平。
- 预期核对：核对返回 2 行：到店平均 64.08，外卖平均 61.50。

```sql
SELECT o.source,COUNT(*) AS order_count,CAST(AVG(o.amount) AS DECIMAL(10,2)) AS avg_amount FROM dbo.orders o WHERE o.status=N'已完成' GROUP BY o.source ORDER BY o.source;
```

## Q14 找出已完成订单数不少于3单的会员，显示会员编号、姓名、订单数和消费总额，按消费总额从高到低排序。

- 难度：较难
- 覆盖：多表连接、GROUP BY、HAVING、排序
- 业务含义：识别高频高价值会员，用于会员运营。
- 预期核对：核对返回 4 行：孙七 6 单/440.00，张三 5/270.00，李四 4/261.00，王五 4/133.00。

```sql
SELECT m.member_id,m.member_name,COUNT(*) AS order_count,CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM dbo.member m JOIN dbo.orders o ON o.member_id=m.member_id WHERE o.status=N'已完成' GROUP BY m.member_id,m.member_name HAVING COUNT(*)>=3 ORDER BY total_amount DESC;
```

## Q15 列出每个分类及其父分类名称、直接商品数量，根分类的父分类显示为“(根分类)”。

- 难度：较难
- 覆盖：自连接、LEFT JOIN、分组统计
- 业务含义：展示分类层级和直接挂载商品数量，辅助商品结构维护。
- 预期核对：核对返回 10 行；根分类商品数为芝士茶3、水果茶5、纯茶1、奶茶1、抹茶1；子分类当前直接商品数均为0。

```sql
SELECT c.category_name,ISNULL(pc.category_name,N'(根分类)') AS parent_name,COUNT(p.product_id) AS product_count FROM dbo.category c LEFT JOIN dbo.category pc ON pc.category_id=c.parent_id LEFT JOIN dbo.product p ON p.category_id=c.category_id GROUP BY c.category_id,c.category_name,pc.category_name ORDER BY c.category_id;
```
