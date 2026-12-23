-- 03_create_business_tables.sql
-- 创建业务表（spec/option/product_spec_price/recipe/inventory/orders/order_item/restock_request/restock_record/material_batch/inventory_log/loss_record）
-- 说明：本脚本只建表，包含主键、唯一约束、默认值和基础 CHECK；外键与业务约束统一在 04_add_constraints.sql 中追加
SET NOCOUNT ON;

USE [HeyTeaStoreDB];
GO

BEGIN TRY
	----------------------------------------------------------------
	-- 商品规格表 spec（定制维度：杯型/温度/甜度/加料）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.spec', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.spec
		(
			spec_id INT IDENTITY(1,1) PRIMARY KEY,
			spec_name NVARCHAR(20) NOT NULL,
			CONSTRAINT UQ_spec_spec_name UNIQUE (spec_name)
		);
	END

	----------------------------------------------------------------
	-- 商品定制选项表 option（每个规格下的具体选项，默认加价）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.[option]', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.[option]
		(
			option_id INT IDENTITY(1,1) PRIMARY KEY,
			spec_id INT NOT NULL,               -- FK → spec(spec_id)，见 04
			option_name NVARCHAR(20) NOT NULL,
			price_adjust DECIMAL(10,2) NOT NULL CONSTRAINT DF_option_price_adjust DEFAULT (0.00),
			CONSTRAINT UQ_option_spec_name UNIQUE (spec_id, option_name),
			CONSTRAINT CHK_option_price_adjust_nonneg CHECK (price_adjust >= 0)
		);
	END

	----------------------------------------------------------------
	-- 商品规格定价表 product_spec_price（商品在某选项上的加价，覆盖 option 默认值）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.product_spec_price', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.product_spec_price
		(
			price_id INT IDENTITY(1,1) PRIMARY KEY,
			product_id INT NOT NULL,            -- FK → product(product_id)，见 04
			option_id INT NOT NULL,             -- FK → option(option_id)，见 04
			price_adjust DECIMAL(10,2) NOT NULL CONSTRAINT DF_product_spec_price_price_adjust DEFAULT (0.00),
			CONSTRAINT UQ_product_spec_price_product_option UNIQUE (product_id, option_id),
			CONSTRAINT CHK_product_spec_price_price_adjust_nonneg CHECK (price_adjust >= 0)
		);
	END

	----------------------------------------------------------------
	-- 商品配方表 recipe（商品与原料的用量关系，quantity 为单杯中杯用量）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.recipe', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.recipe
		(
			recipe_id INT IDENTITY(1,1) PRIMARY KEY,
			product_id INT NOT NULL,            -- FK → product(product_id)，见 04
			material_id INT NOT NULL,           -- FK → material(material_id)，见 04
			quantity DECIMAL(10,3) NOT NULL,
			CONSTRAINT UQ_recipe_product_material UNIQUE (product_id, material_id),
			CONSTRAINT CHK_recipe_quantity_positive CHECK (quantity > 0)
		);
	END

	----------------------------------------------------------------
	-- 库存表 inventory（一种原料一行当前库存，material_id 即主键）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.inventory', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.inventory
		(
			material_id INT PRIMARY KEY,        -- FK → material(material_id)，见 04
			quantity DECIMAL(10,2) NOT NULL CONSTRAINT DF_inventory_quantity DEFAULT (0.00),
			safety_stock DECIMAL(10,2) NOT NULL CONSTRAINT DF_inventory_safety_stock DEFAULT (0.00),
			storage_location NVARCHAR(30) NULL,
			CONSTRAINT CHK_inventory_quantity_nonneg CHECK (quantity >= 0),
			CONSTRAINT CHK_inventory_safety_stock_nonneg CHECK (safety_stock >= 0)
		);
	END

	----------------------------------------------------------------
	-- 原料批次表 material_batch（批次、开封时间与效期）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.material_batch', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.material_batch
		(
			batch_id INT IDENTITY(1,1) PRIMARY KEY,
			material_id INT NOT NULL,           -- FK → material(material_id)，见 04
			batch_no VARCHAR(30) NOT NULL,
			in_quantity DECIMAL(10,2) NOT NULL,
			remaining_quantity DECIMAL(10,2) NOT NULL CONSTRAINT DF_material_batch_remaining_quantity DEFAULT (0.00),
			in_time DATETIME NOT NULL CONSTRAINT DF_material_batch_in_time DEFAULT (GETDATE()),
			opened_time DATETIME NULL,
			expire_time DATETIME NOT NULL,
			status NVARCHAR(10) NOT NULL CONSTRAINT DF_material_batch_status DEFAULT (N'在库'),
			CONSTRAINT UQ_material_batch_batch_no UNIQUE (batch_no),
			CONSTRAINT CHK_material_batch_in_quantity_positive CHECK (in_quantity > 0),
			CONSTRAINT CHK_material_batch_remaining_quantity_nonneg CHECK (remaining_quantity >= 0),
			CONSTRAINT CHK_material_batch_status CHECK (status IN (N'在库', N'已开封', N'已用完', N'已报损'))
		);
	END

	----------------------------------------------------------------
	-- 订单表 orders
	-- 到店订单：order_type = 'STORE'，platform_id 为空
	-- 外卖订单：order_type = 'DELIVERY'，platform_id 非空
	--（该联动规则用 CHECK 约束实现，见 04_add_constraints.sql）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.orders', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.orders
		(
			order_id INT IDENTITY(1,1) PRIMARY KEY,
			order_no VARCHAR(20) NOT NULL,
			pickup_no VARCHAR(10) NULL,         -- 取餐号（到店有，外卖为空）
			member_id INT NULL,                 -- FK → member(member_id)，非会员为空，见 04
			order_type NVARCHAR(10) NOT NULL,   -- STORE=到店，DELIVERY=外卖
			platform_id INT NULL,               -- FK → delivery_platform(platform_id)，仅外卖，见 04
			platform_order_no VARCHAR(40) NULL, -- 外卖平台订单号（仅外卖）
			delivery_status NVARCHAR(10) NULL,  -- 配送状态（仅外卖）
			amount DECIMAL(10,2) NOT NULL CONSTRAINT DF_orders_amount DEFAULT (0.00),
			payment_method NVARCHAR(10) NULL,   -- 付款失败为空
			pay_time DATETIME NULL,
			status NVARCHAR(10) NOT NULL CONSTRAINT DF_orders_status DEFAULT (N'排队中'),
			order_time DATETIME NOT NULL CONSTRAINT DF_orders_order_time DEFAULT (GETDATE()),
			make_start_time DATETIME NULL,
			finish_time DATETIME NULL,
			pickup_time DATETIME NULL,
			cancel_reason NVARCHAR(50) NULL,
			cancel_time DATETIME NULL,
			refund_amount DECIMAL(10,2) NULL,
			remark NVARCHAR(100) NULL,
			CONSTRAINT UQ_orders_order_no UNIQUE (order_no),
			CONSTRAINT CHK_orders_order_type CHECK (order_type IN (N'STORE', N'DELIVERY')),
			CONSTRAINT CHK_orders_amount_nonneg CHECK (amount >= 0),
			CONSTRAINT CHK_orders_status CHECK (status IN (N'排队中', N'制作中', N'已完成', N'已取消')),
			CONSTRAINT CHK_orders_delivery_status CHECK (delivery_status IS NULL OR delivery_status IN (N'待配送', N'配送中', N'已送达')),
			CONSTRAINT CHK_orders_payment_method CHECK (payment_method IS NULL OR payment_method IN (N'微信', N'支付宝', N'现金')),
			CONSTRAINT CHK_orders_refund_amount_nonneg CHECK (refund_amount IS NULL OR refund_amount >= 0)
		);
	END

	----------------------------------------------------------------
	-- 订单明细表 order_item（unit_price 为下单时单价快照，含规格/加料加价）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.order_item', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.order_item
		(
			order_item_id INT IDENTITY(1,1) PRIMARY KEY,
			order_id INT NOT NULL,              -- FK → orders(order_id)，见 04
			product_id INT NOT NULL,            -- FK → product(product_id)，见 04
			quantity INT NOT NULL CONSTRAINT DF_order_item_quantity DEFAULT (1),
			unit_price DECIMAL(10,2) NOT NULL,
			customization NVARCHAR(100) NULL,   -- 杯型/温度/甜度组合，如“中杯·少冰·半糖”
			CONSTRAINT CHK_order_item_quantity_positive CHECK (quantity > 0),
			CONSTRAINT CHK_order_item_unit_price_nonneg CHECK (unit_price >= 0)
		);
	END

	----------------------------------------------------------------
	-- 补货申请表 restock_request
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.restock_request', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.restock_request
		(
			request_id INT IDENTITY(1,1) PRIMARY KEY,
			material_id INT NOT NULL,           -- FK → material(material_id)，见 04
			quantity DECIMAL(10,2) NOT NULL,
			applicant_id INT NOT NULL,          -- FK → employee(employee_id)（申请人/库管员），见 04
			reviewer_id INT NULL,               -- FK → employee(employee_id)（审核人/店长），见 04
			status NVARCHAR(10) NOT NULL CONSTRAINT DF_restock_request_status DEFAULT (N'待审核'),
			apply_time DATETIME NOT NULL CONSTRAINT DF_restock_request_apply_time DEFAULT (GETDATE()),
			review_time DATETIME NULL,
			CONSTRAINT CHK_restock_request_quantity_positive CHECK (quantity > 0),
			CONSTRAINT CHK_restock_request_status CHECK (status IN (N'待审核', N'已通过', N'已驳回'))
		);
	END

	----------------------------------------------------------------
	-- 补货入库记录表 restock_record（仅“已通过”的补货申请产生入库记录）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.restock_record', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.restock_record
		(
			record_id INT IDENTITY(1,1) PRIMARY KEY,
			request_id INT NOT NULL,            -- FK → restock_request(request_id)，见 04
			material_id INT NOT NULL,           -- FK → material(material_id)，见 04
			quantity DECIMAL(10,2) NOT NULL,
			operator_id INT NOT NULL,           -- FK → employee(employee_id)（入库操作员），见 04
			in_time DATETIME NOT NULL CONSTRAINT DF_restock_record_in_time DEFAULT (GETDATE()),
			CONSTRAINT CHK_restock_record_quantity_positive CHECK (quantity > 0)
		);
	END

	----------------------------------------------------------------
	-- 库存变动记录表 inventory_log（入库/出库/预扣/恢复/盘点调整/报损流水）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.inventory_log', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.inventory_log
		(
			log_id INT IDENTITY(1,1) PRIMARY KEY,
			material_id INT NOT NULL,           -- FK → inventory(material_id)，见 04
			batch_id INT NULL,                  -- FK → material_batch(batch_id)，未启用批次管理为空，见 04
			change_type NVARCHAR(10) NOT NULL,  -- 入库/出库/预扣/恢复/盘点调整/报损
			quantity DECIMAL(10,2) NOT NULL,    -- 入库/恢复为正，出库/预扣/报损为负
			change_time DATETIME NOT NULL CONSTRAINT DF_inventory_log_change_time DEFAULT (GETDATE()),
			employee_id INT NULL,               -- FK → employee(employee_id)，系统预扣为空，见 04
			order_id INT NULL,                  -- FK → orders(order_id)，预扣/恢复可追溯，见 04
			remark NVARCHAR(100) NULL,
			CONSTRAINT CHK_inventory_log_change_type CHECK (change_type IN (N'入库', N'出库', N'预扣', N'恢复', N'盘点调整', N'报损')),
			CONSTRAINT CHK_inventory_log_quantity_nonzero CHECK (quantity <> 0)
		);
	END

	----------------------------------------------------------------
	-- 损耗报损记录表 loss_record（报损/损耗台账，与 inventory_log 只记数量分开）
	----------------------------------------------------------------
	IF OBJECT_ID(N'dbo.loss_record', N'U') IS NULL
	BEGIN
		CREATE TABLE dbo.loss_record
		(
			loss_id INT IDENTITY(1,1) PRIMARY KEY,
			material_id INT NOT NULL,           -- FK → material(material_id)，见 04
			batch_id INT NULL,                  -- FK → material_batch(batch_id)，见 04
			quantity DECIMAL(10,2) NOT NULL,
			loss_type NVARCHAR(10) NOT NULL,    -- 过期/破损/制作损耗/盘点差异/操作失误
			reason NVARCHAR(100) NULL,
			loss_amount DECIMAL(10,2) NOT NULL CONSTRAINT DF_loss_record_loss_amount DEFAULT (0.00),
			handler_id INT NOT NULL,            -- FK → employee(employee_id)（经办人），见 04
			approver_id INT NULL,               -- FK → employee(employee_id)（复核人），见 04
			loss_time DATETIME NOT NULL CONSTRAINT DF_loss_record_loss_time DEFAULT (GETDATE()),
			CONSTRAINT CHK_loss_record_quantity_positive CHECK (quantity > 0),
			CONSTRAINT CHK_loss_record_loss_type CHECK (loss_type IN (N'过期', N'破损', N'制作损耗', N'盘点差异', N'操作失误')),
			CONSTRAINT CHK_loss_record_loss_amount_nonneg CHECK (loss_amount >= 0)
		);
	END
END TRY
BEGIN CATCH
	THROW;
END CATCH;
GO
