/* ############################################################
   第三周 · 09 整合脚本（full setup）
   ------------------------------------------------------------
   本文件是 01 — 08 八份脚本的按序拼接产物，用于「空库一条命令跑完」。
   内容与那八份逐字一致，只是加了分隔标题。

   【重要】08 之前的任何一份改了，都要重新生成本文件，
          否则这里会变成旧版本。

   【用法】
     方式一（SSMS）：连上服务器 → 打开本文件 → 按 F5 整份执行。
     方式二（命令行）：
        sqlcmd -S . -E -C -i 09_full_setup.sql

   【前提】数据库 HeyTeaStoreDB 必须不存在，或先删掉：
        USE master;
        ALTER DATABASE HeyTeaStoreDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
        DROP DATABASE HeyTeaStoreDB;
     原因见 README「重跑」一节 —— 03 与 05 的删表段会互相锁住。
   ############################################################ */
GO

/* ==========================================================
   ▼ 01  建库 + 商品与原料主数据 7 张表
   ========================================================== */
/* ============================================================
   第三周 · 建表脚本 01：数据库 + 商品与原料主数据（7 张表）
   ------------------------------------------------------------
   负责人 ：组员 A（本域表结构按第二周定案校对补全）
   数据库 ：HeyTeaStoreDB
   本文件表：category、spec、material、product、
             option、product_spec_price、recipe
   执行顺序：01 → 02 → 03 → 04 → 05 → 06 → 07 → 08
   依赖    ：无。本文件建库 + 建被其他脚本引用的基础表，
             必须最先执行。
   ------------------------------------------------------------
   【表结构依据】week2/week2-relational-schema.md §2.1—§2.6、§2.15
   ------------------------------------------------------------
   【本次修订说明】原交付稿含 category / product / material /
     member / employee / delivery_platform 六张表，与第二周定案
     （17 张表）有出入，按定案修订如下：
       · 删除 delivery_platform
         —— 第二周 §4 设计说明已撤回：外卖平台「只作取值，不作
            实体」，orders.platform 是枚举列 {美团, 饿了么}。
       · 删除 member / employee
         —— 这两张属交易域，由 C 的 03_create_order_tables.sql 建，
            若两边都建，03 里的 DROP 会把本文件插入的数据删掉。
       · 补 spec / option / product_spec_price / recipe
         —— 定案里商品域的另外四张表，08_verify_queries.sql 的
            数据齐全性与外码孤儿检查要用。
       · 补 product.status、material.unit 等取值域 CHECK
         —— 第二周字典「域」列已写明，原稿只做了两条金额非负。
       · 七张表的主码补上约束名 PK_*
         —— 原稿内联写 `PRIMARY KEY` 不给名字，SQL Server 会自动生成
            PK__category__D54EE9B4 这类带哈希的名字，每次重建都不一样：
            截图和报告里写不了，第四周演示「删除约束」也得先去查名字。
            03/05 一直是 CONSTRAINT PK_xxx 的命名写法，这里补齐一致。
   ------------------------------------------------------------
   【幂等写法】本文件用 IF OBJECT_ID(...) IS NULL，即「表不存在才建」，
     重跑不会重建。这里刻意不用 03/05 那种「先 DROP 再建」——
     因为 product / material 被 03 的 order_item、05 的六张表引用，
     一旦 DROP 会连带拖垮下游，空库重来请直接删库后再跑。
   ============================================================ */
SET NOCOUNT ON;

BEGIN TRY
	IF DB_ID(N'HeyTeaStoreDB') IS NULL
	BEGIN
		CREATE DATABASE [HeyTeaStoreDB];
	END
END TRY
BEGIN CATCH
	THROW;
END CATCH;
GO

USE [HeyTeaStoreDB];
GO

BEGIN TRY
	----------------------------------------------------------------
	-- 分类表 category
	-- 第二周 §2.1：category_id 代理码 PK，category_name 候选码 UNIQUE
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.category', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.category
		(
			category_id INT IDENTITY(1,1) CONSTRAINT PK_category PRIMARY KEY,
			category_name NVARCHAR(30) NOT NULL,
			CONSTRAINT UQ_category_category_name UNIQUE (category_name)
		);
	END

	----------------------------------------------------------------
	-- 商品规格表 spec
	-- 第二周 §2.3：规格维度，「杯型 / 温度 / 甜度 / 加料」四个维度
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.spec', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.spec
		(
			spec_id INT IDENTITY(1,1) CONSTRAINT PK_spec PRIMARY KEY,
			spec_name NVARCHAR(20) NOT NULL,
			CONSTRAINT UQ_spec_spec_name UNIQUE (spec_name),
			CONSTRAINT CHK_spec_name CHECK (spec_name IN (N'杯型', N'温度', N'甜度', N'加料'))
		);
	END

	----------------------------------------------------------------
	-- 原材料表 material
	-- 第二周 §2.5：unit 取值域 {克, 毫升, 个, 包}；
	--              shelf_life_days / opened_shelf_life_hours 允许为空，
	--              干货类原料没有「开封后可用时长」。
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.material', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.material
		(
			material_id INT IDENTITY(1,1) CONSTRAINT PK_material PRIMARY KEY,
			material_code VARCHAR(20) NOT NULL,
			material_name NVARCHAR(50) NOT NULL,
			unit NVARCHAR(10) NOT NULL,
			cost_price DECIMAL(10,2) NOT NULL CONSTRAINT DF_material_cost_price DEFAULT (0.00),
			shelf_life_days INT NULL,
			opened_shelf_life_hours INT NULL,
			CONSTRAINT UQ_material_material_code UNIQUE (material_code),
			CONSTRAINT CHK_material_cost_nonneg CHECK (cost_price >= 0),
			CONSTRAINT CHK_material_unit CHECK (unit IN (N'克', N'毫升', N'个', N'包')),
			CONSTRAINT CHK_material_shelf_life CHECK (shelf_life_days IS NULL OR shelf_life_days >= 0),
			CONSTRAINT CHK_material_opened_life CHECK (opened_shelf_life_hours IS NULL
			                                           OR opened_shelf_life_hours >= 0)
		);
	END

	----------------------------------------------------------------
	-- 商品表 product
	-- 按 week2 关系模式：product_code 唯一，price >= 0，status 默认 '在售'
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.product', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.product
		(
			product_id INT IDENTITY(1,1) CONSTRAINT PK_product PRIMARY KEY,
			product_code VARCHAR(20) NOT NULL,
			product_name NVARCHAR(50) NOT NULL,
			category_id INT NOT NULL,
			price DECIMAL(10,2) NOT NULL CONSTRAINT DF_product_price DEFAULT (0.00),
			status NVARCHAR(10) NOT NULL CONSTRAINT DF_product_status DEFAULT (N'在售'),
			description NVARCHAR(200) NULL,
			CONSTRAINT UQ_product_product_code UNIQUE (product_code),
			CONSTRAINT CHK_product_price_nonneg CHECK (price >= 0),
			CONSTRAINT CHK_product_status CHECK (status IN (N'在售', N'下架')),
			CONSTRAINT FK_product_category FOREIGN KEY (category_id)
				REFERENCES dbo.category(category_id)
		);
	END

	----------------------------------------------------------------
	-- 商品定制选项 option
	-- 第二周 §2.4：(spec_id, option_name) 是复合候选码 ——
	--   同一个规格维度下，选项名不能重复，但不同维度下可以同名。
	-- price_adjust 是全店默认加价；商品级覆盖见 product_spec_price。
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.option', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.[option]
		(
			option_id INT IDENTITY(1,1) CONSTRAINT PK_option PRIMARY KEY,
			spec_id INT NOT NULL,
			option_name NVARCHAR(20) NOT NULL,
			price_adjust DECIMAL(10,2) NOT NULL CONSTRAINT DF_option_price_adjust DEFAULT (0.00),
			CONSTRAINT UQ_option_spec_name UNIQUE (spec_id, option_name),
			CONSTRAINT CHK_option_price_adjust CHECK (price_adjust >= 0),
			CONSTRAINT FK_option_spec FOREIGN KEY (spec_id)
				REFERENCES dbo.spec(spec_id)
		);
	END

	----------------------------------------------------------------
	-- 商品规格定价 product_spec_price
	-- 第二周 §2.15：只存「与默认值不同」的商品级覆盖。
	--   某商品某选项在本表有行 → 用本表的 price_adjust；
	--   没有 → 回落到 option.price_adjust 默认值。
	--   覆盖逻辑属第四周的查询，本周只管建表和插数据。
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.product_spec_price', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.product_spec_price
		(
			price_id INT IDENTITY(1,1) CONSTRAINT PK_product_spec_price PRIMARY KEY,
			product_id INT NOT NULL,
			option_id INT NOT NULL,
			price_adjust DECIMAL(10,2) NOT NULL CONSTRAINT DF_psp_price_adjust DEFAULT (0.00),
			CONSTRAINT UQ_psp_product_option UNIQUE (product_id, option_id),
			CONSTRAINT CHK_psp_price_adjust CHECK (price_adjust >= 0),
			CONSTRAINT FK_psp_product FOREIGN KEY (product_id)
				REFERENCES dbo.product(product_id),
			CONSTRAINT FK_psp_option FOREIGN KEY (option_id)
				REFERENCES dbo.[option](option_id)
		);
	END

	----------------------------------------------------------------
	-- 商品配方 recipe
	-- 第二周 §2.6：(product_id, material_id) 是复合候选码 ——
	--   一个商品对一种原料只有一条用量记录。
	-- quantity 是单杯中杯用量，单位跟随 material.unit，故用 DECIMAL(10,3)。
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.recipe', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.recipe
		(
			recipe_id INT IDENTITY(1,1) CONSTRAINT PK_recipe PRIMARY KEY,
			product_id INT NOT NULL,
			material_id INT NOT NULL,
			quantity DECIMAL(10,3) NOT NULL,
			CONSTRAINT UQ_recipe_product_material UNIQUE (product_id, material_id),
			CONSTRAINT CHK_recipe_quantity CHECK (quantity > 0),
			CONSTRAINT FK_recipe_product FOREIGN KEY (product_id)
				REFERENCES dbo.product(product_id),
			CONSTRAINT FK_recipe_material FOREIGN KEY (material_id)
				REFERENCES dbo.material(material_id)
		);
	END
END TRY
BEGIN CATCH
	THROW;
END CATCH;
GO

/* ------------------------------------------------------------
   自检：七张表是否都已建好
   ------------------------------------------------------------ */
SELECT name AS 表名
FROM sys.tables
WHERE name IN ('category','spec','material','product',
               'option','product_spec_price','recipe')
ORDER BY name;
-- 期望：7 行
GO


/* ==========================================================
   ▼ 02  商品与原料主数据样例数据
   ========================================================== */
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
GO


/* ==========================================================
   ▼ 03  会员、员工与交易 4 张表
   ========================================================== */
/* ============================================================
   第三周 · 建表脚本 03：会员、员工与交易
   ------------------------------------------------------------
   负责人 ：组员 C
   数据库 ：HeyTeaStoreDB
   本文件表：member、employee、orders、order_item
   执行顺序：01 → 02 → 【03】 → 04 → 05 → 06 → 07 → 08
   依赖    ：本文件引用 A 负责的 product 表，
             请先执行 01_create_base_tables.sql 建好库和商品域的表。
   ------------------------------------------------------------
   【坑位提示】SQL Server 的 UNIQUE 约束把两个 NULL 视为「相同值」，
     因此「可空 + 唯一」的字段不能写成 UNIQUE 约束，
     否则第二行 NULL 就会被拒绝。必须改用「筛选唯一索引」：
         CREATE UNIQUE INDEX ... ON t(col) WHERE col IS NOT NULL;
     本文件涉及三处：orders.pickup_no、orders.platform_order_no、employee.phone
   ============================================================ */

USE HeyTeaStoreDB;
GO

