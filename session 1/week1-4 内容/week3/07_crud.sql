/* ============================================================
   第三周 · CRUD 脚本 07
   ------------------------------------------------------------
   本文件分三段，分别由三人负责，三段均已补全：
       第一段 · 商品（负责人：A）     第 1 节
       第二段 · 订单（负责人：C）     第 2 节
       第三段 · 库存（负责人：B）     第 3 节
   执行顺序：01 → 02 → 03 → 04 → 05 → 06 → 【07】 → 08
   ------------------------------------------------------------
   【交付要求】任务书交付物 3 原文：
     「CRUD 脚本与结果：展示典型的新增、查询、修改、删除操作
       及执行前后的结果」
     所以每一步都要有「执行前」和「执行后」两条查询，
     截图时把结果一起截。

   【共同约定】
     1. 只操作自己新建的测试行，不碰第二周的样例数据。
     2. DELETE / UPDATE 前先用同样的 WHERE 跑一遍 SELECT 确认目标行，
        这是任务书提示里明确要求的。
     3. 测试数据统一用可识别的编号（见各段说明），便于清理。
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
   第 1 节 · 商品（负责人：A）

   请在下方补充，建议至少包含：
     1.1 【执行前】记录基线：product 当前行数、当前最大 product_id
     1.2 【新增】INSERT 一个测试商品（建议 product_code 用 'PTEST'）
     1.3 【查询】SELECT 查出来看，可 JOIN category 带出分类名
     1.4 【修改】UPDATE 改 price 或 status，改前改后各查一次
     1.5 【删除】DELETE 掉测试行，删完再查确认
   注意：测试商品不要被 order_item 引用，否则删不掉（外码 NO ACTION）。
   ============================================================ */

/* ---------- 1.0 清场：如果上次没删干净，先把测试行清掉 ---------- */
-- 测试商品从未下过单，order_item 里不会有指向它的明细，可以直接删。
DELETE FROM dbo.product WHERE product_code = 'PTEST';
GO

/* ---------- 1.1 【执行前】记录基线 ---------- */
SELECT COUNT(*)        AS 商品总数       FROM dbo.product;
SELECT MAX(product_id) AS 当前最大商品号 FROM dbo.product;
-- 期望：总数 11；最大商品号 11（说明 02 里的自增是连续的，
--       接下来 INSERT 会从 12 开始，不会撞主键）
GO

/* ---------- 1.2 【新增】INSERT ---------- */
-- category_id 用子查询取真实存在的分类，别硬编码编号 ——
-- 硬编码一旦和 02 的插入顺序不一致就会违反外码。
INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
VALUES ('PTEST', N'测试商品·杨枝甘露',
        (SELECT category_id FROM dbo.category WHERE category_name = N'水果茶'),
        26.00, N'在售', N'CRUD 测试用，跑完即删');
GO

/* ---------- 1.3 【查询】SELECT ---------- */
-- 执行后：商品总数应该变成 12
SELECT COUNT(*) AS 商品总数_新增后 FROM dbo.product;

-- 查出刚插入的商品，JOIN category 带出分类名
SELECT p.product_id, p.product_code, p.product_name, c.category_name,
       p.price, p.status, p.description
FROM dbo.product p
JOIN dbo.category c ON c.category_id = p.category_id
WHERE p.product_code = 'PTEST';
GO

/* ---------- 1.4 【修改】UPDATE ---------- */
-- 改之前先确认 WHERE 只圈中 1 行
SELECT product_id, product_code, price, status
FROM dbo.product WHERE product_code = 'PTEST';

-- 一次改两个字段：调价 + 下架
UPDATE dbo.product
SET price  = 24.00,
    status = N'下架'
WHERE product_code = 'PTEST';

-- 执行后：同一行再查一次，对照 price 与 status
SELECT product_id, product_code, price, status
FROM dbo.product WHERE product_code = 'PTEST';
GO

/* ---------- 1.5 【删除】DELETE ---------- */
-- 先看清要删几行（期望 1 行）
SELECT COUNT(*) AS 待删商品数 FROM dbo.product WHERE product_code = 'PTEST';

DELETE FROM dbo.product WHERE product_code = 'PTEST';
GO

/* ---------- 1.6 【执行后】确认删干净 ---------- */
-- 商品总数应该回到 11
SELECT COUNT(*) AS 商品总数_删除后 FROM dbo.product;

-- 确认第二周的 11 条样例商品一条没少
SELECT COUNT(*) AS 样例商品数 FROM dbo.product WHERE product_code LIKE 'P0%';
GO

