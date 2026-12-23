-- 04_add_constraints.sql
-- 为业务表追加外键约束与业务约束（与 03_create_business_tables.sql 配套，在 01/02/03 之后执行）
-- 外键引用关系按 week2 关系模式“表间关系与外码汇总”，全部引用被引用表主键
SET NOCOUNT ON;
-- 过滤唯一索引要求以下 SET 选项为 ON（SSMS 默认已开启，sqlcmd 执行需显式设置）
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;

USE [HeyTeaStoreDB];
GO

BEGIN TRY
	----------------------------------------------------------------
	-- 一、外键约束（25 个）
	----------------------------------------------------------------

	-- 规格与定制
	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_option_spec')
		ALTER TABLE dbo.[option] ADD CONSTRAINT FK_option_spec FOREIGN KEY (spec_id) REFERENCES dbo.spec(spec_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_product_spec_price_product')
		ALTER TABLE dbo.product_spec_price ADD CONSTRAINT FK_product_spec_price_product FOREIGN KEY (product_id) REFERENCES dbo.product(product_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_product_spec_price_option')
		ALTER TABLE dbo.product_spec_price ADD CONSTRAINT FK_product_spec_price_option FOREIGN KEY (option_id) REFERENCES dbo.[option](option_id);

	-- 配方
	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_recipe_product')
		ALTER TABLE dbo.recipe ADD CONSTRAINT FK_recipe_product FOREIGN KEY (product_id) REFERENCES dbo.product(product_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_recipe_material')
		ALTER TABLE dbo.recipe ADD CONSTRAINT FK_recipe_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id);

	-- 库存与批次
	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_inventory_material')
		ALTER TABLE dbo.inventory ADD CONSTRAINT FK_inventory_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_material_batch_material')
		ALTER TABLE dbo.material_batch ADD CONSTRAINT FK_material_batch_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id);

	-- 库存变动记录
	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_inventory_log_inventory')
		ALTER TABLE dbo.inventory_log ADD CONSTRAINT FK_inventory_log_inventory FOREIGN KEY (material_id) REFERENCES dbo.inventory(material_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_inventory_log_batch')
		ALTER TABLE dbo.inventory_log ADD CONSTRAINT FK_inventory_log_batch FOREIGN KEY (batch_id) REFERENCES dbo.material_batch(batch_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_inventory_log_employee')
		ALTER TABLE dbo.inventory_log ADD CONSTRAINT FK_inventory_log_employee FOREIGN KEY (employee_id) REFERENCES dbo.employee(employee_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_inventory_log_orders')
		ALTER TABLE dbo.inventory_log ADD CONSTRAINT FK_inventory_log_orders FOREIGN KEY (order_id) REFERENCES dbo.orders(order_id);

	-- 损耗报损
	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_loss_record_material')
		ALTER TABLE dbo.loss_record ADD CONSTRAINT FK_loss_record_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_loss_record_batch')
		ALTER TABLE dbo.loss_record ADD CONSTRAINT FK_loss_record_batch FOREIGN KEY (batch_id) REFERENCES dbo.material_batch(batch_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_loss_record_handler')
		ALTER TABLE dbo.loss_record ADD CONSTRAINT FK_loss_record_handler FOREIGN KEY (handler_id) REFERENCES dbo.employee(employee_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_loss_record_approver')
		ALTER TABLE dbo.loss_record ADD CONSTRAINT FK_loss_record_approver FOREIGN KEY (approver_id) REFERENCES dbo.employee(employee_id);

	-- 订单
	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_orders_member')
		ALTER TABLE dbo.orders ADD CONSTRAINT FK_orders_member FOREIGN KEY (member_id) REFERENCES dbo.[member](member_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_orders_platform')
		ALTER TABLE dbo.orders ADD CONSTRAINT FK_orders_platform FOREIGN KEY (platform_id) REFERENCES dbo.delivery_platform(platform_id);

	-- 订单明细
	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_order_item_orders')
		ALTER TABLE dbo.order_item ADD CONSTRAINT FK_order_item_orders FOREIGN KEY (order_id) REFERENCES dbo.orders(order_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_order_item_product')
		ALTER TABLE dbo.order_item ADD CONSTRAINT FK_order_item_product FOREIGN KEY (product_id) REFERENCES dbo.product(product_id);

	-- 补货申请
	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_restock_request_material')
		ALTER TABLE dbo.restock_request ADD CONSTRAINT FK_restock_request_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_restock_request_applicant')
		ALTER TABLE dbo.restock_request ADD CONSTRAINT FK_restock_request_applicant FOREIGN KEY (applicant_id) REFERENCES dbo.employee(employee_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_restock_request_reviewer')
		ALTER TABLE dbo.restock_request ADD CONSTRAINT FK_restock_request_reviewer FOREIGN KEY (reviewer_id) REFERENCES dbo.employee(employee_id);

	-- 补货入库
	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_restock_record_request')
		ALTER TABLE dbo.restock_record ADD CONSTRAINT FK_restock_record_request FOREIGN KEY (request_id) REFERENCES dbo.restock_request(request_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_restock_record_material')
		ALTER TABLE dbo.restock_record ADD CONSTRAINT FK_restock_record_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id);

	IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_restock_record_operator')
		ALTER TABLE dbo.restock_record ADD CONSTRAINT FK_restock_record_operator FOREIGN KEY (operator_id) REFERENCES dbo.employee(employee_id);

	----------------------------------------------------------------
	-- 二、业务约束
	----------------------------------------------------------------

	-- 到店/外卖订单联动规则（第三周分工关键规则）：
	-- 到店订单 order_type = 'STORE' 时，platform_id 必须为空；
	-- 外卖订单 order_type = 'DELIVERY' 时，platform_id 必须非空。
	IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CHK_orders_order_type_platform')
		ALTER TABLE dbo.orders ADD CONSTRAINT CHK_orders_order_type_platform CHECK
			((order_type = N'STORE' AND platform_id IS NULL)
			  OR (order_type = N'DELIVERY' AND platform_id IS NOT NULL));

	-- 取餐号只用于到店订单（外卖单不占用取餐号）
	IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CHK_orders_pickup_no_store_only')
		ALTER TABLE dbo.orders ADD CONSTRAINT CHK_orders_pickup_no_store_only CHECK
			(pickup_no IS NULL OR order_type = N'STORE');

	-- 配送相关字段只用于外卖订单
	IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CHK_orders_delivery_fields_delivery_only')
		ALTER TABLE dbo.orders ADD CONSTRAINT CHK_orders_delivery_fields_delivery_only CHECK
			((platform_order_no IS NULL OR order_type = N'DELIVERY')
			  AND (delivery_status IS NULL OR order_type = N'DELIVERY'));

	-- 库存变动方向规则：入库/恢复为正，出库/预扣/报损为负，盘点调整可正可负
	IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CHK_inventory_log_type_quantity_direction')
		ALTER TABLE dbo.inventory_log ADD CONSTRAINT CHK_inventory_log_type_quantity_direction CHECK
			((change_type IN (N'入库', N'恢复') AND quantity > 0)
			  OR (change_type IN (N'出库', N'预扣', N'报损') AND quantity < 0)
			  OR change_type = N'盘点调整');

	----------------------------------------------------------------
	-- 三、可空候选码的唯一索引
	-- SQL Server 的 UNIQUE 约束最多只允许一行 NULL，而外卖订单的取餐号、到店订单的平台订单号
	-- 都应是“空但多行”，所以对非空值做唯一约束（过滤唯一索引）
	----------------------------------------------------------------
	IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UQ_orders_pickup_no')
		CREATE UNIQUE NONCLUSTERED INDEX UQ_orders_pickup_no
			ON dbo.orders(pickup_no) WHERE pickup_no IS NOT NULL;

	IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UQ_orders_platform_order_no')
		CREATE UNIQUE NONCLUSTERED INDEX UQ_orders_platform_order_no
			ON dbo.orders(platform_order_no) WHERE platform_order_no IS NOT NULL;
END TRY
BEGIN CATCH
	THROW;
END CATCH;
GO
