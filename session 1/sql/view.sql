/* ============================================================
   第四周 · 视图脚本 view.sql：统计视图与验证查询
   ------------------------------------------------------------
   负责人 ：组员二
   数据库 ：HeyTeaStoreDB
   执行顺序：01 → 02 → 03 → 04 → 05 → 06 → 07 → 08 → 【view.sql】
   依赖    ：需先执行 01~08（建表 + 样例数据）。本文件只创建
             视图，不改任何表数据；与 query.sql、constraint.sql
             相互独立。
   ------------------------------------------------------------
   【统计口径】与 query.sql 一致：销量、销售额、会员消费均以
     「有效订单」（status <> N'已取消'）为口径。
   【幂等写法】全部用 CREATE OR ALTER VIEW，重复执行不报错；
     修改视图定义后重跑本文件即可覆盖旧定义。
   ============================================================ */

USE HeyTeaStoreDB;
GO


/* ------------------------------------------------------------
   1. 订单详情视图 v_order_detail
   订单 × 明细 × 商品 × 分类，LEFT JOIN 会员（非会员单显示「非会员」）。
   对账、报表、演示时反复使用的基础视图。
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.v_order_detail AS
SELECT o.order_id, o.order_no, o.order_time, o.source,
       o.platform, o.status, o.payment_method, o.amount,
       ISNULL(m.member_name, N'非会员') AS member_name,
       i.order_item_id, p.product_code, p.product_name,
       c.category_name, i.quantity, i.unit_price,
       i.quantity * i.unit_price AS line_total,
       i.customization
FROM dbo.orders o
JOIN dbo.order_item i ON i.order_id   = o.order_id
JOIN dbo.product    p ON p.product_id = i.product_id
JOIN dbo.category   c ON c.category_id = p.category_id
LEFT JOIN dbo.member m ON m.member_id = o.member_id;
GO

-- 验证 1：全表行数 = 42 单的 71 条明细
-- 期望：71
SELECT COUNT(*) AS 明细行数 FROM dbo.v_order_detail;
GO

-- 验证 2：取外卖单（订单 2）看连接是否带对平台与会员
-- 期望：2 行 —— 李四 / 美团 / 多肉葡萄 32.00 + 多肉芒芒甘露 32.00
SELECT order_no, member_name, platform,
       product_name, quantity, line_total
FROM dbo.v_order_detail
WHERE order_id = 2;
GO


/* ------------------------------------------------------------
   2. 商品销售统计视图 v_product_sales
   销量 / 销售额按商品汇总，带分类与上下架状态。
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.v_product_sales AS
SELECT p.product_code, p.product_name, c.category_name,
       p.status, p.price AS 基准价,
       SUM(i.quantity) AS 销量,
       SUM(i.quantity * i.unit_price) AS 销售额
FROM dbo.product p
JOIN dbo.order_item i ON i.product_id = p.product_id
JOIN dbo.orders o     ON o.order_id   = i.order_id
JOIN dbo.category c   ON c.category_id = p.category_id
WHERE o.status <> N'已取消'
GROUP BY p.product_code, p.product_name, c.category_name,
         p.status, p.price;
GO

-- 验证 1：11 个商品全部有销量 → 11 行
-- 期望：11 行；销量冠军芝芝绿妍 14 杯 372.00（有效口径，不含取消单）；
--       已下架的芝芝莓莓桃（P011）有 5 杯 163.00 历史销量，
--       状态列显示「下架」—— 下架商品也有历史销量，这正是
--       统计视图要带出 status 列的原因。
SELECT * FROM dbo.v_product_sales ORDER BY 销量 DESC;
GO


/* ------------------------------------------------------------
   3. 库存状态视图 v_inventory_status
   库存量、安全库存、缺口、预警标志、批次剩余合计、存放位置。
   注意 LEFT JOIN 批次表：18 种原料只有 7 种启用批次管理，
   INNER JOIN 会把另外 11 种整行丢掉（对照 query.sql §4.2）。
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.v_inventory_status AS
SELECT m.material_code, m.material_name, m.unit,
       inv.quantity AS 当前库存,
       inv.safety_stock AS 安全库存,
       inv.safety_stock - inv.quantity AS 缺口,
       CASE WHEN inv.quantity < inv.safety_stock
            THEN N'预警' ELSE N'正常' END AS 库存状态,
       ISNULL(SUM(b.remaining_quantity), 0) AS 批次剩余合计,
       inv.storage_location AS 存放位置
FROM dbo.inventory inv
JOIN dbo.material m ON m.material_id = inv.material_id
LEFT JOIN dbo.material_batch b ON b.material_id = inv.material_id
GROUP BY m.material_code, m.material_name, m.unit,
         inv.quantity, inv.safety_stock, inv.storage_location;
GO

-- 验证 1：18 种原料全部在列；按缺口降序，第一行应是预警的芝士奶盖粉
-- 期望：18 行；首行芝士奶盖粉（缺口 240.00，状态「预警」）
SELECT * FROM dbo.v_inventory_status ORDER BY 缺口 DESC;
GO

-- 验证 2：只查预警行 —— 只有 1 行
-- 期望：1 行 —— 芝士奶盖粉，缺口 240.00
SELECT * FROM dbo.v_inventory_status WHERE 库存状态 = N'预警';
GO


/* ------------------------------------------------------------
   4. 会员消费统计视图 v_member_consumption
   ------------------------------------------------------------
   【LEFT JOIN 的坑】排除取消订单的条件必须写在 ON 里而不是
   WHERE 里：写 WHERE 会把从未下单的会员也滤掉 —— 无订单时
   o.order_id 为 NULL，NULL <> N'已取消' 的结果是 UNKNOWN，
   该行就被 WHERE 丢弃了。这是 LEFT JOIN 最常见的错误写法，
   也是「AI 生成的查询语法正确但业务含义错误」的典型例子。
   ------------------------------------------------------------ */
CREATE OR ALTER VIEW dbo.v_member_consumption AS
SELECT m.member_id, m.member_name, m.phone, m.register_time,
       COUNT(o.order_id) AS 有效单数,
       ISNULL(SUM(o.amount), 0) AS 消费金额
FROM dbo.member m
LEFT JOIN dbo.orders o
       ON o.member_id = m.member_id AND o.status <> N'已取消'
GROUP BY m.member_id, m.member_name, m.phone, m.register_time;
GO

-- 验证：10 名会员全部在列 —— 孙七 6 单 440.00 居首，
--       刘二（注册后从未下单）0 单 0.00 保留在名单里
SELECT * FROM dbo.v_member_consumption ORDER BY 消费金额 DESC;
GO


/* ------------------------------------------------------------
   5. 自检：四个视图是否都已建好
   ------------------------------------------------------------ */
SELECT name AS 视图名
FROM sys.views
WHERE name IN ('v_order_detail', 'v_product_sales',
               'v_inventory_status', 'v_member_consumption')
ORDER BY name;
-- 期望：4 行
GO