/* ------------------------------------------------------------
   【必要设置】筛选唯一索引（CREATE UNIQUE INDEX ... WHERE ...）要求
   本会话的 QUOTED_IDENTIFIER 为 ON。
   SSMS 默认就是 ON，但 sqlcmd 默认是 OFF —— 不写这一句，
   用命令行跑会在下面的 CREATE INDEX 处报「SET 选项不正确」。
   显式写死，两种执行方式都能跑通。
   ------------------------------------------------------------ */
SET QUOTED_IDENTIFIER ON;
GO

/* ------------------------------------------------------------
   0. 清理旧表（按外码依赖的相反顺序删）
   ------------------------------------------------------------
   【为什么包在事务里】本脚本只清理自己负责的 4 张表，但 orders 被
   05 的 inventory_log、employee 被 05 的四张表引用。在已有库上重跑时，
   DROP orders / member / employee 会被外键挡住（错误 3726）。
   若不加事务，order_item 会先被删掉、后面几张大表没删成，留下
   删了一半的状态；包进事务后整段要么全成、要么全回滚。
   真正的重跑请先按 README 第五节删掉整个数据库，再从 01 重建。
   ------------------------------------------------------------ */
BEGIN TRY
    BEGIN TRANSACTION;

    IF OBJECT_ID('dbo.order_item', 'U') IS NOT NULL DROP TABLE dbo.order_item;
    IF OBJECT_ID('dbo.orders',     'U') IS NOT NULL DROP TABLE dbo.orders;
    IF OBJECT_ID('dbo.member',     'U') IS NOT NULL DROP TABLE dbo.member;
    IF OBJECT_ID('dbo.employee',   'U') IS NOT NULL DROP TABLE dbo.employee;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;
    PRINT N'03 的重建中止：本脚本要删的表仍被 05 的库存域表引用。请按 README 第五节先删库，再从 01 重跑。';
    THROW;
END CATCH;
GO

/* ------------------------------------------------------------
   1. 会员 member
   ------------------------------------------------------------ */
CREATE TABLE dbo.member (
    member_id     INT          IDENTITY(1,1) NOT NULL,
    phone         VARCHAR(11)  NOT NULL,
    member_name   NVARCHAR(30) NULL,
    points        INT          NOT NULL CONSTRAINT DF_member_points        DEFAULT 0,
    register_time DATETIME     NOT NULL CONSTRAINT DF_member_register_time DEFAULT GETDATE(),

    CONSTRAINT PK_member        PRIMARY KEY (member_id),
    CONSTRAINT UQ_member_phone  UNIQUE (phone),          -- 手机号非空，可用普通 UNIQUE
    CONSTRAINT CK_member_points CHECK (points >= 0)      -- 积分不为负
);
GO

/* ------------------------------------------------------------
   2. 员工 employee
   ------------------------------------------------------------ */
CREATE TABLE dbo.employee (
    employee_id   INT          IDENTITY(1,1) NOT NULL,
    employee_code VARCHAR(20)  NOT NULL,
    employee_name NVARCHAR(30) NOT NULL,
    role          NVARCHAR(10) NOT NULL,
    account_status NVARCHAR(10) NOT NULL CONSTRAINT DF_employee_account_status DEFAULT N'正常',
    phone         VARCHAR(11)  NULL,

    CONSTRAINT PK_employee             PRIMARY KEY (employee_id),
    CONSTRAINT UQ_employee_code        UNIQUE (employee_code),   -- 业务编号非空
    CONSTRAINT CK_employee_role        CHECK (role IN (N'店长', N'店员', N'库管员')),
    CONSTRAINT CK_employee_status      CHECK (account_status IN (N'正常', N'停用')),
    CONSTRAINT CK_employee_phone       CHECK (phone IS NULL OR LEN(phone) = 11)
);
GO

-- 联系电话可空，必须用筛选唯一索引而不是 UNIQUE 约束（见文件头说明）
CREATE UNIQUE INDEX UX_employee_phone
    ON dbo.employee (phone)
    WHERE phone IS NOT NULL;
GO

/* ------------------------------------------------------------
   3. 订单 orders
   ------------------------------------------------------------ */
CREATE TABLE dbo.orders (
    order_id         INT           IDENTITY(1,1) NOT NULL,
    order_no         VARCHAR(20)   NOT NULL,
    pickup_no        VARCHAR(10)   NULL,
    member_id        INT           NULL,
    source           NVARCHAR(10)  NOT NULL CONSTRAINT DF_orders_source DEFAULT N'到店',
    platform         NVARCHAR(10)  NULL,
    platform_order_no VARCHAR(40)  NULL,
    delivery_status  NVARCHAR(10)  NULL,
    amount           DECIMAL(10,2) NOT NULL CONSTRAINT DF_orders_amount DEFAULT 0.00,
    payment_method   NVARCHAR(10)  NULL,
    pay_time         DATETIME      NULL,
    status           NVARCHAR(10)  NOT NULL CONSTRAINT DF_orders_status DEFAULT N'排队中',
    order_time       DATETIME      NOT NULL CONSTRAINT DF_orders_order_time DEFAULT GETDATE(),
    make_start_time  DATETIME      NULL,
    finish_time      DATETIME      NULL,
    pickup_time      DATETIME      NULL,
    cancel_reason    NVARCHAR(50)  NULL,
    cancel_time      DATETIME      NULL,
    refund_amount    DECIMAL(10,2) NULL,
    remark           NVARCHAR(100) NULL,

    CONSTRAINT PK_orders          PRIMARY KEY (order_id),
    CONSTRAINT UQ_orders_order_no UNIQUE (order_no),      -- 订单号非空，普通 UNIQUE
    CONSTRAINT FK_orders_member   FOREIGN KEY (member_id) REFERENCES dbo.member(member_id),

    /* 枚举取值域 */
    CONSTRAINT CK_orders_source    CHECK (source IN (N'到店', N'外卖')),
    CONSTRAINT CK_orders_status    CHECK (status IN (N'排队中', N'制作中', N'已完成', N'已取消')),
    CONSTRAINT CK_orders_payment   CHECK (payment_method IS NULL
                                          OR payment_method IN (N'微信', N'支付宝', N'现金')),
    CONSTRAINT CK_orders_platform  CHECK (platform IS NULL OR platform IN (N'美团', N'饿了么')),
    CONSTRAINT CK_orders_delivery  CHECK (delivery_status IS NULL
                                          OR delivery_status IN (N'待配送', N'配送中', N'已送达')),

    /* 金额不为负 */
    CONSTRAINT CK_orders_amount    CHECK (amount >= 0),
    CONSTRAINT CK_orders_refund    CHECK (refund_amount IS NULL OR refund_amount >= 0),

    /* 核心业务规则：来源 与 平台 / 取餐号 / 配送 必须自洽 —— 第一周 §4.2 与规则 11
       三条分开写，演示「非法数据被拒」时报错信息能直接指认违反的是哪条规则；
       揉成一条的话只会提示「违反了 CHECK 约束」，看不出是哪一条。 */
    CONSTRAINT CK_orders_source_platform CHECK (
        (source = N'外卖' AND platform IS NOT NULL AND platform_order_no IS NOT NULL)
     OR (source = N'到店' AND platform IS NULL     AND platform_order_no IS NULL)
    ),

    /* 取餐号只属于到店单 */
    CONSTRAINT CK_orders_source_pickup CHECK (
        (source = N'到店' AND pickup_no IS NOT NULL)
     OR (source = N'外卖' AND pickup_no IS NULL)
    ),

    /* 配送信息只属于外卖单 */
    CONSTRAINT CK_orders_source_delivery CHECK (
        source = N'外卖' OR delivery_status IS NULL
    ),

    /* 核心业务规则：已取消的订单必须留下取消原因与取消时间 */
    CONSTRAINT CK_orders_cancel    CHECK (
        status <> N'已取消'
     OR (cancel_reason IS NOT NULL AND cancel_time IS NOT NULL)
    )
);
GO

-- 取餐号、平台订单号都可空，必须用筛选唯一索引（见文件头说明）
CREATE UNIQUE INDEX UX_orders_pickup_no
    ON dbo.orders (pickup_no)
    WHERE pickup_no IS NOT NULL;
GO

CREATE UNIQUE INDEX UX_orders_platform_order_no
    ON dbo.orders (platform_order_no)
    WHERE platform_order_no IS NOT NULL;
GO

/* ------------------------------------------------------------
   4. 订单明细 order_item
   ------------------------------------------------------------ */
CREATE TABLE dbo.order_item (
    order_item_id INT           IDENTITY(1,1) NOT NULL,
    order_id      INT           NOT NULL,
    product_id    INT           NOT NULL,
    quantity      INT           NOT NULL CONSTRAINT DF_order_item_quantity DEFAULT 1,
    unit_price    DECIMAL(10,2) NOT NULL,
    customization NVARCHAR(100) NULL,

    CONSTRAINT PK_order_item          PRIMARY KEY (order_item_id),
    CONSTRAINT FK_order_item_order    FOREIGN KEY (order_id)   REFERENCES dbo.orders(order_id),
    CONSTRAINT FK_order_item_product  FOREIGN KEY (product_id) REFERENCES dbo.product(product_id),

    CONSTRAINT CK_order_item_quantity CHECK (quantity > 0),        -- 数量必须为正
    CONSTRAINT CK_order_item_price    CHECK (unit_price >= 0)      -- 单价不为负
);
GO

/* ------------------------------------------------------------
   5. 自检：四张表是否都已建好
   ------------------------------------------------------------ */
SELECT name AS 表名
FROM sys.tables
WHERE name IN ('member','employee','orders','order_item')
ORDER BY name;
-- 期望：4 行
GO


/* ==========================================================
   ▼ 04  交易域样例数据
   ========================================================== */
/* ============================================================
   第三周 · 数据脚本 04：会员、员工与订单样例数据
   ------------------------------------------------------------
   负责人 ：组员 C（原分工为 A 的商品域与 C 的交易域，分工调整后由 C 接手）
   数据库 ：HeyTeaStoreDB
   执行顺序：01 → 02 → 03 → 【04】 → 05 → 06 → 07 → 08
   依赖    ：需先执行 03_create_order_tables.sql
   数据来源：week2-relational-schema.md §2.9 / §2.10 / §2.11 / §2.12 样例元组
   ------------------------------------------------------------
   【插入行数】member 10 / employee 5 / orders 42 / order_item 71
   ------------------------------------------------------------
   【本次加量的维度】原来的 8 条订单全部挤在 2026-09-21 的 10:27—12:30，
     做第四周的统计查询时 GROUP BY 只能出一两个组。本次按维度摊开：
       · 跨天  —— 2026-09-07(周一) ~ 2026-09-27(周日)，整整三个自然周；
       · 跨时段 —— 早 08—11 / 午 11—14 / 下午 14—17 / 晚 17—21 四个时段；
       · 多会员 —— 4 人扩到 10 人，其中 10 号注册后从未下单（LEFT JOIN 反例）；
       · 多商品 —— 11 个商品全部有销量；季节限定的 P011（芝芝莓莓桃）
                   在 9/7—9/9 有 5 杯销售记录，之后按 02 里的状态在 9/21 下架。
                   也就是说统计结果里会出现「当前已下架、但有历史销量」的一行，
                   第四周做商品销售统计时要顺带看 product.status，这是刻意留的。
       · 多来源 —— 到店 / 外卖 两类每天都有。
     【来源取值只有两个】第三周定：`source` 域从第二周的 {到店, 自提, 外卖}
       收敛为 {到店, 外卖}。第二周样例里的那 9 单「自提」已并入「到店」——
       在表里这两类本来就完全同构（都不带平台、都有取餐号、都没有配送状态），
       分成两个取值不产生任何额外信息。受影响的行：7、11、18、29、34、35、
       37、39、41（共 9 单）。因此本期计数为：到店 32 单 / 外卖 10 单。
     原有的 8 条订单（1—8 号，9/21）编号、取餐号、金额一律未动。
     **唯一改动**：5/6/7 号当时停在「制作中 / 排队中」，
       考虑到它们是最早一天的单子，挂 9 天不合理，已推进为「已完成」；
       「进行中」的状态改由 9/27 的两条订单承担，四种状态依然齐全。
   ------------------------------------------------------------
   【两个要点】
   1. 用 SET IDENTITY_INSERT 显式指定主键值，保证外码引用固定
      （order_item.product_id 指向 A 的 product 表，编号必须对得上）。
   2. 显式插完主键后，IDENTITY 计数器不会自动前进，
      必须用 DBCC CHECKIDENT 重新播种，否则后续新增会撞主键。
   ------------------------------------------------------------
   【积分字段的说明】member.points 是**历史累计**值（含此前兑换的扣减），
     与样例窗口内的订单金额不是一一对应。第四周统计会员消费请以
     SUM(orders.amount) 为准，不要拿 points 当消费额用。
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

/* ------------------------------------------------------------
   1. 会员（10 行）
   ------------------------------------------------------------
   4 号赵六只下过 1 单、10 号刘二注册后从未下单 —— 这两个是
   第四周做「会员消费统计」时 LEFT JOIN 与 INNER JOIN 结果不同的反例。
   ------------------------------------------------------------ */