/* ---------- 1.7 反例演示（可选，去掉注释就是一次"被数据库拒绝"） ---------- */
-- ① 挂到一个不存在的分类上 → 被外码拦住
-- INSERT INTO dbo.product (product_code, product_name, category_id, price)
-- VALUES ('PTEST1', N'测试商品', 9999, 10.00);
-- 期望：违反 FK_product_category

-- ② status 写成域外的值 → 被检查约束拦住
-- INSERT INTO dbo.product (product_code, product_name, category_id, price, status)
-- VALUES ('PTEST2', N'测试商品', 1, 10.00, N'停售');
-- 期望：违反 CHK_product_status（第二周定案域只有 {在售, 下架}）

-- ③ 删掉被订单明细引用的商品 → 被外码拦住
-- DELETE FROM dbo.product
-- WHERE product_id IN (SELECT product_id FROM dbo.order_item);
-- 期望：违反 FK_order_item_product
-- 测试完记得删掉残留：DELETE FROM dbo.product WHERE product_code LIKE 'PTEST%';


/* ============================================================
   第 2 节 · 订单（负责人：C）
   ------------------------------------------------------------
   对象表：orders、order_item
   测试编号：order_no = 'TEST20260930001'，pickup_no = 'A999'
   已有订单编号形如 202609x0xxx，取餐号是 A012~A043，
   测试用的这两个编号都在范围外，不会冲突。
   ============================================================ */

/* ---------- 2.0 清场：如果上次没删干净，先把测试行清掉 ---------- */
-- 外码是 NO ACTION，必须先删明细再删订单
DELETE FROM dbo.order_item
WHERE order_id IN (SELECT order_id FROM dbo.orders WHERE order_no LIKE 'TEST%');

DELETE FROM dbo.orders WHERE order_no LIKE 'TEST%';
GO

/* ---------- 2.1 【执行前】记录基线 ---------- */
SELECT COUNT(*)      AS 订单总数    FROM dbo.orders;
SELECT MAX(order_id) AS 当前最大订单号 FROM dbo.orders;
-- 期望：总数 42；最大订单号 42（说明 04 里的 DBCC CHECKIDENT 生效了，
--       接下来 INSERT 会从 43 开始，不会撞主键）
GO

/* ---------- 2.2 【新增】INSERT ---------- */
-- 新增一笔到店订单（来源是「到店」，所以 pickup_no 必须有值，
-- 否则会违反 CK_orders_source_pickup）
INSERT INTO dbo.orders
    (order_no, pickup_no, member_id, source, amount, payment_method, pay_time, status, order_time)
VALUES
    ('TEST20260930001', 'A999', 1, N'到店', 25.00, N'微信', '2026-09-30 10:00:00', N'排队中', '2026-09-30 10:00:00');

-- 用 SCOPE_IDENTITY() 取刚生成的 order_id，接着插一条明细
INSERT INTO dbo.order_item (order_id, product_id, quantity, unit_price, customization)
VALUES (SCOPE_IDENTITY(), 5, 1, 25.00, N'中杯·少冰·半糖');
GO

/* ---------- 2.3 【查询】SELECT ---------- */
-- 执行后：订单总数应该变成 43
SELECT COUNT(*) AS 订单总数_新增后 FROM dbo.orders;

-- 查出刚插入的订单与其明细（带出商品名）
SELECT o.order_id, o.order_no, o.pickup_no, o.source, o.amount, o.status, o.order_time,
       p.product_name, i.quantity, i.unit_price, i.customization
FROM dbo.orders o
JOIN dbo.order_item i ON i.order_id = o.order_id
JOIN dbo.product    p ON p.product_id = i.product_id
WHERE o.order_no = 'TEST20260930001';
GO

/* ---------- 2.4 【修改】UPDATE ---------- */
-- 改之前先确认 WHERE 只圈中 1 行
SELECT order_id, order_no, status, make_start_time, finish_time, pickup_time
FROM dbo.orders WHERE order_no = 'TEST20260930001';

-- 把订单从「排队中」推进到「已完成」，同时补齐三个时间点
UPDATE dbo.orders
SET status          = N'已完成',
    make_start_time = '2026-09-30 10:02:00',
    finish_time     = '2026-09-30 10:06:00',
    pickup_time     = '2026-09-30 10:09:00'
WHERE order_no = 'TEST20260930001';

-- 执行后：同一行再查一次，对照 status 与三个时间
SELECT order_id, order_no, status, make_start_time, finish_time, pickup_time
FROM dbo.orders WHERE order_no = 'TEST20260930001';
GO

