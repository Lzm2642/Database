/* ============================================================
   第三周 · 验证查询 08
   ------------------------------------------------------------
   负责人：C（汇总三人的验证内容）
   执行顺序：01 → 02 → 03 → 04 → 05 → 06 → 07 → 【08】
   ------------------------------------------------------------
   本文件做四件事：
     第 1 节  数据齐全性 —— 17 张表各有多少行
     第 2 节  外码完整性 —— 有没有"孤儿行"
     第 3 节  业务查询   —— 能不能查出想要的结果
     第 4 节  约束是否在拦 —— 故意插非法数据，看是否被拒绝
     第 5 节  数据自洽校验 —— 金额对不对得上、批次与库存对不对得上

   【怎么用】从上到下依次执行：
     · 第 1、2、3、5 节的查询都要能跑出结果（第 2 节应全是 0）
     · 第 4 节全部是注释，逐条放开跑，**都应该报错**；
       报错才是对的，报错说明约束真的在起作用。
     · 把每一节的执行结果截图 —— 这是"查询结果正确"
       "非法数据被拒绝"这两条展示重点的证据。
   ============================================================ */

USE HeyTeaStoreDB;
GO


/* ------------------------------------------------------------
   【必要设置】筛选唯一索引所在的表（orders、employee）在 INSERT /
   UPDATE / DELETE 时同样要求 QUOTED_IDENTIFIER 为 ON。
   SSMS 默认 ON，sqlcmd 默认 OFF，显式写死保证两种方式都能跑。
   ------------------------------------------------------------ */
SET QUOTED_IDENTIFIER ON;
GO
/* ============================================================
   第 1 节 · 数据齐全性
   ------------------------------------------------------------
   右列的期望值 = 本组自己脚本的实际插入量：
     01/02 提供 category~recipe 与 member/employee，04 提供 orders/order_item，
     05/06 提供 inventory 及库存流水那一批。
   第二周的样例元组只是下限；为了第四周能做销量、销售额、库存趋势这类
   统计查询，本组把订单和库存流水都按维度加了量，所以数字比第二周大。
   只要两边一致，就说明脚本没有静默丢行（比如事务回滚、语句被跳过）。
   ============================================================ */
SELECT 'category'           AS 表名, COUNT(*) AS 行数, 5    AS 第二周样例行数 FROM dbo.category
UNION ALL SELECT 'spec',                COUNT(*),  4   FROM dbo.spec
UNION ALL SELECT 'material',            COUNT(*), 18   FROM dbo.material
UNION ALL SELECT 'product',             COUNT(*), 11   FROM dbo.product
UNION ALL SELECT 'option',              COUNT(*), 16   FROM dbo.[option]
UNION ALL SELECT 'product_spec_price',  COUNT(*),  4   FROM dbo.product_spec_price
UNION ALL SELECT 'recipe',              COUNT(*), 24   FROM dbo.recipe
UNION ALL SELECT 'member',              COUNT(*), 10   FROM dbo.member
UNION ALL SELECT 'employee',            COUNT(*),  5   FROM dbo.employee
UNION ALL SELECT 'orders',              COUNT(*), 42   FROM dbo.orders
UNION ALL SELECT 'order_item',          COUNT(*), 71   FROM dbo.order_item
UNION ALL SELECT 'inventory',           COUNT(*), 18   FROM dbo.inventory
UNION ALL SELECT 'material_batch',      COUNT(*), 12   FROM dbo.material_batch
UNION ALL SELECT 'inventory_log',       COUNT(*), 46   FROM dbo.inventory_log
UNION ALL SELECT 'loss_record',         COUNT(*),  8   FROM dbo.loss_record
UNION ALL SELECT 'restock_request',     COUNT(*),  8   FROM dbo.restock_request
UNION ALL SELECT 'restock_record',      COUNT(*),  5   FROM dbo.restock_record;
GO

/* ============================================================
   第 2 节 · 外码完整性（孤儿检查）
   ------------------------------------------------------------
   每一行问的是：这张子表里，有没有指向"不存在的主表行"的外码值？
   因为建表时都定义了外键，正常情况下**每一行都应该是 0**。
   这张表本身也说明了一件事：外码约束是真的在守着数据关系。
   ============================================================ */
SELECT 'product → category' AS 外码关系, COUNT(*) AS 孤儿行数
  FROM dbo.product x WHERE NOT EXISTS (SELECT 1 FROM dbo.category c WHERE c.category_id = x.category_id)
UNION ALL
SELECT 'option → spec', COUNT(*)
  FROM dbo.[option] x WHERE NOT EXISTS (SELECT 1 FROM dbo.spec s WHERE s.spec_id = x.spec_id)
