/* ============================================================
   第四周 · 查询脚本 query.sql：多表连接、统计与子查询
   ------------------------------------------------------------
   负责人 ：组员二
   数据库 ：HeyTeaStoreDB
   执行顺序：01 → 02 → 03 → 04 → 05 → 06 → 07 → 08 → 【query.sql】
   依赖    ：需先执行 01~08（建表 + 样例数据）。本文件只读，
             与 constraint.sql、view.sql 相互独立。
   ------------------------------------------------------------
   【统计口径说明】（写报告和演示时统一用这套口径）
     有效订单 = status <> N'已取消' 的订单。
     样例数据 42 单中有 5 单已取消（订单 4/8/21/32/36）：
     取消的订单已退款、商品没有真正卖出，所以销量、销售额、
     会员消费等统计一律以「有效订单」为口径；
     第 5 节专门演示取消单对口径的影响有多大。
   ------------------------------------------------------------
   【销售额为什么不能用 product.price 算】
     order_item.unit_price 是下单时的单价快照：
       基准价 + 杯型加价（大杯 +2~+4）+ 加料加价（+3~+6）。
     用 product.price 乘数量会把大杯、加料的钱算丢，
     属于「语法正确但业务含义错误」。本文件销售额一律用
     SUM(i.quantity * i.unit_price)。
   ============================================================ */

USE HeyTeaStoreDB;
GO


/* ============================================================
   第 1 节 · 多表连接查询
   回答「一笔订单里卖了什么、卖给谁」这类明细级问题
   ============================================================ */

-- 1.1 订单详情：订单 × 明细 × 商品（三表 INNER JOIN）
-- 业务问题：每一单的每一杯是什么商品、单价多少、怎么定制的？
-- 连接条件：order_item.order_id → orders，order_item.product_id → product
-- 期望：71 行（42 单共 71 条明细），首行是订单 1 的芝芝莓莓 32.00
SELECT o.order_no, o.order_time, o.source, o.status,
       p.product_name, i.quantity, i.unit_price,
       i.quantity * i.unit_price AS 小计, i.customization
FROM dbo.orders o
JOIN dbo.order_item i ON i.order_id   = o.order_id
JOIN dbo.product    p ON p.product_id = i.product_id
ORDER BY o.order_id, i.order_item_id;
GO

-- 1.2 订单带会员名（orders LEFT JOIN member）
-- 业务问题：每单是哪个会员下的？
-- 连接选择：必须 LEFT JOIN —— 42 单里有 14 单是非会员单
--   （member_id 为空），INNER JOIN 会把这些单整行丢掉，
--   订单信息就残缺了。非会员单用 ISNULL 显示为「非会员」。
-- 期望：42 行；订单 4（顾客等待过久取消）会员名显示「非会员」
SELECT o.order_no, o.source, o.status, o.amount,
       ISNULL(m.member_name, N'非会员') AS 会员名
FROM dbo.orders o
LEFT JOIN dbo.member m ON m.member_id = o.member_id
ORDER BY o.order_id;
GO

-- 1.3 外卖订单专项：平台、平台订单号、配送状态
-- 业务问题：对接外卖平台时，哪些单来自美团、哪些来自饿了么、送没送到？
-- 连接选择：单表过滤即可，不涉及连接差异。
-- 期望：10 行（美团 5 / 饿了么 5）；pickup_no 全部为空
--       （取餐号只属于到店单，CK_orders_source_pickup 约束保证）
SELECT o.order_no, o.platform, o.platform_order_no, o.delivery_status,
       o.pickup_no, o.status, o.amount
FROM dbo.orders o
WHERE o.source = N'外卖'
ORDER BY o.order_no;
GO


/* ============================================================
   第 2 节 · 统计查询（聚合 + GROUP BY + HAVING）
   统计口径：一律排除已取消订单（WHERE o.status <> N'已取消'）
   ============================================================ */

-- 2.1 商品销量与销售额排行（四表连接 + GROUP BY）
-- 业务问题：哪个商品卖得最好？下架商品还有没有历史销量？
-- 统计口径：有效订单；销量 = SUM(quantity)，
--           销售额 = SUM(quantity × unit_price)（单价快照，见文件头）
-- 连接选择：product INNER JOIN order_item —— 只统计有销量的商品。
--   刻意带出 product.status：P011 芝芝莓莓桃 9/21 已下架，
--   但 9/7—9/9 有 5 杯历史销量，统计结果里应有它一行 ——
--   下架 ≠ 没有历史销量，这正是要顺带看 status 的原因。
-- 期望：11 行（11 个商品全部有销量）；
--       销量第一芝芝绿妍 14 杯 372.00；销量最低是 P008 茉莉初雪 3 杯 56.00；
--       已下架的芝芝莓莓桃（P011）有 5 杯 163.00 历史销量，同样在结果里
SELECT p.product_code, p.product_name, c.category_name, p.status,
       SUM(i.quantity) AS 销量,
       SUM(i.quantity * i.unit_price) AS 销售额
