/* ============================================================
   第三周 · 数据脚本 02：商品与原料主数据样例数据
   ------------------------------------------------------------
   负责人 ：组员 A（数据按第二周定案校对补全）
   数据库 ：HeyTeaStoreDB
   执行顺序：01 → 【02】 → 03 → 04 → 05 → 06 → 07 → 08
   依赖    ：01_create_base_tables.sql
   数据来源：week2/week2-relational-schema.md §2.1—§2.6、§2.15
   ------------------------------------------------------------
   插入行数：category 5 / spec 4 / material 18 / product 11 /
             option 16 / product_spec_price 4 / recipe 24
   ------------------------------------------------------------
   【写法】整段包在一个事务里，任一条失败全部回滚，不留半截数据。
          每张表用 IF NOT EXISTS 判重，重跑不会插重复行。
   ------------------------------------------------------------
   【编号是硬约定，不要改动】
     material_code M001—M018 对应 material_id 1—18，
     06_insert_inventory_data.sql 里的库存、批次、流水全部按
     material_id 1—18 硬编码。改这里的插入顺序会连带打断那边。
   ============================================================ */
SET NOCOUNT ON;

USE [HeyTeaStoreDB];
GO

BEGIN TRY
    BEGIN TRANSACTION;

    -- 分类 category
    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_name = N'芝士茶')
        INSERT INTO dbo.category (category_name) VALUES (N'芝士茶');
    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_name = N'水果茶')
        INSERT INTO dbo.category (category_name) VALUES (N'水果茶');
    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_name = N'纯茶')
        INSERT INTO dbo.category (category_name) VALUES (N'纯茶');
    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_name = N'奶茶')
        INSERT INTO dbo.category (category_name) VALUES (N'奶茶');
    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_name = N'抹茶')
        INSERT INTO dbo.category (category_name) VALUES (N'抹茶');

    -- 商品规格 spec（4 个定制维度）
    IF NOT EXISTS (SELECT 1 FROM dbo.spec)
        INSERT INTO dbo.spec (spec_name) VALUES
            (N'杯型'), (N'温度'), (N'甜度'), (N'加料');

    -- 原材料 material
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M001')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M001', N'绿妍茶叶', N'克', 0.90, 540, NULL);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M002')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M002', N'茉莉花茶', N'克', 0.80, 540, NULL);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M003')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M003', N'四季春茶叶', N'克', 0.70, 540, NULL);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M004')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M004', N'金凤乌龙茶', N'克', 1.10, 540, NULL);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M005')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M005', N'普洱熟茶', N'克', 1.20, 720, NULL);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M006')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M006', N'千目抹茶粉', N'克', 3.50, 180, 24);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M007')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M007', N'芝士奶盖粉', N'克', 2.00, 30, 4);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M008')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M008', N'鲜牛乳', N'毫升', 0.02, 7, 4);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M009')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M009', N'草莓果肉', N'克', 1.50, 3, 4);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M010')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M010', N'葡萄果肉', N'克', 1.80, 3, 4);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M011')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M011', N'芒果果肉', N'克', 1.60, 3, 4);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M012')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M012', N'水蜜桃果肉', N'克', 1.70, 3, 4);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M013')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M013', N'西柚果粒', N'克', 1.40, 5, 24);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M014')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M014', N'黑提', N'克', 2.20, 3, 4);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M015')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M015', N'果葡糖浆', N'毫升', 0.20, 90, 720);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M016')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M016', N'黑糖珍珠', N'克', 0.90, 1, 2);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M017')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M017', N'寒天晶球', N'克', 1.20, 90, 24);
    IF NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'M018')
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price, shelf_life_days, opened_shelf_life_hours)
        VALUES ('M018', N'椰浆', N'毫升', 0.35, 180, 24);

    -- product
    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P001')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P001', N'芝芝莓莓', (SELECT category_id FROM dbo.category WHERE category_name = N'水果茶'), 32.00, N'在售', N'草莓果肉+绿妍茶底+芝士奶盖');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P002')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P002', N'多肉葡萄', (SELECT category_id FROM dbo.category WHERE category_name = N'水果茶'), 29.00, N'在售', N'巨峰葡萄果肉+四季春茶底');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P003')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P003', N'多肉芒芒甘露', (SELECT category_id FROM dbo.category WHERE category_name = N'水果茶'), 32.00, N'在售', N'芒果果肉+西柚粒+椰浆');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P004')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P004', N'多肉桃桃', (SELECT category_id FROM dbo.category WHERE category_name = N'水果茶'), 28.00, N'在售', N'水蜜桃果肉+四季春茶底');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P005')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P005', N'芝芝绿妍', (SELECT category_id FROM dbo.category WHERE category_name = N'芝士茶'), 25.00, N'在售', N'绿妍茶底+芝士奶盖');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P006')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P006', N'芝芝金凤茶王', (SELECT category_id FROM dbo.category WHERE category_name = N'芝士茶'), 27.00, N'在售', N'金凤乌龙茶底+芝士奶盖');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P007')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P007', N'芝芝茉香', (SELECT category_id FROM dbo.category WHERE category_name = N'芝士茶'), 25.00, N'在售', N'茉莉花茶底+芝士奶盖');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P008')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P008', N'茉莉初雪', (SELECT category_id FROM dbo.category WHERE category_name = N'纯茶'), 18.00, N'在售', N'茉莉花茶底纯茶');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P009')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P009', N'黑糖波波奶茶', (SELECT category_id FROM dbo.category WHERE category_name = N'奶茶'), 22.00, N'在售', N'黑糖珍珠+鲜牛乳');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P010')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P010', N'三倍厚抹', (SELECT category_id FROM dbo.category WHERE category_name = N'抹茶'), 28.00, N'在售', N'三重抹茶+抹茶奶盖+抹茶冻');

    IF NOT EXISTS (SELECT 1 FROM dbo.product WHERE product_code = 'P011')
        INSERT INTO dbo.product (product_code, product_name, category_id, price, status, description)
        VALUES ('P011', N'芝芝莓莓桃', (SELECT category_id FROM dbo.category WHERE category_name = N'水果茶'), 29.00, N'下架', N'草莓+桃汁+绿妍茶底（季节限定）');

    -- 商品定制选项 option
    --   杯型加价因商品而异（见 product_spec_price），这里给的是全店默认值：
    --   大杯默认 +3.00，其余维度均不加价。
    IF NOT EXISTS (SELECT 1 FROM dbo.[option])
        INSERT INTO dbo.[option] (spec_id, option_name, price_adjust)
        SELECT s.spec_id, v.option_name, v.price_adjust
        FROM (VALUES
            (N'杯型', N'中杯',     0.00),
            (N'杯型', N'大杯',     3.00),
            (N'温度', N'热',       0.00),
            (N'温度', N'少冰',     0.00),
            (N'温度', N'去冰',     0.00),
            (N'温度', N'正常冰',   0.00),
            (N'甜度', N'无糖',     0.00),
            (N'甜度', N'三分糖',   0.00),
            (N'甜度', N'半糖',     0.00),
            (N'甜度', N'全糖',     0.00),
            (N'加料', N'芝士奶盖', 5.00),
            (N'加料', N'黑波波',   3.00),
            (N'加料', N'芋圆波波', 3.00),
            (N'加料', N'芋头泥',   4.00),
            (N'加料', N'椰椰雪糕', 6.00),
            (N'加料', N'桂花冻',   3.00)
        ) AS v(spec_name, option_name, price_adjust)
        JOIN dbo.spec s ON s.spec_name = v.spec_name;

    -- 商品规格定价 product_spec_price
    --   只记「与默认值不同」的商品级大杯加价：果茶 +4、纯茶/奶茶 +2~3。
    --   芝芝金凤茶王(P006)、芝芝茉香(P007) 不在表内，按默认 +3 处理。
    IF NOT EXISTS (SELECT 1 FROM dbo.product_spec_price)
        INSERT INTO dbo.product_spec_price (product_id, option_id, price_adjust)
        SELECT p.product_id, o.option_id, v.price_adjust
        FROM (VALUES
            ('P001', N'大杯', 4.00),
            ('P005', N'大杯', 2.00),
            ('P008', N'大杯', 2.00),
            ('P009', N'大杯', 3.00)
        ) AS v(product_code, option_name, price_adjust)
        JOIN dbo.product p ON p.product_code = v.product_code
        JOIN dbo.spec   s  ON s.spec_name = N'杯型'
        JOIN dbo.[option] o  ON o.spec_id = s.spec_id AND o.option_name = v.option_name;

    -- 商品配方 recipe（单杯中杯用量，单位跟随 material.unit）
    IF NOT EXISTS (SELECT 1 FROM dbo.recipe)
        INSERT INTO dbo.recipe (product_id, material_id, quantity)
        SELECT p.product_id, m.material_id, v.quantity
        FROM (VALUES
            ('P001', 'M001',   5.000),   -- 芝芝莓莓：绿妍茶叶
            ('P001', 'M009',  80.000),   --           草莓果肉
            ('P001', 'M007',  30.000),   --           芝士奶盖粉
            ('P002', 'M003',   5.000),   -- 多肉葡萄：四季春茶叶
            ('P002', 'M010', 100.000),   --           葡萄果肉
            ('P002', 'M017',  30.000),   --           寒天晶球
            ('P003', 'M011', 120.000),   -- 多肉芒芒甘露：芒果果肉
            ('P003', 'M013',  30.000),   --               西柚果粒
            ('P003', 'M018',  60.000),   --               椰浆
            ('P004', 'M003',   5.000),   -- 多肉桃桃：四季春茶叶
            ('P004', 'M012', 100.000),   --           水蜜桃果肉
            ('P005', 'M001',   6.000),   -- 芝芝绿妍：绿妍茶叶
            ('P005', 'M007',  30.000),   --           芝士奶盖粉
            ('P006', 'M004',   6.000),   -- 芝芝金凤茶王：金凤乌龙茶
            ('P006', 'M007',  30.000),   --               芝士奶盖粉
            ('P007', 'M002',   6.000),   -- 芝芝茉香：茉莉花茶
            ('P007', 'M007',  30.000),   --           芝士奶盖粉
            ('P008', 'M002',   5.000),   -- 茉莉初雪：茉莉花茶
            ('P009', 'M016',  60.000),   -- 黑糖波波奶茶：黑糖珍珠
            ('P009', 'M008', 150.000),   --               鲜牛乳
            ('P009', 'M015',  15.000),   --               果葡糖浆
            ('P010', 'M006',  12.000),   -- 三倍厚抹：千目抹茶粉
            ('P010', 'M007',  20.000),   --           芝士奶盖粉
            ('P010', 'M008', 120.000)    --           鲜牛乳
        ) AS v(product_code, material_code, quantity)
        JOIN dbo.product  p ON p.product_code  = v.product_code
        JOIN dbo.material m ON m.material_code = v.material_code;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

/* ============================================================
   自检：各表行数
   ============================================================ */
SELECT 'category'           AS 表名, COUNT(*) AS 行数,  5 AS 期望 FROM dbo.category
UNION ALL SELECT 'spec',                COUNT(*),  4 FROM dbo.spec
UNION ALL SELECT 'material',            COUNT(*), 18 FROM dbo.material
UNION ALL SELECT 'product',             COUNT(*), 11 FROM dbo.product
UNION ALL SELECT 'option',              COUNT(*), 16 FROM dbo.[option]
UNION ALL SELECT 'product_spec_price',  COUNT(*),  4 FROM dbo.product_spec_price
UNION ALL SELECT 'recipe',              COUNT(*), 24 FROM dbo.recipe;

/* ------------------------------------------------------------
   自检：季节限定原料 —— 在库但暂无在售商品用到
   期望：普洱熟茶（M005）、黑提（M014）两行
   ------------------------------------------------------------ */
SELECT m.material_code, m.material_name
FROM dbo.material m
WHERE NOT EXISTS (SELECT 1 FROM dbo.recipe r WHERE r.material_id = m.material_id);
GO