UNION ALL
SELECT 'product_spec_price → product', COUNT(*)
  FROM dbo.product_spec_price x WHERE NOT EXISTS (SELECT 1 FROM dbo.product p WHERE p.product_id = x.product_id)
UNION ALL
SELECT 'product_spec_price → option', COUNT(*)
  FROM dbo.product_spec_price x WHERE NOT EXISTS (SELECT 1 FROM dbo.[option] o WHERE o.option_id = x.option_id)
UNION ALL
SELECT 'recipe → product', COUNT(*)
  FROM dbo.recipe x WHERE NOT EXISTS (SELECT 1 FROM dbo.product p WHERE p.product_id = x.product_id)
UNION ALL
SELECT 'recipe → material', COUNT(*)
  FROM dbo.recipe x WHERE NOT EXISTS (SELECT 1 FROM dbo.material m WHERE m.material_id = x.material_id)
UNION ALL
SELECT 'inventory → material', COUNT(*)
  FROM dbo.inventory x WHERE NOT EXISTS (SELECT 1 FROM dbo.material m WHERE m.material_id = x.material_id)
UNION ALL
SELECT 'material_batch → material', COUNT(*)
  FROM dbo.material_batch x WHERE NOT EXISTS (SELECT 1 FROM dbo.material m WHERE m.material_id = x.material_id)
UNION ALL
SELECT 'inventory_log → inventory', COUNT(*)
  FROM dbo.inventory_log x WHERE NOT EXISTS (SELECT 1 FROM dbo.inventory v WHERE v.material_id = x.material_id)
UNION ALL
SELECT 'inventory_log → material_batch', COUNT(*)
  FROM dbo.inventory_log x WHERE x.batch_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dbo.material_batch b WHERE b.batch_id = x.batch_id)
UNION ALL
SELECT 'inventory_log → orders', COUNT(*)
  FROM dbo.inventory_log x WHERE x.order_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dbo.orders o WHERE o.order_id = x.order_id)
UNION ALL
SELECT 'inventory_log → employee', COUNT(*)
  FROM dbo.inventory_log x WHERE x.employee_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dbo.employee e WHERE e.employee_id = x.employee_id)
UNION ALL
SELECT 'loss_record → material', COUNT(*)
  FROM dbo.loss_record x WHERE NOT EXISTS (SELECT 1 FROM dbo.material m WHERE m.material_id = x.material_id)
UNION ALL
SELECT 'loss_record → material_batch', COUNT(*)
  FROM dbo.loss_record x WHERE x.batch_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dbo.material_batch b WHERE b.batch_id = x.batch_id)
UNION ALL
SELECT 'loss_record → employee(经办)', COUNT(*)
  FROM dbo.loss_record x WHERE NOT EXISTS (SELECT 1 FROM dbo.employee e WHERE e.employee_id = x.handler_id)
UNION ALL
SELECT 'loss_record → employee(复核)', COUNT(*)
  FROM dbo.loss_record x WHERE x.approver_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dbo.employee e WHERE e.employee_id = x.approver_id)
UNION ALL
SELECT 'orders → member', COUNT(*)
  FROM dbo.orders x WHERE x.member_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dbo.member m WHERE m.member_id = x.member_id)
UNION ALL
SELECT 'order_item → orders', COUNT(*)
  FROM dbo.order_item x WHERE NOT EXISTS (SELECT 1 FROM dbo.orders o WHERE o.order_id = x.order_id)
UNION ALL
SELECT 'order_item → product', COUNT(*)
  FROM dbo.order_item x WHERE NOT EXISTS (SELECT 1 FROM dbo.product p WHERE p.product_id = x.product_id)
UNION ALL
SELECT 'restock_request → material', COUNT(*)
  FROM dbo.restock_request x WHERE NOT EXISTS (SELECT 1 FROM dbo.material m WHERE m.material_id = x.material_id)
UNION ALL
SELECT 'restock_request → employee(申请)', COUNT(*)
  FROM dbo.restock_request x WHERE NOT EXISTS (SELECT 1 FROM dbo.employee e WHERE e.employee_id = x.applicant_id)
UNION ALL
SELECT 'restock_request → employee(复核)', COUNT(*)
  FROM dbo.restock_request x WHERE x.reviewer_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dbo.employee e WHERE e.employee_id = x.reviewer_id)
UNION ALL
SELECT 'restock_record → material', COUNT(*)
  FROM dbo.restock_record x WHERE NOT EXISTS (SELECT 1 FROM dbo.material m WHERE m.material_id = x.material_id)
UNION ALL
SELECT 'restock_record → restock_request', COUNT(*)
  FROM dbo.restock_record x WHERE NOT EXISTS (SELECT 1 FROM dbo.restock_request r WHERE r.request_id = x.request_id)