FROM dbo.product p
JOIN dbo.order_item i ON i.product_id = p.product_id
JOIN dbo.orders o     ON o.order_id   = i.order_id
JOIN dbo.category c   ON c.category_id = p.category_id
WHERE o.status <> N'已取消'
GROUP BY p.product_code, p.product_name, c.category_name, p.status
ORDER BY 销量 DESC, 销售额 DESC;
GO

-- 2.2 每日营业额趋势（GROUP BY 日期）
-- 业务问题：三个自然周里每天营业额走势如何？
-- 期望：20 行 —— 9/7—9/27 共 21 天，其中 9/24 当天只有一张
--       已取消订单（订单 36），有效口径下当天为 0，不出现在结果里；
--       这正是「排除取消单」的口径在日期粒度上的体现
SELECT CONVERT(varchar(10), o.order_time, 120) AS 日期,
       COUNT(*) AS 单数,
       SUM(o.amount) AS 营业额
FROM dbo.orders o
WHERE o.status <> N'已取消'
GROUP BY CONVERT(varchar(10), o.order_time, 120)
ORDER BY 日期;
GO

-- 2.3 分来源统计（GROUP BY source）
-- 业务问题：到店和外卖两条渠道各贡献多少营业额？
-- 期望：2 行 —— 到店 27 单 1817.00 / 外卖 10 单 615.00
SELECT o.source AS 订单来源,
       COUNT(*) AS 单数,
       SUM(o.amount) AS 营业额
FROM dbo.orders o
WHERE o.status <> N'已取消'
GROUP BY o.source
ORDER BY 单数 DESC;
GO

-- 2.4 会员消费排行（member LEFT JOIN orders + ISNULL）
-- 业务问题：哪位会员最常来、消费最多？
-- 连接选择：LEFT JOIN 以 member 为主表 —— 10 号刘二注册后从未
--   下单，也要出现在名单里（0 单 0 元）；INNER JOIN 会把他整行
--   丢掉（见 4.1 的对照）。
-- 注意 ①：COUNT(o.order_id) 数的是订单行，不能写 COUNT(*) ——
--   LEFT JOIN 后无订单的会员也占 1 行，COUNT(*) 会把 0 数成 1。
-- 注意 ②：排除取消的条件写在 ON 里而不是 WHERE 里 —— 写 WHERE
--   会把无订单会员的 NULL 行也滤掉（NULL 比较结果是 UNKNOWN）。
-- 期望：10 行；孙七 6 单 440.00 居首，刘二 0 单 0.00 垫底
SELECT m.member_name, m.phone,
       COUNT(o.order_id) AS 有效单数,
       ISNULL(SUM(o.amount), 0) AS 消费金额
FROM dbo.member m
LEFT JOIN dbo.orders o
       ON o.member_id = m.member_id AND o.status <> N'已取消'
GROUP BY m.member_id, m.member_name, m.phone
ORDER BY 消费金额 DESC;
GO

-- 2.5 复购会员（GROUP BY + HAVING COUNT ≥ 2）
-- 业务问题：回头客有多少？可以针对他们做会员营销。
-- HAVING 是对分组后的聚合结果过滤：只保留有效单数 ≥ 2 的会员。
-- 期望：5 行 —— 孙七 6 / 张三 5 / 李四 4 / 王五 4 / 郑十 2。
--   口径影响名单：吴九 9/13 那单是「重复下单取消」，若统计口径
--   不排除取消单，他 2 单也入围 —— 口径不同，营销名单就不同。
SELECT m.member_name,
       COUNT(o.order_id) AS 有效单数,
       ISNULL(SUM(o.amount), 0) AS 消费金额
FROM dbo.member m
LEFT JOIN dbo.orders o
       ON o.member_id = m.member_id AND o.status <> N'已取消'
GROUP BY m.member_id, m.member_name
HAVING COUNT(o.order_id) >= 2
ORDER BY 有效单数 DESC;
GO

-- 2.6 热门商品（GROUP BY + HAVING 销量 ≥ 10 杯）
-- 业务问题：哪些商品需要重点备货？
-- 期望：4 行 —— 芝芝绿妍 14 / 多肉桃桃 13 / 芝芝莓莓 11 / 多肉葡萄 10
SELECT p.product_name,
       SUM(i.quantity) AS 销量,
       SUM(i.quantity * i.unit_price) AS 销售额