SET IDENTITY_INSERT dbo.member ON;

INSERT INTO dbo.member (member_id, phone, member_name, points, register_time) VALUES
    ( 1, '13800000001', N'张三' ,   320, '2026-09-01 10:00:00'),
    ( 2, '13800000002', N'李四' ,   580, '2026-09-05 14:30:00'),
    ( 3, '13800000003', N'王五' ,   460, '2026-09-10 09:00:00'),
    ( 4, '13800000004', N'赵六' ,    30, '2026-09-18 16:20:00'),
    ( 5, '13800000005', N'孙七' ,  1250, '2026-09-03 11:15:00'),
    ( 6, '13800000006', N'周八' ,   180, '2026-09-08 19:40:00'),
    ( 7, '13800000007', N'吴九' ,   240, '2026-09-15 13:05:00'),
    ( 8, '13800000008', N'郑十' ,   760, '2026-09-19 20:10:00'),
    ( 9, '13800000009', N'陈一' ,    95, '2026-09-24 15:50:00'),
    (10, '13800000010', N'刘二' ,     0, '2026-09-26 10:25:00');

SET IDENTITY_INSERT dbo.member OFF;
GO

DBCC CHECKIDENT ('dbo.member', RESEED, 10);
GO

/* ------------------------------------------------------------
   2. 员工（5 行）
   ------------------------------------------------------------ */
SET IDENTITY_INSERT dbo.employee ON;

INSERT INTO dbo.employee (employee_id, employee_code, employee_name, role, account_status, phone) VALUES
    (1, 'E001', N'陈店长', N'店长',   N'正常', '13900000001'),
    (2, 'E002', N'林店员', N'店员',   N'正常', '13900000002'),
    (3, 'E003', N'周库管', N'库管员', N'正常', '13900000003'),
    (4, 'E004', N'吴店员', N'店员',   N'正常', '13900000004'),
    (5, 'E005', N'郑库管', N'库管员', N'停用', '13900000005');

SET IDENTITY_INSERT dbo.employee OFF;
GO

DBCC CHECKIDENT ('dbo.employee', RESEED, 5);
GO

/* ------------------------------------------------------------
   3. 订单（42 行，2026-09-07 ~ 2026-09-27）
   ------------------------------------------------------------
   四种状态齐全，其中演示异常路径的几条：
     · 4 号 —— 已付款后顾客取消，退款 28.00
     · 8 号 —— 付款失败（无支付方式、无退款金额），直接置为已取消
              （第一周规则 12：不保留「未付款」状态）
     · 41、42 号 —— 9/27 当天，一条「排队中」一条「制作中」，
              代表「今天正在做」的单子（其余日期一律已完结）
   外卖单的 delivery_status 对已完结的一律为「已送达」。
   ------------------------------------------------------------ */
SET IDENTITY_INSERT dbo.orders ON;

INSERT INTO dbo.orders
    (order_id, order_no, pickup_no, member_id, source, platform, platform_order_no,
     delivery_status, amount, payment_method, pay_time, status, order_time,
     make_start_time, finish_time, pickup_time, cancel_reason, cancel_time, refund_amount)