UNION ALL
SELECT 'restock_record → employee(操作)', COUNT(*)
  FROM dbo.restock_record x WHERE NOT EXISTS (SELECT 1 FROM dbo.employee e WHERE e.employee_id = x.operator_id);
GO

/* ============================================================
   第 3 节 · 业务查询
   ============================================================ */

-- 3.1 各来源有多少单、金额合计 —— 到店 / 外卖 都应该有数据
SELECT source AS 订单来源, COUNT(*) AS 单数, SUM(amount) AS 金额合计
FROM dbo.orders
GROUP BY source
ORDER BY source;
GO

-- 3.2 订单明细带出商品名与定制内容
SELECT o.order_no, o.source, o.status, p.product_name,
       i.quantity, i.unit_price, i.quantity * i.unit_price AS 小计, i.customization
FROM dbo.orders o
JOIN dbo.order_item i ON i.order_id   = o.order_id
JOIN dbo.product    p ON p.product_id = i.product_id
ORDER BY o.order_no, i.order_item_id;
GO

-- 3.3 外卖订单专项：平台、平台订单号、配送状态、取餐号（应为空）
SELECT order_no, platform, platform_order_no, delivery_status, pickup_no, status
FROM dbo.orders
WHERE source = N'外卖'
ORDER BY order_no;
GO

-- 3.4 库存预警：当前库存低于安全库存的原料
--     期望能查出「芝士奶盖粉」（库存 260 < 安全库存 500）
SELECT m.material_code, m.material_name, inv.quantity AS 当前库存,
       inv.safety_stock AS 安全库存, inv.storage_location AS 存放位置
FROM dbo.inventory inv
JOIN dbo.material m ON m.material_id = inv.material_id
WHERE inv.quantity < inv.safety_stock
ORDER BY inv.quantity - inv.safety_stock;
GO

-- 3.5 补货申请全表
--     期望：8 条，三种审核状态都能看到 ——
--       已通过 5 条（申请 1、4、5、6、7，都产生了入库记录）、
--       待审核 2 条（申请 2、8，都是芝士奶盖粉，对应 3.4 的库存预警）、
--       已驳回 1 条（申请 3，对面是"申请没有被批准"的对照）。
SELECT r.request_id, m.material_name, r.quantity AS 申请数量,
       e.employee_name AS 申请人, r.status, r.apply_time
FROM dbo.restock_request r
JOIN dbo.material m ON m.material_id = r.material_id
JOIN dbo.employee e ON e.employee_id = r.applicant_id
ORDER BY r.request_id;
GO

/* ============================================================
   第 4 节 · 约束是否在拦（逐条放开跑，都应该报错）
   ------------------------------------------------------------
   每一条都是"故意写错"，期望数据库把它拒绝掉。
   报错信息里会带出被违反的约束名，截图时把约束名一起截下来。
   ============================================================ */

-- ① 主键唯一：插一个已存在的 category_id
-- SET IDENTITY_INSERT dbo.category ON;
-- INSERT INTO dbo.category (category_id, category_name) VALUES (1, N'测试分类');
-- SET IDENTITY_INSERT dbo.category OFF;
-- 期望：违反 PK_category

-- ② 候选码唯一：插一个已存在的商品编号
-- INSERT INTO dbo.product (product_code, product_name, category_id, price, status)
-- VALUES ('P001', N'测试商品', 1, 10.00, N'在售');
-- 期望：违反 UQ_product_code（或对应唯一索引名）

-- ③ 外码：订单明细引用不存在的商品
-- INSERT INTO dbo.order_item (order_id, product_id, quantity, unit_price)
-- VALUES (1, 999, 1, 20.00);
-- 期望：违反 FK_order_item_product

-- ④ 非空：订单号是 NOT NULL，不给值
-- INSERT INTO dbo.orders (source, pickup_no, amount, status)
-- VALUES (N'到店', 'A998', 20.00, N'排队中');
-- 期望：Cannot insert the value NULL into column 'order_no'

-- ⑤ 检查约束（枚举域）：订单状态写一个域外的值
-- INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
-- VALUES ('TEST9001', N'到店', 'A997', 20.00, N'配送中');
-- 期望：违反 CK_orders_status

-- ⑥ 检查约束（跨字段·渠道）：外卖单没填平台信息
-- INSERT INTO dbo.orders (order_no, source, amount, status, pickup_no)
-- VALUES ('TEST9002', N'外卖', 20.00, N'排队中', NULL);
-- 期望：违反 CK_orders_source_platform

-- ⑦ 检查约束（跨字段·渠道）：外卖单却填了取餐号
-- INSERT INTO dbo.orders (order_no, source, pickup_no, platform, platform_order_no, amount, status)
-- VALUES ('TEST9008', N'外卖', 'A994', N'美团', 'MT-TEST-C', 20.00, N'排队中');
-- 期望：违反 CK_orders_source_pickup