FROM dbo.product p
JOIN dbo.order_item i ON i.product_id = p.product_id
JOIN dbo.orders o     ON o.order_id   = i.order_id
WHERE o.status <> N'已取消'
GROUP BY p.product_name
HAVING SUM(i.quantity) >= 10
ORDER BY 销量 DESC;
GO

-- 2.7 损耗统计（loss_record × material，GROUP BY loss_type）
-- 业务问题：损耗主要来自哪里 —— 过期还是操作失误？
-- 期望：4 行 —— 过期 4 次 508.00 / 制作损耗 2 次 132.00 /
--       破损 1 次 72.00 / 盘点差异 1 次 18.00，合计 730.00
SELECT l.loss_type AS 损耗类型,
       COUNT(*) AS 次数,
       SUM(l.loss_amount) AS 损耗金额
FROM dbo.loss_record l
GROUP BY l.loss_type
ORDER BY 损耗金额 DESC;
GO

-- 2.8 库存预警 + 待审核补货申请（连接 + 相关子查询）
-- 业务问题：哪些原料低于安全库存？补货申请走到哪一步了？
-- 期望：1 行 —— 芝士奶盖粉，缺口 240.00，待审核申请 2 张
--       （申请 2 与申请 8，正是库存预警触发的补货单）
SELECT m.material_code, m.material_name,
       inv.quantity AS 当前库存,
       inv.safety_stock AS 安全库存,
       inv.safety_stock - inv.quantity AS 缺口,
       (SELECT COUNT(*)
        FROM dbo.restock_request r
        WHERE r.material_id = m.material_id
          AND r.status = N'待审核') AS 待审核申请数
FROM dbo.inventory inv
JOIN dbo.material m ON m.material_id = inv.material_id
WHERE inv.quantity < inv.safety_stock;
GO


/* ============================================================
   第 3 节 · 子查询
   ============================================================ */

-- 3.1 消费超过全体会员平均水平的会员（标量子查询）
-- 业务问题：找出高价值会员。
-- 子查询：平均消费 = 会员有效订单总额 ÷ 会员总数（含 0 单会员）
--         = 1526.00 ÷ 10 = 152.60
-- 注意：分子必须加 o2.member_id IS NOT NULL —— 不加的话会
--   把 14 单非会员订单（906.00）也算进「会员平均消费」，
--   阈值变成 2432 ÷ 10 = 243.20，郑十（207.00）会被错误排除。
--   这是「语法正确但业务含义错误」的典型例子。
-- 期望：4 行 —— 孙七 440.00 / 张三 270.00 / 李四 261.00 / 郑十 207.00
--       （王五 133.00 低于平均，不入选）
SELECT m.member_name,
       ISNULL(SUM(o.amount), 0) AS 消费金额
FROM dbo.member m
LEFT JOIN dbo.orders o
       ON o.member_id = m.member_id AND o.status <> N'已取消'
GROUP BY m.member_id, m.member_name
HAVING ISNULL(SUM(o.amount), 0) > (
    SELECT ISNULL(SUM(o2.amount), 0) / (SELECT COUNT(*) FROM dbo.member)
    FROM dbo.orders o2
    WHERE o2.status <> N'已取消'
      AND o2.member_id IS NOT NULL      -- 只算会员订单，非会员单不计入分子
)
ORDER BY 消费金额 DESC;
GO

-- 3.2 金额超过平均订单金额的订单（标量子查询）
-- 业务问题：哪些是大单？
-- 平均有效订单金额 = 2432.00 ÷ 37 = 65.73
-- 期望：15 单，金额从 151.00（订单 41）到 66.00（订单 12）
SELECT o.order_no, o.amount,
       ISNULL(m.member_name, N'非会员') AS 会员名
FROM dbo.orders o
LEFT JOIN dbo.member m ON m.member_id = o.member_id
WHERE o.status <> N'已取消'
  AND o.amount > (SELECT AVG(amount)
                  FROM dbo.orders
                  WHERE status <> N'已取消')
ORDER BY o.amount DESC;
GO

-- 3.3 从未下单的会员（NOT EXISTS 相关子查询）
-- 业务问题：注册了但从没消费过的会员 —— 可以用注册欢迎券激活。
-- 写法对照：与 2.4 的 LEFT JOIN + 过滤是两种等价写法，
--   NOT EXISTS 语义更直白：「不存在属于他的有效订单」。
-- 期望：1 行 —— 刘二（9/26 注册后未下过单）
SELECT m.member_name, m.phone, m.register_time
FROM dbo.member m
WHERE NOT EXISTS (
    SELECT 1 FROM dbo.orders o
    WHERE o.member_id = m.member_id
      AND o.status <> N'已取消'
);
GO


/* ============================================================
   第 4 节 · INNER JOIN 与 LEFT JOIN 的结果差异对照
   教师提示：选择连接方式时要结合业务问题解释。
   同一问题两种连接，结果行数不同 —— 差异就是业务含义。
   ============================================================ */