VALUES
    ( 1, '20260921001', 'A012', 1   , N'到店', NULL   , NULL            , NULL    ,
     32.00 , N'微信'  , '2026-09-21 10:28:00' , N'已完成', '2026-09-21 10:27:00',
     '2026-09-21 10:30:00' , '2026-09-21 10:33:00' , '2026-09-21 10:36:00' , NULL              , NULL                  , NULL),
    ( 2, '20260921002', NULL  , 2   , N'外卖', N'美团', 'MT20260921002' , N'已送达',
     64.00 , N'微信'  , '2026-09-21 10:45:00' , N'已完成', '2026-09-21 10:44:00',
     '2026-09-21 10:47:00' , '2026-09-21 10:52:00' , NULL                  , NULL              , NULL                  , NULL),
    ( 3, '20260921003', 'A013', 3   , N'到店', NULL   , NULL            , NULL    ,
     56.00 , N'支付宝', '2026-09-21 11:10:00' , N'已完成', '2026-09-21 11:09:00',
     '2026-09-21 11:12:00' , '2026-09-21 11:18:00' , '2026-09-21 11:22:00' , NULL              , NULL                  , NULL),
    ( 4, '20260921004', 'A014', NULL, N'到店', NULL   , NULL            , NULL    ,
     28.00 , N'微信'  , '2026-09-21 11:35:00' , N'已取消', '2026-09-21 11:34:00',
     NULL                  , NULL                  , NULL                  , N'顾客等待过久取消', '2026-09-21 11:50:00' , 28.00),
    ( 5, '20260921005', 'A015', 2   , N'到店', NULL   , NULL            , NULL    ,
     50.00 , N'现金'  , '2026-09-21 12:02:00' , N'已完成', '2026-09-21 12:01:00',
     '2026-09-21 12:05:00' , '2026-09-21 12:11:00' , '2026-09-21 12:15:00' , NULL              , NULL                  , NULL),
    ( 6, '20260921006', NULL  , 4   , N'外卖', N'饿了么', 'ELE20260921006', N'已送达',
     22.00 , N'微信'  , '2026-09-21 12:15:00' , N'已完成', '2026-09-21 12:15:00',
     '2026-09-21 12:18:00' , '2026-09-21 12:24:00' , NULL                  , NULL              , NULL                  , NULL),
    ( 7, '20260921007', 'A016', 3   , N'到店', NULL   , NULL            , NULL    ,
     18.00 , N'微信'  , '2026-09-21 12:20:00' , N'已完成', '2026-09-21 12:20:00',
     '2026-09-21 12:23:00' , '2026-09-21 12:29:00' , '2026-09-21 12:34:00' , NULL              , NULL                  , NULL),
    ( 8, '20260921008', 'A017', NULL, N'到店', NULL   , NULL            , NULL    ,
     25.00 , NULL     , NULL                  , N'已取消', '2026-09-21 12:30:00',
     NULL                  , NULL                  , NULL                  , N'付款失败'       , '2026-09-21 12:30:00' , NULL),
    ( 9, '20260907001', 'A018', NULL, N'到店', NULL   , NULL            , NULL    ,
     29.00 , N'现金'  , '2026-09-07 14:39:00' , N'已完成', '2026-09-07 14:38:00',
     '2026-09-07 14:44:00' , '2026-09-07 14:45:00' , '2026-09-07 15:00:00' , NULL              , NULL                  , NULL),
    (10, '20260908001', 'A019', 9   , N'到店', NULL   , NULL            , NULL    ,
     61.00 , N'微信'  , '2026-09-08 16:40:00' , N'已完成', '2026-09-08 16:40:00',
     '2026-09-08 16:44:00' , '2026-09-08 16:48:00' , '2026-09-08 16:56:00' , NULL              , NULL                  , NULL),
    (11, '20260909001', 'A020', 8   , N'到店', NULL   , NULL            , NULL    ,
     105.00, N'微信'  , '2026-09-09 12:41:00' , N'已完成', '2026-09-09 12:41:00',
     '2026-09-09 12:45:00' , '2026-09-09 12:49:00' , '2026-09-09 12:59:00' , NULL              , NULL                  , NULL),
    (12, '20260909002', NULL  , NULL, N'外卖', N'美团', 'MT20260909002' , N'已送达',
     66.00 , N'微信'  , '2026-09-09 14:00:00' , N'已完成', '2026-09-09 14:00:00',
     '2026-09-09 14:05:00' , '2026-09-09 14:13:00' , NULL                  , NULL              , NULL                  , NULL),
    (13, '20260910001', 'A021', NULL, N'到店', NULL   , NULL            , NULL    ,
     31.00 , N'微信'  , '2026-09-10 18:37:00' , N'已完成', '2026-09-10 18:36:00',
     '2026-09-10 18:39:00' , '2026-09-10 18:44:00' , '2026-09-10 18:55:00' , NULL              , NULL                  , NULL),
    (14, '20260911001', 'A022', 1   , N'到店', NULL   , NULL            , NULL    ,
     80.00 , N'微信'  , '2026-09-11 09:27:00' , N'已完成', '2026-09-11 09:26:00',
     '2026-09-11 09:29:00' , '2026-09-11 09:38:00' , '2026-09-11 09:36:00' , NULL              , NULL                  , NULL),
    (15, '20260911002', 'A023', 5   , N'到店', NULL   , NULL            , NULL    ,
     28.00 , N'支付宝', '2026-09-11 12:55:00' , N'已完成', '2026-09-11 12:55:00',
     '2026-09-11 13:01:00' , '2026-09-11 13:03:00' , '2026-09-11 13:10:00' , NULL              , NULL                  , NULL),
    (16, '20260912001', 'A024', NULL, N'到店', NULL   , NULL            , NULL    ,
     122.00, N'微信'  , '2026-09-12 17:07:00' , N'已完成', '2026-09-12 17:06:00',
     '2026-09-12 17:11:00' , '2026-09-12 17:16:00' , '2026-09-12 17:25:00' , NULL              , NULL                  , NULL),
    (17, '20260912002', 'A025', NULL, N'到店', NULL   , NULL            , NULL    ,
     31.00 , N'微信'  , '2026-09-12 17:12:00' , N'已完成', '2026-09-12 17:11:00',
     '2026-09-12 17:17:00' , '2026-09-12 17:21:00' , '2026-09-12 17:29:00' , NULL              , NULL                  , NULL),
    (18, '20260912003', 'A026', 8   , N'到店', NULL   , NULL            , NULL    ,
     102.00, N'支付宝', '2026-09-12 17:20:00' , N'已完成', '2026-09-12 17:20:00',
     '2026-09-12 17:23:00' , '2026-09-12 17:32:00' , '2026-09-12 17:38:00' , NULL              , NULL                  , NULL),
    (19, '20260913001', NULL  , 2   , N'外卖', N'美团', 'MT20260913001' , N'已送达',
     87.00 , N'现金'  , '2026-09-13 09:09:00' , N'已完成', '2026-09-13 09:08:00',
     '2026-09-13 09:10:00' , '2026-09-13 09:16:00' , NULL                  , NULL              , NULL                  , NULL),
    (20, '20260913002', 'A027', 6   , N'到店', NULL   , NULL            , NULL    ,
     50.00 , N'微信'  , '2026-09-13 12:29:00' , N'已完成', '2026-09-13 12:28:00',
     '2026-09-13 12:34:00' , '2026-09-13 12:36:00' , '2026-09-13 12:38:00' , NULL              , NULL                  , NULL),
    (21, '20260913003', 'A028', 7   , N'到店', NULL   , NULL            , NULL    ,
     31.00 , N'支付宝', '2026-09-13 12:48:00' , N'已取消', '2026-09-13 12:47:00',
     NULL                  , NULL                  , NULL                  , N'重复下单取消'   , '2026-09-13 13:07:00' , 31.00),
    (22, '20260914001', 'A029', 1   , N'到店', NULL   , NULL            , NULL    ,
     101.00, N'微信'  , '2026-09-14 15:48:00' , N'已完成', '2026-09-14 15:46:00',
     '2026-09-14 15:51:00' , '2026-09-14 16:00:00' , '2026-09-14 16:07:00' , NULL              , NULL                  , NULL),
    (23, '20260915001', 'A030', NULL, N'到店', NULL   , NULL            , NULL    ,
     56.00 , N'微信'  , '2026-09-15 17:16:00' , N'已完成', '2026-09-15 17:14:00',
     '2026-09-15 17:17:00' , '2026-09-15 17:27:00' , '2026-09-15 17:36:00' , NULL              , NULL                  , NULL),
    (24, '20260916001', NULL  , 2   , N'外卖', N'饿了么', 'ELE20260916001', N'已送达',
     60.00 , N'现金'  , '2026-09-16 17:43:00' , N'已完成', '2026-09-16 17:41:00',
     '2026-09-16 17:43:00' , '2026-09-16 17:51:00' , NULL                  , NULL              , NULL                  , NULL),
    (25, '20260916002', NULL  , 5   , N'外卖', N'饿了么', 'ELE20260916002', N'已送达',
     72.00 , N'微信'  , '2026-09-16 12:49:00' , N'已完成', '2026-09-16 12:47:00',
     '2026-09-16 12:53:00' , '2026-09-16 13:00:00' , NULL                  , NULL              , NULL                  , NULL),
    (26, '20260917001', NULL  , 1   , N'外卖', N'饿了么', 'ELE20260917001', N'已送达',
     28.00 , N'支付宝', '2026-09-17 12:38:00' , N'已完成', '2026-09-17 12:37:00',
     '2026-09-17 12:43:00' , '2026-09-17 12:48:00' , NULL                  , NULL              , NULL                  , NULL),
    (27, '20260918001', NULL  , NULL, N'外卖', N'美团', 'MT20260918001' , N'已送达',
     134.00, N'微信'  , '2026-09-18 10:58:00' , N'已完成', '2026-09-18 10:58:00',
     '2026-09-18 11:04:00' , '2026-09-18 11:07:00' , NULL                  , NULL              , NULL                  , NULL),
    (28, '20260918002', 'A031', NULL, N'到店', NULL   , NULL            , NULL    ,
     70.00 , N'微信'  , '2026-09-18 12:16:00' , N'已完成', '2026-09-18 12:15:00',
     '2026-09-18 12:17:00' , '2026-09-18 12:24:00' , '2026-09-18 12:33:00' , NULL              , NULL                  , NULL),
    (29, '20260919001', 'A032', NULL, N'到店', NULL   , NULL            , NULL    ,
     63.00 , N'微信'  , '2026-09-19 13:38:00' , N'已完成', '2026-09-19 13:38:00',
     '2026-09-19 13:41:00' , '2026-09-19 13:46:00' , '2026-09-19 13:56:00' , NULL              , NULL                  , NULL),
    (30, '20260919002', 'A033', 3   , N'到店', NULL   , NULL            , NULL    ,
     27.00 , N'微信'  , '2026-09-19 16:38:00' , N'已完成', '2026-09-19 16:36:00',
     '2026-09-19 16:42:00' , '2026-09-19 16:44:00' , '2026-09-19 16:54:00' , NULL              , NULL                  , NULL),
    (31, '20260920001', 'A034', 1   , N'到店', NULL   , NULL            , NULL    ,
     29.00 , N'支付宝', '2026-09-20 11:38:00' , N'已完成', '2026-09-20 11:36:00',
     '2026-09-20 11:42:00' , '2026-09-20 11:47:00' , '2026-09-20 11:58:00' , NULL              , NULL                  , NULL),
    (32, '20260920002', 'A035', 2   , N'到店', NULL   , NULL            , NULL    ,
     25.00 , N'微信'  , '2026-09-20 11:57:00' , N'已取消', '2026-09-20 11:56:00',
     NULL                  , NULL                  , NULL                  , N'顾客临时有事取消', '2026-09-20 12:08:00' , 25.00),
    (33, '20260920003', NULL  , NULL, N'外卖', N'饿了么', 'ELE20260920003', N'已送达',
     32.00 , N'微信'  , '2026-09-20 12:23:00' , N'已完成', '2026-09-20 12:21:00',
     '2026-09-20 12:24:00' , '2026-09-20 12:33:00' , NULL                  , NULL              , NULL                  , NULL),
    (34, '20260922001', 'A036', NULL, N'到店', NULL   , NULL            , NULL    ,
     121.00, N'支付宝', '2026-09-22 15:31:00' , N'已完成', '2026-09-22 15:31:00',
     '2026-09-22 15:34:00' , '2026-09-22 15:38:00' , '2026-09-22 15:42:00' , NULL              , NULL                  , NULL),
    (35, '20260923001', 'A037', 7   , N'到店', NULL   , NULL            , NULL    ,
     82.00 , N'支付宝', '2026-09-23 11:19:00' , N'已完成', '2026-09-23 11:17:00',
     '2026-09-23 11:23:00' , '2026-09-23 11:25:00' , '2026-09-23 11:37:00' , NULL              , NULL                  , NULL),
    (36, '20260924001', 'A038', 3   , N'到店', NULL   , NULL            , NULL    ,
     142.00, N'微信'  , '2026-09-24 09:07:00' , N'已取消', '2026-09-24 09:06:00',
     NULL                  , NULL                  , NULL                  , N'顾客临时有事取消', '2026-09-24 09:26:00' , 142.00),
    (37, '20260925001', 'A039', 5   , N'到店', NULL   , NULL            , NULL    ,
     149.00, N'微信'  , '2026-09-25 09:10:00' , N'已完成', '2026-09-25 09:08:00',
     '2026-09-25 09:11:00' , '2026-09-25 09:22:00' , '2026-09-25 09:24:00' , NULL              , NULL                  , NULL),
    (38, '20260925002', 'A040', 3   , N'到店', NULL   , NULL            , NULL    ,
     32.00 , N'支付宝', '2026-09-25 11:02:00' , N'已完成', '2026-09-25 11:00:00',
     '2026-09-25 11:04:00' , '2026-09-25 11:14:00' , '2026-09-25 11:19:00' , NULL              , NULL                  , NULL),
    (39, '20260926001', 'A041', 5   , N'到店', NULL   , NULL            , NULL    ,
     50.00 , N'微信'  , '2026-09-26 20:23:00' , N'已完成', '2026-09-26 20:21:00',
     '2026-09-26 20:26:00' , '2026-09-26 20:35:00' , '2026-09-26 20:34:00' , NULL              , NULL                  , NULL),
    (40, '20260926002', 'A042', 5   , N'到店', NULL   , NULL            , NULL    ,
     91.00 , N'支付宝', '2026-09-26 17:06:00' , N'已完成', '2026-09-26 17:05:00',
     '2026-09-26 17:09:00' , '2026-09-26 17:18:00' , '2026-09-26 17:21:00' , NULL              , NULL                  , NULL),
    (41, '20260927001', 'A043', NULL, N'到店', NULL   , NULL            , NULL    ,
     151.00, N'支付宝', '2026-09-27 13:28:00' , N'排队中', '2026-09-27 13:28:00',
     NULL                  , NULL                  , NULL                  , NULL              , NULL                  , NULL),
    (42, '20260927002', NULL  , 5   , N'外卖', N'美团', 'MT20260927002' , NULL    ,
     50.00 , N'现金'  , '2026-09-27 14:55:00' , N'制作中', '2026-09-27 14:53:00',
     '2026-09-27 14:55:00' , NULL                  , NULL                  , NULL              , NULL                  , NULL);

SET IDENTITY_INSERT dbo.orders OFF;
GO

DBCC CHECKIDENT ('dbo.orders', RESEED, 42);
GO

/* ------------------------------------------------------------
   4. 订单明细（71 行）
   ------------------------------------------------------------
   unit_price 是「下单时的单价快照」= 商品基准价(中杯) + 杯型加价 + 加料加价，
   所以 大杯 或 加了料 的行会明显高于 product.price —— 这是刻意的设计。
   大杯加价：P001 +4.00、P005 +2.00、P008 +2.00、P009 +3.00，其余按默认 +3.00。
   ------------------------------------------------------------ */
SET IDENTITY_INSERT dbo.order_item ON;

INSERT INTO dbo.order_item (order_item_id, order_id, product_id, quantity, unit_price, customization) VALUES
    (  1,  1,  1, 1,  32.00, N'中杯·少冰·半糖'),
    (  2,  2,  2, 1,  32.00, N'大杯·少冰·全糖'),
    (  3,  2,  3, 1,  32.00, N'中杯·去冰·半糖'),
    (  4,  3,  4, 2,  28.00, N'中杯·正常冰·三分糖'),
    (  5,  4, 10, 1,  28.00, N'中杯·热·无糖'),
    (  6,  5,  5, 1,  25.00, N'中杯·少冰·半糖'),
    (  7,  5,  9, 1,  25.00, N'大杯·热·全糖'),
    (  8,  6,  9, 1,  22.00, N'中杯·少冰·全糖'),
    (  9,  7,  8, 1,  18.00, N'中杯·去冰·半糖'),
    ( 10,  8,  5, 1,  25.00, N'中杯·少冰·全糖'),
    ( 11,  9, 11, 1,  29.00, N'中杯·热·无糖'),
    ( 12, 10, 11, 1,  29.00, N'中杯·热·半糖'),
    ( 13, 10,  1, 1,  32.00, N'中杯·少冰·全糖'),
    ( 14, 11, 11, 3,  35.00, N'大杯·正常冰·无糖·加黑波波'),
    ( 15, 12,  1, 1,  36.00, N'大杯·正常冰·半糖'),
    ( 16, 12,  6, 1,  30.00, N'大杯·少冰·三分糖'),
    ( 17, 13, 10, 1,  31.00, N'大杯·热·全糖'),
    ( 18, 14,  5, 1,  27.00, N'大杯·去冰·全糖'),
    ( 19, 14,  9, 1,  25.00, N'中杯·少冰·半糖·加芋圆波波'),
    ( 20, 14,  4, 1,  28.00, N'中杯·去冰·三分糖'),
    ( 21, 15,  4, 1,  28.00, N'中杯·少冰·半糖'),
    ( 22, 16,  5, 2,  28.00, N'中杯·正常冰·半糖·加桂花冻'),
    ( 23, 16,  4, 2,  33.00, N'中杯·少冰·三分糖·加芝士奶盖'),
    ( 24, 17,  4, 1,  31.00, N'大杯·去冰·全糖'),
    ( 25, 18,  1, 1,  32.00, N'中杯·正常冰·半糖'),
    ( 26, 18,  8, 1,  20.00, N'大杯·少冰·无糖'),
    ( 27, 18,  5, 2,  25.00, N'中杯·少冰·无糖'),
    ( 28, 19, 10, 1,  31.00, N'大杯·正常冰·半糖'),
    ( 29, 19,  4, 2,  28.00, N'中杯·正常冰·三分糖'),
    ( 30, 20,  5, 1,  25.00, N'中杯·热·全糖'),
    ( 31, 20,  7, 1,  25.00, N'中杯·热·无糖'),
    ( 32, 21,  4, 1,  31.00, N'大杯·少冰·全糖'),
    ( 33, 22,  6, 1,  30.00, N'大杯·热·无糖'),
    ( 34, 22,  1, 1,  36.00, N'大杯·少冰·无糖'),
    ( 35, 22, 10, 1,  35.00, N'大杯·正常冰·三分糖·加芋头泥'),
    ( 36, 23,  2, 1,  29.00, N'中杯·去冰·半糖'),
    ( 37, 23,  5, 1,  27.00, N'大杯·去冰·全糖'),
    ( 38, 24, 10, 1,  28.00, N'中杯·正常冰·全糖'),
    ( 39, 24,  2, 1,  32.00, N'大杯·正常冰·三分糖'),
    ( 40, 25,  1, 2,  36.00, N'大杯·少冰·三分糖'),
    ( 41, 26,  4, 1,  28.00, N'中杯·热·三分糖'),
    ( 42, 27,  6, 2,  27.00, N'中杯·去冰·无糖'),
    ( 43, 27,  9, 1,  22.00, N'中杯·正常冰·全糖'),
    ( 44, 27,  2, 2,  29.00, N'中杯·热·无糖'),
    ( 45, 28,  3, 2,  35.00, N'大杯·少冰·半糖'),
    ( 46, 29,  1, 1,  36.00, N'大杯·去冰·全糖'),
    ( 47, 29,  5, 1,  27.00, N'大杯·去冰·无糖'),
    ( 48, 30,  6, 1,  27.00, N'中杯·正常冰·三分糖'),
    ( 49, 31,  2, 1,  29.00, N'中杯·少冰·全糖'),
    ( 50, 32,  9, 1,  25.00, N'大杯·热·半糖'),
    ( 51, 33,  3, 1,  32.00, N'中杯·去冰·无糖'),
    ( 52, 34,  2, 2,  29.00, N'中杯·去冰·全糖'),
    ( 53, 34,  4, 1,  35.00, N'大杯·少冰·全糖·加芋头泥'),
    ( 54, 34, 10, 1,  28.00, N'中杯·去冰·半糖'),
    ( 55, 35,  2, 1,  32.00, N'大杯·少冰·三分糖'),
    ( 56, 35,  9, 1,  22.00, N'中杯·去冰·半糖'),
    ( 57, 35,  7, 1,  28.00, N'大杯·去冰·无糖'),
    ( 58, 36,  4, 1,  28.00, N'中杯·正常冰·半糖'),
    ( 59, 36,  5, 2,  25.00, N'中杯·去冰·三分糖'),
    ( 60, 36,  2, 2,  32.00, N'大杯·热·无糖'),
    ( 61, 37,  5, 2,  27.00, N'大杯·正常冰·全糖'),
    ( 62, 37,  1, 2,  32.00, N'中杯·正常冰·无糖'),
    ( 63, 37, 10, 1,  31.00, N'大杯·少冰·半糖'),
    ( 64, 38,  3, 1,  32.00, N'中杯·去冰·三分糖'),
    ( 65, 39,  8, 1,  18.00, N'中杯·少冰·全糖'),
    ( 66, 39,  1, 1,  32.00, N'中杯·去冰·半糖'),
    ( 67, 40,  2, 1,  29.00, N'中杯·去冰·半糖'),
    ( 68, 40,  4, 2,  31.00, N'大杯·去冰·无糖'),
    ( 69, 41,  3, 2,  35.00, N'大杯·正常冰·半糖'),
    ( 70, 41,  5, 3,  27.00, N'大杯·热·全糖'),
    ( 71, 42,  7, 2,  25.00, N'中杯·热·三分糖');