/* ---------- 2.5 【删除】DELETE ---------- */
-- 先看清要删几条明细（期望 1 条）
SELECT COUNT(*) AS 待删明细数
FROM dbo.order_item
WHERE order_id = (SELECT order_id FROM dbo.orders WHERE order_no = 'TEST20260930001');

-- 外码是 NO ACTION，必须先删明细，再删订单。
-- 若反过来先删订单，会报违反 FK_order_item_order —— 这正好可以当反例演示。
DELETE FROM dbo.order_item
WHERE order_id = (SELECT order_id FROM dbo.orders WHERE order_no = 'TEST20260930001');

DELETE FROM dbo.orders WHERE order_no = 'TEST20260930001';
GO

/* ---------- 2.6 【执行后】确认删干净 ---------- */
-- 订单总数应该回到 42
SELECT COUNT(*) AS 订单总数_删除后 FROM dbo.orders;

-- 孤儿明细检查：明细引用了不存在的订单，期望 0
SELECT COUNT(*) AS 孤儿明细数
FROM dbo.order_item i
WHERE NOT EXISTS (SELECT 1 FROM dbo.orders o WHERE o.order_id = i.order_id);

-- 确认 04 里的 42 条样例订单一条没少
SELECT COUNT(*) AS 样例订单数 FROM dbo.orders WHERE order_no LIKE '2026%';
GO

/* ---------- 2.7 反例演示（可选，去掉注释就是一次"被数据库拒绝"） ---------- */
-- ① 先删订单再删明细 → 被外码拦住
-- DELETE FROM dbo.orders WHERE order_no = '20260921001';
-- 期望：违反 FK_order_item_order（订单 1 还有明细）

-- ② 新增外卖单但不填平台 → 被检查约束拦住
-- INSERT INTO dbo.orders (order_no, source, amount, status, pickup_no)
-- VALUES ('TEST999', N'外卖', 20.00, N'排队中', NULL);
-- 期望：违反 CK_orders_source_platform


/* ============================================================
   第 3 节 · 库存（负责人：B）

   对象表：inventory、material_batch、inventory_log
   测试编号：material_code = 'MTEST'，batch_no = 'B-TEST-20260930'
   ------------------------------------------------------------
   【本节的看点】inventory 的主码 material_id 同时是指向 material
   的外码，一条库存行被「流水」和「批次」两头引用。所以：
     · 「增」必须连着两步走 —— 先建原料，才能建它的库存行；
     · 「删」必须按反序来 ——
         删 inventory_log → 删 material_batch → 删 inventory → 删 material
   中间任何一步颠倒都会被外码拦住。3.6 与 3.7 就是拿这个当正反例。
   ============================================================ */