-- 4.1 对照一：会员消费统计
-- 业务问题：每个会员的消费情况。
-- INNER JOIN 版：member 与 orders 两边都匹配才保留 ——
--   刘二没下过单，不匹配，整行消失 → 9 行。
-- 期望：9 行，名单里没有刘二
SELECT m.member_name,
       COUNT(o.order_id) AS 有效单数,
       SUM(o.amount) AS 消费金额
FROM dbo.member m
JOIN dbo.orders o
  ON o.member_id = m.member_id AND o.status <> N'已取消'
GROUP BY m.member_id, m.member_name
ORDER BY 消费金额 DESC;
GO

-- LEFT JOIN 版：以 member 为主表，右表无匹配行补 NULL ——
--   刘二保留，COUNT(o.order_id) = 0、SUM 为 NULL 用 ISNULL 归 0。
-- 期望：10 行，刘二 0 单 0.00 在名单里（即 2.4）
-- 业务结论：「统计全体会员」用 LEFT JOIN，「统计下过单的会员」
--   用 INNER JOIN —— 两种连接回答的是两个不同的业务问题。
SELECT m.member_name,
       COUNT(o.order_id) AS 有效单数,
       ISNULL(SUM(o.amount), 0) AS 消费金额
FROM dbo.member m
LEFT JOIN dbo.orders o
       ON o.member_id = m.member_id AND o.status <> N'已取消'
GROUP BY m.member_id, m.member_name
ORDER BY 消费金额 DESC;
GO

-- 4.2 对照二：原料库存与批次
-- 业务问题：每种原料的批次剩余合计。
-- INNER JOIN 版：18 种原料只有 7 种启用批次管理 →
--   其余 11 种整行消失，盘点报表漏掉一大半原料。
-- 期望：7 行
SELECT m.material_name,
       SUM(b.remaining_quantity) AS 批次剩余合计
FROM dbo.inventory inv
JOIN dbo.material m ON m.material_id = inv.material_id
JOIN dbo.material_batch b ON b.material_id = inv.material_id
GROUP BY m.material_name
ORDER BY m.material_name;
GO

-- LEFT JOIN 版：无批次的原料 SUM 结果为 NULL，ISNULL 归 0，
--   全部 18 种原料都保留。
-- 期望：18 行，其中 11 行批次剩余合计为 0
-- 业务结论：做「库存状态总览」必须 LEFT JOIN ——
--   连接方式选错 = 结果漏数据，且查询本身不会报错。
SELECT m.material_name,
       ISNULL(SUM(b.remaining_quantity), 0) AS 批次剩余合计
FROM dbo.inventory inv
JOIN dbo.material m ON m.material_id = inv.material_id
LEFT JOIN dbo.material_batch b ON b.material_id = inv.material_id
GROUP BY m.material_name
ORDER BY m.material_name;
GO


/* ============================================================
   第 5 节 · 统计口径演示：取消单与单价快照
   ============================================================ */

-- 5.1 单价快照：unit_price 与 product.price 不一致的明细
-- 业务问题：为什么同一商品每杯价格不一样？
--   —— 大杯加价（+2~+4）与加料加价（+3~+6）记在快照价里。
-- 这条查询证明「销售额必须用 unit_price」：下面每一行
--   快照价 ≠ 基准价，若用 product.price 算销售额都会算错。
-- 期望：33 行（71 条明细中 33 条加过价），差价 2~7 元
SELECT o.order_no, p.product_name,
       p.price AS 基准价, i.unit_price AS 快照价,
       i.unit_price - p.price AS 差价,
       i.customization
FROM dbo.orders o
JOIN dbo.order_item i ON i.order_id = o.order_id
JOIN dbo.product    p ON p.product_id = i.product_id
WHERE i.unit_price <> p.price
ORDER BY 差价 DESC, o.order_id;
GO

-- 5.2 取消订单的明细：两种口径的差就是这些行
-- 业务问题：统计销量时如果不排除取消单，会多算多少？
-- 期望：7 行（5 张取消单共 7 条明细，订单 36 一单就有 3 条），
--       合计 9 杯 251.00。
--   对照第 2.1 节：全口径总销量 92 杯 / 有效口径 83 杯，
--   差的 9 杯 251.00 正是这里的取消单明细。
SELECT o.order_no, o.status, o.cancel_reason,
       p.product_name, i.quantity, i.unit_price,
       i.quantity * i.unit_price AS 小计
FROM dbo.orders o
JOIN dbo.order_item i ON i.order_id = o.order_id
JOIN dbo.product    p ON p.product_id = i.product_id
WHERE o.status = N'已取消'
ORDER BY o.order_id;
GO