SET IDENTITY_INSERT dbo.order_item OFF;
GO

DBCC CHECKIDENT ('dbo.order_item', RESEED, 71);
GO

/* ============================================================
   5. 自检（跑完看一眼，都应该符合预期）
   ============================================================ */

-- 自检 1：插入行数
SELECT 'member' AS 表名, COUNT(*) AS 行数 FROM dbo.member
UNION ALL SELECT 'employee',   COUNT(*) FROM dbo.employee
UNION ALL SELECT 'orders',     COUNT(*) FROM dbo.orders
UNION ALL SELECT 'order_item', COUNT(*) FROM dbo.order_item;
-- 期望：10 / 5 / 42 / 71

-- 自检 2：订单金额 = 各明细之和（第二周 §2.10 的校验）
-- 期望：返回 0 行；有任何一行说明金额对不上
SELECT o.order_id, o.order_no, o.amount,
       SUM(i.quantity * i.unit_price) AS 明细合计
FROM dbo.orders o
JOIN dbo.order_item i ON i.order_id = o.order_id
GROUP BY o.order_id, o.order_no, o.amount
HAVING o.amount <> SUM(i.quantity * i.unit_price);
GO

-- 自检 3：按天摊开了没有 —— 期望 21 行，且周末单量明显高于周中
SELECT CONVERT(varchar(10), order_time, 120) AS 日期, COUNT(*) AS 单数,
       SUM(amount) AS 营业额
FROM dbo.orders
GROUP BY CONVERT(varchar(10), order_time, 120)
ORDER BY 日期;
GO

-- 自检 4：四个时段都有单 —— 期望 4 行
SELECT CASE WHEN DATEPART(hour, order_time) < 11 THEN N'早 (08—11)'
            WHEN DATEPART(hour, order_time) < 14 THEN N'午 (11—14)'
            WHEN DATEPART(hour, order_time) < 17 THEN N'下午 (14—17)'
            ELSE N'晚 (17—21)' END AS 时段,
       COUNT(*) AS 单数, SUM(amount) AS 营业额
FROM dbo.orders
GROUP BY CASE WHEN DATEPART(hour, order_time) < 11 THEN N'早 (08—11)'
              WHEN DATEPART(hour, order_time) < 14 THEN N'午 (11—14)'
              WHEN DATEPART(hour, order_time) < 17 THEN N'下午 (14—17)'
              ELSE N'晚 (17—21)' END
ORDER BY 时段;
GO

-- 自检 5：会员消费排行 —— 10 号刘二应该是 0 单（注册未消费）
SELECT m.member_id, m.member_name, COUNT(o.order_id) AS 下单次数,
       ISNULL(SUM(o.amount), 0) AS 消费金额
FROM dbo.member m
LEFT JOIN dbo.orders o ON o.member_id = m.member_id
GROUP BY m.member_id, m.member_name
ORDER BY 消费金额 DESC;
GO

-- 自检 6：商品销量排行 —— 11 个商品应该都有销量
SELECT p.product_code, p.product_name, p.status, SUM(i.quantity) AS 销量,
       SUM(i.quantity * i.unit_price) AS 销售额
FROM dbo.product p
JOIN dbo.order_item i ON i.product_id = p.product_id
GROUP BY p.product_code, p.product_name, p.status
ORDER BY 销量 DESC;
GO

/* ------------------------------------------------------------
   自检 7：约束是否真的在拦（把注释去掉逐条试，都应该报错）
   ------------------------------------------------------------ */

-- ① 外码拦截：订单明细引用不存在的商品
-- INSERT INTO dbo.order_item (order_id, product_id, quantity, unit_price)
-- VALUES (1, 999, 1, 20.00);
-- 期望：违反 FK_order_item_product

-- ② 检查约束拦截：外卖单没填平台信息
-- INSERT INTO dbo.orders (order_no, source, amount, status, pickup_no)
-- VALUES ('TEST0001', N'外卖', 20.00, N'排队中', NULL);
-- 期望：违反 CK_orders_source_platform

-- ③ 检查约束拦截：已取消但没写取消原因和时间
-- INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
-- VALUES ('TEST0002', N'到店', 'Z001', 20.00, N'已取消');
-- 期望：违反 CK_orders_cancel

-- ④ 筛选唯一索引拦截：两个订单用同一个取餐号
-- INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status) VALUES ('TEST0003', N'到店', 'A012', 20.00, N'排队中');
-- 期望：违反 UX_orders_pickup_no

-- ⑤ 反例：多个订单取餐号为空是允许的（普通 UNIQUE 约束会在这里出错）
-- INSERT INTO dbo.orders (order_no, source, platform, platform_order_no, amount, status) VALUES ('TEST0004', N'外卖', N'美团', 'MT-TEST-1', 20.00, N'排队中');
-- INSERT INTO dbo.orders (order_no, source, platform, platform_order_no, amount, status) VALUES ('TEST0005', N'外卖', N'美团', 'MT-TEST-2', 20.00, N'排队中');
-- 期望：两条都成功插入（取餐号都是 NULL）
-- 测试完记得删掉：DELETE FROM dbo.orders WHERE order_no LIKE 'TEST%';
GO


/* ==========================================================
   ▼ 05  库存与损耗 6 张表
   ========================================================== */
/* ============================================================
   第三周 · 建表脚本 05：库存与损耗
   ------------------------------------------------------------
   负责人 ：组员 C（原分工为组员 B，分工调整后由 C 接手）
   数据库 ：HeyTeaStoreDB
   本文件表：inventory、material_batch、inventory_log、
             loss_record、restock_request、restock_record
   执行顺序：01 → 02 → 03 → 04 → 【05】 → 06 → 07 → 08
   依赖    ：01_create_base_tables.sql 的 material（组员 A 负责）
             03_create_order_tables.sql 的 employee、orders（组员 C 负责）
   ------------------------------------------------------------
   【本文件的两个设计要点】
   1. inventory 的主码就是外码：一种原料只有一行库存，一对一关系，
      所以 material_id 同时是 PK 和 FK，不另设 inventory_id。
   2. 补货拆成「申请」和「入库」两张表：
      一次申请可能分批到货，合并成一张表就记不下分次入库。
   ------------------------------------------------------------
   【约束说明】除分工方案列出的域约束外，本文件按第四周「补充完整性约束」
     的要求补了几条跨字段 CHECK（标了 ★），例如：
     批次剩余量不得超过入库量、审核状态必须与审核留痕一致、
     预扣/恢复必须能追溯到订单。这些都能在第四周直接当正反例用。
   ============================================================ */

USE HeyTeaStoreDB;
GO

/* ------------------------------------------------------------
   0. 清理旧表（按外码依赖的相反顺序删，保证脚本可重复执行）
   ------------------------------------------------------------ */
IF OBJECT_ID('dbo.restock_record',  'U') IS NOT NULL DROP TABLE dbo.restock_record;
IF OBJECT_ID('dbo.restock_request', 'U') IS NOT NULL DROP TABLE dbo.restock_request;
IF OBJECT_ID('dbo.inventory_log',   'U') IS NOT NULL DROP TABLE dbo.inventory_log;
IF OBJECT_ID('dbo.loss_record',     'U') IS NOT NULL DROP TABLE dbo.loss_record;
IF OBJECT_ID('dbo.material_batch',  'U') IS NOT NULL DROP TABLE dbo.material_batch;
IF OBJECT_ID('dbo.inventory',       'U') IS NOT NULL DROP TABLE dbo.inventory;
GO

/* ------------------------------------------------------------
   1. 库存 inventory
   ------------------------------------------------------------
   一种原料一行，主码即外码（1:1）。
   ------------------------------------------------------------ */
CREATE TABLE dbo.inventory (
    material_id      INT           NOT NULL,
    quantity         DECIMAL(10,2) NOT NULL CONSTRAINT DF_inventory_quantity     DEFAULT 0,
    safety_stock     DECIMAL(10,2) NOT NULL CONSTRAINT DF_inventory_safety_stock DEFAULT 0,
    storage_location NVARCHAR(30)  NULL,

    CONSTRAINT PK_inventory           PRIMARY KEY (material_id),
    CONSTRAINT FK_inventory_material  FOREIGN KEY (material_id) REFERENCES dbo.material(material_id),

    CONSTRAINT CK_inventory_quantity     CHECK (quantity >= 0),      -- 库存不能为负
    CONSTRAINT CK_inventory_safety_stock CHECK (safety_stock >= 0)
);
GO

/* ------------------------------------------------------------
   2. 原料批次 material_batch
   ------------------------------------------------------------
   支撑先进先出 / 先失效先出。expire_time 是「可用截止时间」：
   未开封时按 shelf_life_days 算，开封后按 opened_shelf_life_hours 收窄。
   ------------------------------------------------------------ */
