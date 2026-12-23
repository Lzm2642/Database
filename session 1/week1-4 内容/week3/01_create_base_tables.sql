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