-- ⑧ 检查约束（跨字段·渠道）：到店单却填了配送状态
-- INSERT INTO dbo.orders (order_no, source, pickup_no, delivery_status, amount, status)
-- VALUES ('TEST9009', N'到店', 'A993', N'配送中', 20.00, N'排队中');
-- 期望：违反 CK_orders_source_delivery
--
--   ⑥⑦⑧ 三条规则原本揉在一个 CK_orders_channel 里，报错时只提示
--   「违反了 CHECK 约束」，指不出是哪条。拆成三个名字后，报错信息
--   直接点名 —— 截图演示「约束生效」时这一点很有用。

-- ⑨ 检查约束（跨字段·时间线）：已取消但没写取消原因和时间
-- INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
-- VALUES ('TEST9003', N'到店', 'A996', 20.00, N'已取消');
-- 期望：违反 CK_orders_cancel

-- ⑩ 检查约束（金额）：订单金额写成负数
-- INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
-- VALUES ('TEST9004', N'到店', 'A995', -1.00, N'排队中');
-- 期望：违反 CK_orders_amount

-- ⑪ 检查约束（数量）：明细数量写成 0
-- INSERT INTO dbo.order_item (order_id, product_id, quantity, unit_price)
-- VALUES (1, 5, 0, 25.00);
-- 期望：违反 CK_order_item_quantity

-- ⑫ 筛选唯一索引：两个订单用同一个取餐号
-- INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
-- VALUES ('TEST9005', N'到店', 'A012', 20.00, N'排队中');
-- 期望：违反 UX_orders_pickup_no（A012 已被订单 1 占用）

-- ⑬ 反例对照：多个订单取餐号为空是**允许**的
-- INSERT INTO dbo.orders (order_no, source, platform, platform_order_no, amount, status)
-- VALUES ('TEST9006', N'外卖', N'美团', 'MT-TEST-A', 20.00, N'排队中');
-- INSERT INTO dbo.orders (order_no, source, platform, platform_order_no, amount, status)
-- VALUES ('TEST9007', N'外卖', N'美团', 'MT-TEST-B', 20.00, N'排队中');
-- 期望：两条都插入成功（取餐号都是 NULL）。
--       如果这两个字段当初写成普通 UNIQUE 约束，第二条就会被拒绝 ——
--       这正是我们改用筛选唯一索引的原因。
-- 测试完清理：DELETE FROM dbo.orders WHERE order_no LIKE 'TEST9%';

/* ============================================================
   第 5 节 · 数据自洽校验
   ============================================================ */

-- 5.1 订单金额 = 各明细之和（第二周 §2.10 的校验）
--     期望返回 0 行
SELECT o.order_id, o.order_no, o.amount AS 订单金额,
       SUM(i.quantity * i.unit_price) AS 明细合计
FROM dbo.orders o
JOIN dbo.order_item i ON i.order_id = o.order_id
GROUP BY o.order_id, o.order_no, o.amount
HAVING o.amount <> SUM(i.quantity * i.unit_price);
GO

-- 5.2 有批次的原料：Σ(批次剩余数量) = 库存数量（第二周 §2.16 的校验）
--     期望返回 0 行。只检查有批次记录的原料（本组共 7 种：
--     绿妍茶叶、千目抹茶粉、芝士奶盖粉、鲜牛乳、草莓果肉、西柚果粒、黑糖珍珠），
--     其余 11 种原料未启用批次管理，不参与这条校验。
SELECT m.material_name, inv.quantity AS 库存数量,
       SUM(b.remaining_quantity) AS 批次剩余合计
FROM dbo.inventory inv
JOIN dbo.material      m ON m.material_id = inv.material_id
JOIN dbo.material_batch b ON b.material_id = inv.material_id
GROUP BY m.material_name, inv.quantity
HAVING inv.quantity <> SUM(b.remaining_quantity);
GO

-- 5.3 报损金额 = 报损数量 × 单位成本（第二周 §2.17 的校验）
--     期望返回 0 行
SELECT l.loss_id, m.material_name, l.quantity AS 报损数量,
       m.cost_price AS 单位成本, l.loss_amount AS 报损金额,
       l.quantity * m.cost_price AS 应有金额
FROM dbo.loss_record l
JOIN dbo.material m ON m.material_id = l.material_id
WHERE l.loss_amount <> l.quantity * m.cost_price;
GO

/* ============================================================
   结束。第 1/2/3/5 节的结果截图 + 第 4 节的报错截图，
   合起来就是任务书里"查询结果正确""非法数据被拒绝"两条展示重点的证据。
   ============================================================ */