CREATE TABLE dbo.material_batch (
    batch_id           INT           IDENTITY(1,1) NOT NULL,
    material_id        INT           NOT NULL,
    batch_no           VARCHAR(30)   NOT NULL,
    in_quantity        DECIMAL(10,2) NOT NULL,
    remaining_quantity DECIMAL(10,2) NOT NULL CONSTRAINT DF_material_batch_remaining DEFAULT 0,
    in_time            DATETIME      NOT NULL CONSTRAINT DF_material_batch_in_time   DEFAULT GETDATE(),
    opened_time        DATETIME      NULL,                  -- 未开封为空
    expire_time        DATETIME      NOT NULL,
    status             NVARCHAR(10)  NOT NULL CONSTRAINT DF_material_batch_status    DEFAULT N'在库',

    CONSTRAINT PK_material_batch          PRIMARY KEY (batch_id),
    CONSTRAINT UQ_material_batch_no       UNIQUE (batch_no),     -- 批次号非空，普通 UNIQUE
    CONSTRAINT FK_material_batch_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id),

    CONSTRAINT CK_material_batch_status  CHECK (status IN (N'在库', N'已开封', N'已用完', N'已报损')),
    CONSTRAINT CK_material_batch_in_qty  CHECK (in_quantity > 0),
    /* ★ 剩余量既不能为负，也不能超过当初的入库量 */
    CONSTRAINT CK_material_batch_remain  CHECK (remaining_quantity >= 0
                                            AND remaining_quantity <= in_quantity),
    /* ★ 开封与时间自洽：状态是「已开封」，就必须有开封时间 */
    CONSTRAINT CK_material_batch_opened  CHECK (status <> N'已开封' OR opened_time IS NOT NULL),
    /* ★ 可用截止时间必须晚于入库时间 */
    CONSTRAINT CK_material_batch_expire  CHECK (expire_time > in_time)
);
GO

/* ------------------------------------------------------------
   3. 补货申请 restock_request
   ------------------------------------------------------------ */
CREATE TABLE dbo.restock_request (
    request_id   INT           IDENTITY(1,1) NOT NULL,
    material_id  INT           NOT NULL,
    quantity     DECIMAL(10,2) NOT NULL,
    applicant_id INT           NOT NULL,
    reviewer_id  INT           NULL,                        -- 待审核时为空
    status       NVARCHAR(10)  NOT NULL CONSTRAINT DF_restock_request_status     DEFAULT N'待审核',
    apply_time   DATETIME      NOT NULL CONSTRAINT DF_restock_request_apply_time DEFAULT GETDATE(),
    review_time  DATETIME      NULL,

    CONSTRAINT PK_restock_request           PRIMARY KEY (request_id),
    CONSTRAINT FK_restock_request_material  FOREIGN KEY (material_id)  REFERENCES dbo.material(material_id),
    CONSTRAINT FK_restock_request_applicant FOREIGN KEY (applicant_id) REFERENCES dbo.employee(employee_id),
    CONSTRAINT FK_restock_request_reviewer  FOREIGN KEY (reviewer_id)  REFERENCES dbo.employee(employee_id),

    CONSTRAINT CK_restock_request_quantity CHECK (quantity > 0),
    CONSTRAINT CK_restock_request_status   CHECK (status IN (N'待审核', N'已通过', N'已驳回')),

    /* ★ 审核留痕：已通过／已驳回的申请必须留下审核人与审核时间
          （与 orders 的「已取消必须留取消原因和时间」同一个思路） */
    CONSTRAINT CK_restock_request_review   CHECK (
        status = N'待审核'
     OR (reviewer_id IS NOT NULL AND review_time IS NOT NULL)
    )
);
GO

/* ------------------------------------------------------------
   4. 补货入库记录 restock_record
   ------------------------------------------------------------
   只有「已通过」的申请才会产生入库记录。
   与上表拆开，才能记录一次申请分批到货。
   ------------------------------------------------------------ */
CREATE TABLE dbo.restock_record (
    record_id   INT           IDENTITY(1,1) NOT NULL,
    request_id  INT           NOT NULL,
    material_id INT           NOT NULL,
    quantity    DECIMAL(10,2) NOT NULL,
    operator_id INT           NOT NULL,
    in_time     DATETIME      NOT NULL CONSTRAINT DF_restock_record_in_time DEFAULT GETDATE(),

    CONSTRAINT PK_restock_record          PRIMARY KEY (record_id),
    CONSTRAINT FK_restock_record_request  FOREIGN KEY (request_id)  REFERENCES dbo.restock_request(request_id),
    CONSTRAINT FK_restock_record_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id),
    CONSTRAINT FK_restock_record_operator FOREIGN KEY (operator_id) REFERENCES dbo.employee(employee_id),

    CONSTRAINT CK_restock_record_quantity CHECK (quantity > 0)
);
GO

/* ------------------------------------------------------------
   5. 损耗报损记录 loss_record
   ------------------------------------------------------------ */
CREATE TABLE dbo.loss_record (
    loss_id     INT           IDENTITY(1,1) NOT NULL,
    material_id INT           NOT NULL,
    batch_id    INT           NULL,                        -- 未启用批次管理时为空
    quantity    DECIMAL(10,2) NOT NULL,
    loss_type   NVARCHAR(10)  NOT NULL,
    reason      NVARCHAR(100) NULL,
    loss_amount DECIMAL(10,2) NOT NULL CONSTRAINT DF_loss_record_amount DEFAULT 0.00,
    handler_id  INT           NOT NULL,
    approver_id INT           NULL,                        -- 待复核时为空
    loss_time   DATETIME      NOT NULL CONSTRAINT DF_loss_record_time   DEFAULT GETDATE(),

    CONSTRAINT PK_loss_record          PRIMARY KEY (loss_id),
    CONSTRAINT FK_loss_record_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id),
    CONSTRAINT FK_loss_record_batch    FOREIGN KEY (batch_id)    REFERENCES dbo.material_batch(batch_id),
    CONSTRAINT FK_loss_record_handler  FOREIGN KEY (handler_id)  REFERENCES dbo.employee(employee_id),
    CONSTRAINT FK_loss_record_approver FOREIGN KEY (approver_id) REFERENCES dbo.employee(employee_id),

    CONSTRAINT CK_loss_record_type     CHECK (loss_type IN (N'过期', N'破损', N'制作损耗', N'盘点差异', N'操作失误')),
    CONSTRAINT CK_loss_record_quantity CHECK (quantity > 0),
    CONSTRAINT CK_loss_record_amount   CHECK (loss_amount >= 0),
    /* ★ 经办人不能自己复核自己 */
    CONSTRAINT CK_loss_record_reviewer CHECK (approver_id IS NULL OR approver_id <> handler_id)
);
GO

/* ------------------------------------------------------------
   6. 库存变动记录 inventory_log
   ------------------------------------------------------------
   【数量记法】带符号，不做「方向类型」字段 —— 符号本身就是方向：
     入库 / 恢复 → 正数
     出库 / 预扣 / 报损 → 负数
     盘点调整 → 可正可负（盘盈为正、盘亏为负）
   employee_id 与 order_id 都必须可空：
     下单预扣是系统行为，没有对应操作员工。
   ------------------------------------------------------------ */
CREATE TABLE dbo.inventory_log (
    log_id      INT           IDENTITY(1,1) NOT NULL,
    material_id INT           NOT NULL,
    batch_id    INT           NULL,
    change_type NVARCHAR(10)  NOT NULL,
    quantity    DECIMAL(10,2) NOT NULL,
    change_time DATETIME      NOT NULL CONSTRAINT DF_inventory_log_time DEFAULT GETDATE(),
    employee_id INT           NULL,
    order_id    INT           NULL,
    remark      NVARCHAR(100) NULL,

    CONSTRAINT PK_inventory_log           PRIMARY KEY (log_id),
    -- 注意：这里引用的不是 material，而是它的库存行，保证「有库存记录才能有流水」
    CONSTRAINT FK_inventory_log_inventory FOREIGN KEY (material_id) REFERENCES dbo.inventory(material_id),
    CONSTRAINT FK_inventory_log_batch     FOREIGN KEY (batch_id)    REFERENCES dbo.material_batch(batch_id),
    CONSTRAINT FK_inventory_log_employee  FOREIGN KEY (employee_id) REFERENCES dbo.employee(employee_id),
    CONSTRAINT FK_inventory_log_order     FOREIGN KEY (order_id)    REFERENCES dbo.orders(order_id),

    CONSTRAINT CK_inventory_log_type     CHECK (change_type IN (N'入库', N'出库', N'预扣', N'恢复', N'盘点调整', N'报损')),
    CONSTRAINT CK_inventory_log_quantity CHECK (quantity <> 0),
    /* ★ 符号与变动类型必须对得上 */
    CONSTRAINT CK_inventory_log_sign     CHECK (
        (change_type IN (N'入库', N'恢复')          AND quantity > 0)
     OR (change_type IN (N'出库', N'预扣', N'报损')  AND quantity < 0)
     OR (change_type = N'盘点调整')
    ),
    /* ★ 预扣／恢复由订单触发，必须能追溯到具体订单 */
    CONSTRAINT CK_inventory_log_order_link CHECK (
        change_type NOT IN (N'预扣', N'恢复') OR order_id IS NOT NULL
    )
);
GO

/* ------------------------------------------------------------
   7. 自检：六张表是否都已建好
   ------------------------------------------------------------ */
SELECT name AS 表名
FROM sys.tables
WHERE name IN ('inventory','material_batch','inventory_log',
               'loss_record','restock_request','restock_record')
ORDER BY name;
-- 期望：6 行
GO


/* ==========================================================
   ▼ 06  库存与损耗样例数据
   ========================================================== */
/* ============================================================
   第三周 · 数据脚本 06：库存、批次、流水、损耗与补货样例数据
   ------------------------------------------------------------
   负责人 ：组员 C（原分工为组员 B，分工调整后由 C 接手）
   数据库 ：HeyTeaStoreDB
   执行顺序：01 → 02 → 03 → 04 → 05 → 【06】 → 07 → 08
   依赖    ：需先执行 01（material）、03（employee、orders）、05（本域建表）
   数据来源：week2-relational-schema.md §2.7 / §2.8 / §2.13 / §2.14 / §2.16 / §2.17
   ------------------------------------------------------------
   【插入行数】inventory 18 / material_batch 12 / restock_request 8 /
             restock_record 5 / loss_record 8 / inventory_log 46
   ------------------------------------------------------------
   【本次加量的维度】原来批次 6 行、流水 19 行，且流水几乎全集中在 9/19—9/21。
     本次把库存侧的时间线也摊开到 2026-09-01 ~ 2026-09-26：
       · 批次   —— 6 行扩到 12 行，启用批次管理的原料从 4 种增到 7 种
                   （M001 绿妍茶叶、M006 千目抹茶粉、M013 西柚果粒 新增）；
       · 流水   —— 19 行扩到 46 行，覆盖入库 / 出库 / 报损 / 盘点调整 / 预扣 / 恢复
                   六种变动类型，跨三个自然周，可做「每日出入库趋势」统计；
       · 报损   —— 3 行扩到 8 行，每一行都在流水里有对应的报损记录（台账+流水双记）；
       · 补货   —— 申请 4 行扩到 8 行、入库记录 2 行扩到 5 行。
   ------------------------------------------------------------
   【插入顺序不能调】外码依赖如下：
     inventory        ← material
     material_batch   ← material
     restock_request  ← material、employee
     restock_record   ← restock_request、material、employee
     loss_record      ← material、material_batch、employee
     inventory_log    ← inventory、material_batch、employee、orders
   所以批次必须排在建表之后、流水之前。
   ------------------------------------------------------------
   【本批数据埋了三条可演示的业务线】
     1. 库存预警：芝士奶盖粉（原料 7）库存 260 < 安全库存 500，
        对应申请 2、8 两张「待审核」的补货申请。
     2. 预扣与恢复成对：订单 4、8 与三张新取消订单各留下一对
        「预扣 → 恢复」，可用来说清取消订单时的库存回滚。
     3. 台账与流水双记：报损同时写 loss_record（台账）和
        inventory_log（流水），两边数量、时间、经办人都对得上。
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
/* ------------------------------------------------------------
   1. 库存（18 行，每种原料一行）
   ------------------------------------------------------------
   material_id 是主码也是外码，不是自增列，直接指定值即可。
   数量与下面第 2 节的批次剩余量严格对得上（启用批次管理的 7 种原料）。
   ------------------------------------------------------------ */