/* ---------- 3.0 清场：如果上次没删干净，按反序清掉残留 ---------- */
DELETE FROM dbo.inventory_log
WHERE material_id IN (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');

DELETE FROM dbo.material_batch
WHERE material_id IN (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');

DELETE FROM dbo.inventory
WHERE material_id IN (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');

DELETE FROM dbo.material WHERE material_code = 'MTEST';
GO

/* ---------- 3.1 【执行前】记录基线 ---------- */
SELECT COUNT(*) AS 库存行数 FROM dbo.inventory;
SELECT COUNT(*) AS 原料行数 FROM dbo.material;
-- 期望：18 / 18（一种原料恰好一行库存）
GO

/* ---------- 3.2 【新增】先建原料，再建它的库存行 ---------- */
-- inventory.material_id 是指向 material 的外码，原料不存在就建不了
-- 库存行，所以必须连着两步走。SCOPE_IDENTITY() 取刚插入的 material_id。
INSERT INTO dbo.material
    (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
VALUES ('MTEST', N'测试原料·白桃果酱', N'克', 2.50, 90, 24);

INSERT INTO dbo.inventory (material_id, quantity, safety_stock, storage_location)
VALUES (SCOPE_IDENTITY(), 0.00, 1000.00, N'测试货位D');
GO

/* ---------- 3.3 【查询】SELECT ---------- */
-- 执行后：库存行数应该变成 19
SELECT COUNT(*) AS 库存行数_新增后 FROM dbo.inventory;

-- JOIN material 带出原料名
SELECT i.material_id, m.material_code, m.material_name, m.unit,
       i.quantity, i.safety_stock, i.storage_location
FROM dbo.inventory i
JOIN dbo.material m ON m.material_id = i.material_id
WHERE m.material_code = 'MTEST';
GO

/* ---------- 3.4 【修改】UPDATE ---------- */
-- 改之前先确认 WHERE 只圈中 1 行
SELECT i.material_id, m.material_name, i.safety_stock
FROM dbo.inventory i
JOIN dbo.material m ON m.material_id = i.material_id
WHERE m.material_code = 'MTEST';

-- 新原料上架后要调高安全库存阈值
UPDATE dbo.inventory
SET safety_stock = 1500.00
WHERE material_id = (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');

-- 执行后：同一行再查一次，对照 safety_stock
SELECT i.material_id, m.material_name, i.safety_stock
FROM dbo.inventory i
JOIN dbo.material m ON m.material_id = i.material_id
WHERE m.material_code = 'MTEST';
GO

/* ---------- 3.5 补一批入库：让后面的「删除」有东西挡着 ---------- */
-- 新原料到货 500 克。台账（inventory.quantity）与流水（inventory_log）
-- 要同时记，另外再落一个批次行 —— 这两笔正是 3.6 的「拦路石」。
INSERT INTO dbo.material_batch
    (material_id, batch_no, in_quantity, remaining_quantity, in_time, expire_time, status)
VALUES ((SELECT material_id FROM dbo.material WHERE material_code = 'MTEST'),
        'B-TEST-20260930', 500.00, 500.00,
        '2026-09-30 09:00:00', '2026-12-29 09:00:00', N'在库');

UPDATE dbo.inventory
SET quantity = quantity + 500.00
WHERE material_id = (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');

INSERT INTO dbo.inventory_log
    (material_id, batch_id, change_type, quantity, change_time, employee_id, remark)
VALUES ((SELECT material_id FROM dbo.material WHERE material_code = 'MTEST'),
        (SELECT batch_id FROM dbo.material_batch WHERE batch_no = 'B-TEST-20260930'),
        N'入库', 500.00, '2026-09-30 09:00:00', 3, N'CRUD 测试入库');
GO

-- 核对：台账 500 = 批次剩余 500 = 入库流水 500
SELECT i.quantity AS 库存量, b.remaining_quantity AS 批次剩余, l.quantity AS 流水数量
FROM dbo.inventory i
JOIN dbo.material_batch b ON b.material_id = i.material_id
JOIN dbo.inventory_log  l ON l.material_id = i.material_id
WHERE i.material_id = (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');
GO

/* ---------- 3.6 反例：跳着删，会被外码拦住 ---------- */
-- ① 直接删库存行 —— 流水还指着它
-- DELETE FROM dbo.inventory
-- WHERE material_id = (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');
-- 期望：违反 FK_inventory_log_inventory

-- ② 直接删原料 —— 库存行还指着它
-- DELETE FROM dbo.material WHERE material_code = 'MTEST';
-- 期望：违反 FK_inventory_material

/* ---------- 3.7 【删除】按反序删干净 ---------- */
-- 先看清每张表各要删几行（期望各 1 行）
SELECT
    (SELECT COUNT(*) FROM dbo.inventory_log
      WHERE material_id IN (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST')) AS 待删流水,
    (SELECT COUNT(*) FROM dbo.material_batch
      WHERE material_id IN (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST')) AS 待删批次,
    (SELECT COUNT(*) FROM dbo.inventory
      WHERE material_id IN (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST')) AS 待删库存,
    (SELECT COUNT(*) FROM dbo.material WHERE material_code = 'MTEST')                            AS 待删原料;

-- 顺序不能反：流水 → 批次 → 库存 → 原料
DELETE FROM dbo.inventory_log
WHERE material_id IN (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');

DELETE FROM dbo.material_batch
WHERE material_id IN (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');

DELETE FROM dbo.inventory
WHERE material_id IN (SELECT material_id FROM dbo.material WHERE material_code = 'MTEST');

DELETE FROM dbo.material WHERE material_code = 'MTEST';
GO

/* ---------- 3.8 【执行后】确认删干净 ---------- */
-- 两张表都应该回到 18
SELECT COUNT(*) AS 库存行数_删除后 FROM dbo.inventory;
SELECT COUNT(*) AS 原料行数_删除后 FROM dbo.material;

-- 孤儿检查：三张表里都不该再有指向 MTEST 的行，期望三个 0
SELECT
    (SELECT COUNT(*) FROM dbo.material_batch
      WHERE material_id NOT IN (SELECT material_id FROM dbo.material)) AS 孤儿批次,
    (SELECT COUNT(*) FROM dbo.inventory
      WHERE material_id NOT IN (SELECT material_id FROM dbo.material)) AS 孤儿库存,
    (SELECT COUNT(*) FROM dbo.inventory_log
      WHERE material_id NOT IN (SELECT material_id FROM dbo.inventory)) AS 孤儿流水;
GO