INSERT INTO dbo.inventory (material_id, quantity, safety_stock, storage_location) VALUES
    ( 1,   4200.00,   500.00, N'干货架A'),
    ( 2,   3600.00,   500.00, N'干货架A'),
    ( 3,   5100.00,   500.00, N'干货架A'),
    ( 4,   2400.00,   400.00, N'干货架A'),
    ( 5,   1800.00,   300.00, N'干货架B'),
    ( 6,    900.00,   300.00, N'冷藏柜B'),
    ( 7,    260.00,   500.00, N'冷藏柜B'),
    ( 8,  12000.00,  3000.00, N'冷藏柜A'),
    ( 9,   4800.00,  1000.00, N'冷藏柜A'),
    (10,   5200.00,  1000.00, N'冷藏柜A'),
    (11,   3800.00,  1000.00, N'冷藏柜A'),
    (12,   4100.00,  1000.00, N'冷藏柜A'),
    (13,   1200.00,   500.00, N'冷藏柜A'),
    (14,   2500.00,   800.00, N'冷藏柜A'),
    (15,   6800.00,  2000.00, N'常温架C'),
    (16,   3200.00,   800.00, N'冷藏柜C'),
    (17,   1900.00,   600.00, N'常温架C'),
    (18,   5400.00,  1500.00, N'常温架C');
GO

/* ------------------------------------------------------------
   2. 原料批次（12 行，7 种原料）
   ------------------------------------------------------------
   这 12 行与上表的库存量是严格对得上的（§2.16 末尾的核对）：
     绿妍茶叶        4200.00 = 1400.00 + 2800.00
     千目抹茶粉        900.00 = 300.00 + 600.00
     芝士奶盖粉        260.00 = 260.00
     鲜牛乳        12000.00 = 12000.00
     草莓果肉        4800.00 = 1800.00 + 3000.00
     西柚果粒        1200.00 = 700.00 + 500.00
     黑糖珍珠        3200.00 = 3080.00 + 120.00
   ------------------------------------------------------------
   expire_time 的算法：未开封 = 入库时间 + shelf_life_days；
     已开封 = 开封时间 + opened_shelf_life_hours。
   ------------------------------------------------------------ */
SET IDENTITY_INSERT dbo.material_batch ON;

INSERT INTO dbo.material_batch
    (batch_id, material_id, batch_no, in_quantity, remaining_quantity,
     in_time, opened_time, expire_time, status)
VALUES
    ( 1,  7, 'B20260910007',   260.00,   260.00,
     '2026-09-10 09:00:00', '2026-09-21 08:00:00', '2026-09-21 12:00:00', N'已开封'),
    ( 2,  9, 'B20260919009',  4000.00,  1800.00,
     '2026-09-19 08:00:00', '2026-09-21 08:30:00', '2026-09-21 12:30:00', N'已开封'),
    ( 3,  9, 'B20260921009',  3000.00,  3000.00,
     '2026-09-21 07:30:00', NULL, '2026-09-24 07:30:00', N'在库'),
    ( 4, 16, 'B20260921016A',  3080.00,  3080.00,
     '2026-09-21 07:00:00', NULL, '2026-09-22 07:00:00', N'在库'),
    ( 5, 16, 'B20260921016B',   600.00,   120.00,
     '2026-09-21 07:00:00', '2026-09-21 09:00:00', '2026-09-21 11:00:00', N'已开封'),
    ( 6,  8, 'B20260921008', 15000.00, 12000.00,
     '2026-09-21 07:00:00', '2026-09-21 07:30:00', '2026-09-21 11:30:00', N'已开封'),
    ( 7,  1, 'B20260907001',  3000.00,  1400.00,
     '2026-09-07 07:00:00', NULL, '2028-02-29 07:00:00', N'在库'),
    ( 8,  1, 'B20260921001',  2800.00,  2800.00,
     '2026-09-21 07:00:00', NULL, '2028-03-14 07:00:00', N'在库'),
    ( 9,  6, 'B20260907006',  1200.00,   300.00,
     '2026-09-07 07:00:00', '2026-09-07 07:30:00', '2026-09-08 07:30:00', N'已开封'),
    (10,  6, 'B20260921006',   600.00,   600.00,
     '2026-09-21 07:00:00', NULL, '2027-03-20 07:00:00', N'在库'),
    (11, 13, 'B20260909013',  1500.00,   700.00,
     '2026-09-09 08:00:00', '2026-09-09 08:30:00', '2026-09-10 08:30:00', N'已开封'),
    (12, 13, 'B20260922013',   500.00,   500.00,
     '2026-09-22 08:00:00', NULL, '2026-09-27 08:00:00', N'在库');

SET IDENTITY_INSERT dbo.material_batch OFF;
GO

DBCC CHECKIDENT ('dbo.material_batch', RESEED, 12);
GO

/* ------------------------------------------------------------
   3. 补货申请（8 行，覆盖三种审核状态）
   ------------------------------------------------------------
   申请 2（芝士奶盖粉，9/20）与申请 8（芝士奶盖粉，9/26）都是「待审核」，
   对应库存预警那条业务线；申请 3 是「已驳回」的对照。
   ------------------------------------------------------------ */
SET IDENTITY_INSERT dbo.restock_request ON;

INSERT INTO dbo.restock_request
    (request_id, material_id, quantity, applicant_id, reviewer_id, status, apply_time, review_time)
VALUES
    ( 1, 15,  5000.00, 3,    1, N'已通过'  , '2026-09-10 09:30:00', '2026-09-10 10:00:00'),
    ( 2,  7,  2000.00, 3, NULL, N'待审核'  , '2026-09-20 14:00:00', NULL),
    ( 3,  9,  3000.00, 3,    1, N'已驳回'  , '2026-09-18 11:00:00', '2026-09-18 15:30:00'),
    ( 4,  1,  1500.00, 3,    1, N'已通过'  , '2026-09-11 09:00:00', '2026-09-11 09:30:00'),
    ( 5,  1,  3000.00, 3,    1, N'已通过'  , '2026-09-07 09:00:00', '2026-09-07 09:30:00'),
    ( 6,  6,  1200.00, 3,    1, N'已通过'  , '2026-09-07 09:10:00', '2026-09-07 09:40:00'),
    ( 7, 13,  1500.00, 3,    1, N'已通过'  , '2026-09-09 09:00:00', '2026-09-09 09:20:00'),
    ( 8,  7,  1500.00, 3, NULL, N'待审核'  , '2026-09-26 11:00:00', NULL);

SET IDENTITY_INSERT dbo.restock_request OFF;
GO

DBCC CHECKIDENT ('dbo.restock_request', RESEED, 8);
GO

/* ------------------------------------------------------------
   4. 补货入库记录（5 行）
   ------------------------------------------------------------
   只有「已通过」的申请才产生入库记录：申请 1、4、5、6、7 有，
   申请 2、8（待审核）和申请 3（已驳回）没有 —— 这是刻意留的对照。
   ------------------------------------------------------------ */
SET IDENTITY_INSERT dbo.restock_record ON;

INSERT INTO dbo.restock_record
    (record_id, request_id, material_id, quantity, operator_id, in_time)
VALUES
    ( 1,  1, 15,  5000.00, 3, '2026-09-10 10:30:00'),
    ( 2,  4,  1,  1500.00, 3, '2026-09-11 09:45:00'),
    ( 3,  5,  1,  3000.00, 3, '2026-09-07 09:45:00'),
    ( 4,  6,  6,  1200.00, 3, '2026-09-07 09:50:00'),
    ( 5,  7, 13,  1500.00, 3, '2026-09-09 09:35:00');

SET IDENTITY_INSERT dbo.restock_record OFF;
GO

DBCC CHECKIDENT ('dbo.restock_record', RESEED, 5);
GO

/* ------------------------------------------------------------
   5. 损耗报损（8 行）
   ------------------------------------------------------------
   loss_amount = 报损数量 × material.cost_price，逐行都对得上：
      50.00 × 1.40 =   70.00   （西柚果粒）
      20.00 × 0.90 =   18.00   （黑糖珍珠）
     120.00 × 1.50 =  180.00   （草莓果肉）
      30.00 × 2.00 =   60.00   （芝士奶盖粉）
      40.00 × 1.80 =   72.00   （葡萄果肉）
      60.00 × 1.50 =   90.00   （草莓果肉）
      80.00 × 0.90 =   72.00   （黑糖珍珠）
     120.00 × 1.40 =  168.00   （西柚果粒）
   经办人与复核人不能是同一人（CK_loss_record_reviewer）；
   第 3 条未复核，按规则允许 approver_id 为空。
   ------------------------------------------------------------ */
SET IDENTITY_INSERT dbo.loss_record ON;

INSERT INTO dbo.loss_record
    (loss_id, material_id, batch_id, quantity, loss_type, reason,
     loss_amount, handler_id, approver_id, loss_time)
VALUES
    ( 1, 13, NULL,  50.00, N'过期'   , N'临近保质期未售完，报损处理',
       70.00, 2,    3, '2026-09-20 18:00:00'),
    ( 2, 16, NULL,  20.00, N'盘点差异' , N'盘点实际少于账面，按差异报损',
       18.00, 3,    1, '2026-09-19 21:00:00'),
    ( 3,  9,    2, 120.00, N'过期'   , N'开封超过 4 小时未用完',
      180.00, 4, NULL, '2026-09-21 12:40:00'),
    ( 4,  7,    1,  30.00, N'制作损耗' , N'奶盖打发失败报废',
       60.00, 2,    3, '2026-09-11 15:20:00'),
    ( 5, 10, NULL,  40.00, N'破损'   , N'运输途中挤压破损',
       72.00, 3,    1, '2026-09-12 09:40:00'),
    ( 6,  9, NULL,  60.00, N'过期'   , N'当日未售完，闭店报损',
       90.00, 4,    3, '2026-09-14 20:10:00'),
    ( 7, 16,    5,  80.00, N'制作损耗' , N'珍珠煮制过量报废',
       72.00, 2,    1, '2026-09-22 21:30:00'),
    ( 8, 13, NULL, 120.00, N'过期'   , N'临期未售完，闭店报损',
      168.00, 3,    2, '2026-09-26 18:50:00');

SET IDENTITY_INSERT dbo.loss_record OFF;
GO

DBCC CHECKIDENT ('dbo.loss_record', RESEED, 8);
GO

/* ------------------------------------------------------------
   6. 库存变动流水（46 行，2026-09-01 ~ 2026-09-26）
   ------------------------------------------------------------
   数量带符号：入库/恢复为正，出库/预扣/报损为负，盘点调整可正可负。
   六种变动类型（入库/出库/预扣/恢复/盘点调整/报损）本次全部覆盖到。
   第 10 行往后是订单联动：10—14 预扣、15—16 恢复（订单 4 取消）、
   17—18 预扣后立刻恢复（订单 8 付款失败），19 为超时未用完报损；
   19 行之后的出库/报损/盘点调整是本次加量的部分。
   ------------------------------------------------------------ */
SET IDENTITY_INSERT dbo.inventory_log ON;

INSERT INTO dbo.inventory_log
    (log_id, material_id, batch_id, change_type, quantity, change_time,
     employee_id, order_id, remark)
VALUES
    (  1,  1, NULL, N'入库'   ,   4200.00, '2026-09-01 09:00:00',    3, NULL, N'初始入库'),
    (  2,  9, NULL, N'入库'   ,   5000.00, '2026-09-01 09:00:00',    3, NULL, N'初始入库'),
    (  3, 10, NULL, N'入库'   ,   5500.00, '2026-09-01 09:00:00',    3, NULL, N'初始入库'),
    (  4, 18, NULL, N'入库'   ,   6000.00, '2026-09-01 09:00:00',    3, NULL, N'初始入库'),
    (  5, 15, NULL, N'入库'   ,   5000.00, '2026-09-10 10:30:00',    3, NULL, N'补货入库（申请1）'),
    (  6,  1, NULL, N'入库'   ,   1500.00, '2026-09-11 09:45:00',    3, NULL, N'补货入库（申请4）'),
    (  7, 16, NULL, N'报损'   ,    -20.00, '2026-09-19 21:00:00',    3, NULL, N'盘点差异报损'),
    (  8, 17, NULL, N'盘点调整' ,     15.00, '2026-09-19 21:05:00',    3, NULL, N'盘点盘盈调整'),
    (  9, 13, NULL, N'报损'   ,    -50.00, '2026-09-20 18:00:00',    2, NULL, N'临近保质期报损'),
    ( 10,  9,    2, N'预扣'   ,    -80.00, '2026-09-21 10:28:00', NULL,    1, N'下单预扣'),
    ( 11, 10, NULL, N'预扣'   ,   -100.00, '2026-09-21 10:45:00', NULL,    2, N'下单预扣'),
    ( 12, 18, NULL, N'预扣'   ,    -60.00, '2026-09-21 10:45:00', NULL,    2, N'下单预扣'),
    ( 13,  6, NULL, N'预扣'   ,    -12.00, '2026-09-21 11:35:00', NULL,    4, N'下单预扣'),
    ( 14,  7,    1, N'预扣'   ,    -20.00, '2026-09-21 11:35:00', NULL,    4, N'下单预扣'),
    ( 15,  6, NULL, N'恢复'   ,     12.00, '2026-09-21 11:50:00', NULL,    4, N'取消订单恢复'),
    ( 16,  7,    1, N'恢复'   ,     20.00, '2026-09-21 11:50:00', NULL,    4, N'取消订单恢复'),
    ( 17,  1, NULL, N'预扣'   ,     -6.00, '2026-09-21 12:30:00', NULL,    8, N'下单预扣'),
    ( 18,  1, NULL, N'恢复'   ,      6.00, '2026-09-21 12:31:00', NULL,    8, N'付款失败取消恢复'),
    ( 19,  9,    2, N'报损'   ,   -120.00, '2026-09-21 12:40:00',    4, NULL, N'开封超时未用完报损'),
    ( 20,  1, NULL, N'入库'   ,   3000.00, '2026-09-07 09:45:00',    3, NULL, N'补货入库（申请5）'),
    ( 21,  6, NULL, N'入库'   ,   1200.00, '2026-09-07 09:50:00',    3, NULL, N'补货入库（申请6）'),
    ( 22, 13, NULL, N'入库'   ,   1500.00, '2026-09-09 09:35:00',    3, NULL, N'补货入库（申请7）'),
    ( 23,  1, NULL, N'入库'   ,    800.00, '2026-09-21 10:20:00',    3, NULL, N'零星补货入库'),
    ( 24, 13, NULL, N'入库'   ,    500.00, '2026-09-22 08:10:00',    3, NULL, N'零星补货入库'),
    ( 25,  1, NULL, N'出库'   ,   -420.00, '2026-09-08 21:00:00',    2, NULL, N'当日领用出库'),
    ( 26,  8, NULL, N'出库'   ,  -1600.00, '2026-09-11 21:00:00',    2, NULL, N'当日领用出库'),
    ( 27, 10, NULL, N'出库'   ,   -680.00, '2026-09-13 21:00:00',    4, NULL, N'当日领用出库'),
    ( 28, 11, NULL, N'出库'   ,   -540.00, '2026-09-16 21:00:00',    2, NULL, N'当日领用出库'),
    ( 29,  7,    1, N'出库'   ,   -180.00, '2026-09-18 21:00:00',    4, NULL, N'当日领用出库'),
    ( 30, 16, NULL, N'出库'   ,   -760.00, '2026-09-23 21:00:00',    2, NULL, N'当日领用出库'),
    ( 31, 18, NULL, N'出库'   ,   -900.00, '2026-09-25 21:00:00',    4, NULL, N'当日领用出库'),
    ( 32,  9, NULL, N'出库'   ,   -820.00, '2026-09-26 21:00:00',    2, NULL, N'当日领用出库'),
    ( 33,  7,    1, N'报损'   ,    -30.00, '2026-09-11 15:20:00',    2, NULL, N'奶盖打发失败报损'),
    ( 34, 10, NULL, N'报损'   ,    -40.00, '2026-09-12 09:40:00',    3, NULL, N'运输挤压破损报损'),
    ( 35,  9, NULL, N'报损'   ,    -60.00, '2026-09-14 20:10:00',    4, NULL, N'当日未售完报损'),
    ( 36, 16,    5, N'报损'   ,    -80.00, '2026-09-22 21:30:00',    2, NULL, N'珍珠煮制过量报损'),
    ( 37, 13, NULL, N'报损'   ,   -120.00, '2026-09-26 18:50:00',    3, NULL, N'临期未售完报损'),
    ( 38,  3, NULL, N'盘点调整' ,    -90.00, '2026-09-12 22:00:00',    3, NULL, N'盘点盘亏调整'),
    ( 39, 15, NULL, N'盘点调整' ,    120.00, '2026-09-19 22:00:00',    3, NULL, N'盘点盘盈调整'),
    ( 40,  6, NULL, N'盘点调整' ,    -35.00, '2026-09-26 22:00:00',    3, NULL, N'盘点盘亏调整'),
    ( 41,  8, NULL, N'预扣'   ,    -71.00, '2026-09-13 12:48:00', NULL,   21, N'下单预扣'),
    ( 42,  8, NULL, N'恢复'   ,     71.00, '2026-09-13 13:07:00', NULL,   21, N'取消订单恢复'),
    ( 43,  1, NULL, N'预扣'   ,    -65.00, '2026-09-20 11:57:00', NULL,   32, N'下单预扣'),
    ( 44,  1, NULL, N'恢复'   ,     65.00, '2026-09-20 12:08:00', NULL,   32, N'取消订单恢复'),
    ( 45,  1, NULL, N'预扣'   ,    -62.00, '2026-09-24 09:07:00', NULL,   36, N'下单预扣'),
    ( 46,  1, NULL, N'恢复'   ,     62.00, '2026-09-24 09:26:00', NULL,   36, N'取消订单恢复');

SET IDENTITY_INSERT dbo.inventory_log OFF;
GO

DBCC CHECKIDENT ('dbo.inventory_log', RESEED, 46);
GO

/* ============================================================
   7. 自检（跑完看一眼，四段都应该符合预期）
   ============================================================ */

-- 自检 1：插入行数
SELECT 'inventory'       AS 表名, COUNT(*) AS 行数 FROM dbo.inventory
UNION ALL SELECT 'material_batch',  COUNT(*) FROM dbo.material_batch
UNION ALL SELECT 'restock_request', COUNT(*) FROM dbo.restock_request
UNION ALL SELECT 'restock_record',  COUNT(*) FROM dbo.restock_record
UNION ALL SELECT 'loss_record',     COUNT(*) FROM dbo.loss_record
UNION ALL SELECT 'inventory_log',   COUNT(*) FROM dbo.inventory_log;
-- 期望：18 / 12 / 8 / 5 / 8 / 46

-- 自检 2：批次剩余量之和 = 库存量（第二周 §2.16 末尾的核对）
-- 期望：返回 0 行；有任何一行说明对不上。
-- 注：只覆盖启用了批次管理的 7 种原料，未启用批次管理的原料不参与这条校验。
SELECT i.material_id, m.material_name, i.quantity AS 库存量,
       SUM(b.remaining_quantity) AS 批次剩余合计
FROM dbo.inventory i
JOIN dbo.material m  ON m.material_id = i.material_id
JOIN dbo.material_batch b ON b.material_id = i.material_id
GROUP BY i.material_id, m.material_name, i.quantity
HAVING i.quantity <> SUM(b.remaining_quantity);
GO

-- 自检 3：低于安全库存的原料（第四周做库存预警视图要用）
SELECT m.material_code, m.material_name, i.quantity AS 当前库存,
       i.safety_stock AS 安全库存, i.safety_stock - i.quantity AS 缺口
FROM dbo.inventory i
JOIN dbo.material m ON m.material_id = i.material_id
WHERE i.quantity < i.safety_stock;
-- 期望：只有芝士奶盖粉（M007）一行，缺口 240.00

-- 自检 4：订单联动的预扣／恢复是否成对
-- 期望：只有「已取消」的订单会同时出现预扣与恢复，且两者相加为 0；
--       其余订单只有预扣（原料真被用掉了，不该回滚）。
SELECT o.order_id, o.order_no, o.status,
       SUM(CASE WHEN l.change_type = N'预扣' THEN l.quantity ELSE 0 END) AS 预扣合计,
       SUM(CASE WHEN l.change_type = N'恢复' THEN l.quantity ELSE 0 END) AS 恢复合计
FROM dbo.orders o
JOIN dbo.inventory_log l ON l.order_id = o.order_id
GROUP BY o.order_id, o.order_no, o.status
ORDER BY o.order_id;
GO

-- 自检 5：每日出入库趋势 —— 验证流水的时间线真的摊开了
SELECT CONVERT(varchar(10), change_time, 120) AS 日期,
       SUM(CASE WHEN quantity > 0 THEN quantity ELSE 0 END) AS 入库合计,
       SUM(CASE WHEN quantity < 0 THEN -quantity ELSE 0 END) AS 出库合计,
       COUNT(*) AS 流水笔数
FROM dbo.inventory_log
GROUP BY CONVERT(varchar(10), change_time, 120)
ORDER BY 日期;
GO

/* ------------------------------------------------------------
   自检 6：约束是否真的在拦（把注释去掉逐条试，都应该报错）
   ------------------------------------------------------------ */

-- ① 检查约束拦截：批次剩余量超过入库量
-- INSERT INTO dbo.material_batch (material_id, batch_no, in_quantity, remaining_quantity, expire_time)
-- VALUES (1, 'B-TEST-1', 100.00, 200.00, '2026-12-31 00:00:00');
-- 期望：违反 CK_material_batch_remain

-- ② 检查约束拦截：状态是「已开封」却没写开封时间
-- INSERT INTO dbo.material_batch (material_id, batch_no, in_quantity, expire_time, status)
-- VALUES (1, 'B-TEST-2', 100.00, '2026-12-31 00:00:00', N'已开封');
-- 期望：违反 CK_material_batch_opened

-- ③ 检查约束拦截：预扣却记成正数（符号与类型对不上）
-- INSERT INTO dbo.inventory_log (material_id, change_type, quantity, order_id)
-- VALUES (1, N'预扣', 50.00, 1);
-- 期望：违反 CK_inventory_log_sign

-- ④ 检查约束拦截：已通过的补货申请没有审核留痕
-- INSERT INTO dbo.restock_request (material_id, quantity, applicant_id, status)
-- VALUES (1, 100.00, 3, N'已通过');
-- 期望：违反 CK_restock_request_review

-- ⑤ 外码拦截：库存流水引用不存在的订单
-- INSERT INTO dbo.inventory_log (material_id, change_type, quantity, order_id)
-- VALUES (1, N'预扣', -1.00, 9999);
-- 期望：违反 FK_inventory_log_order
-- 测试完记得删掉：DELETE FROM dbo.inventory_log WHERE remark LIKE N'%TEST%';
GO


/* ==========================================================
   ▼ 07  CRUD：商品 / 订单 / 库存三段
   ========================================================== */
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
GO


/* ==========================================================
   ▼ 08  验证查询：齐全性 / 外码 / 业务 / 约束 / 自洽
   ========================================================== */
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
GO

