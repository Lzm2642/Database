/* 第六周回归：三类查询、15项写入正反例、12项业务数字与原表行数。
   运行前提：v1.0基线；用sqlcmd -d选择目标库，不在脚本中切换数据库。
   测试失败抛错，配合-b非零退出。请优先在独立副本运行。
   各写用例独立事务且全部回滚；结果使用表变量，不受触发器ROLLBACK影响。
   角色授权及26条权限用例另运行role_w6.sql，本脚本不冒充权限验证。
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT OFF;
IF (DB_NAME()<>N'HeyTeaStoreDB' AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]%') OR @@TRANCOUNT<>0
    THROW 50020, N'须在HeyTeaStoreDB或其专用副本中，以无外层事务连接运行。', 1;
IF (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0)<>19
 OR (SELECT COUNT(*) FROM sys.key_constraints WHERE type='PK')<>19
 OR (SELECT COUNT(*) FROM sys.foreign_keys)<>28
 OR (SELECT COUNT(*) FROM sys.key_constraints WHERE type='UQ')<>13
 OR (SELECT COUNT(*) FROM sys.check_constraints)<>47
 OR (SELECT COUNT(*) FROM sys.default_constraints)<>24
 OR (SELECT COUNT(*) FROM sys.indexes WHERE is_unique=1 AND has_filter=1
     AND object_id IN(SELECT object_id FROM sys.tables WHERE is_ms_shipped=0))<>3
 OR (SELECT COUNT(*) FROM sys.views WHERE is_ms_shipped=0)<>4
 OR (SELECT COUNT(*) FROM sys.triggers WHERE parent_class=1 AND is_ms_shipped=0)<>3
 OR EXISTS(SELECT 1 FROM sys.triggers WHERE parent_class=1 AND is_disabled=1)
 OR EXISTS(SELECT 1 FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1)
 OR EXISTS(SELECT 1 FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1)
    THROW 50020, N'v1.0结构指纹或对象启用/可信状态不符合前提。', 1;
IF OBJECT_ID(N'dbo.trg_inv_batch_consistency',N'TR') IS NULL
 OR OBJECT_ID(N'dbo.trg_material_new_inventory',N'TR') IS NULL
 OR OBJECT_ID(N'dbo.trg_restore_requires_hold',N'TR') IS NULL
    THROW 50020, N'缺少v1.0关键触发器。', 1;

PRINT N'【第1节】三类业务查询';
SELECT COUNT(*) AS 订单明细行数 FROM dbo.v_order_detail;
SELECT * FROM dbo.v_product_sales ORDER BY 销量 DESC,销售额 DESC;
SELECT * FROM dbo.v_inventory_status ORDER BY 缺口 DESC;

DECLARE @cases TABLE(id int PRIMARY KEY,title nvarchar(80),expected_error int,stmt nvarchar(max));
DECLARE @results TABLE(id int,title nvarchar(80),expected_error int,actual_error int,passed bit,message nvarchar(1000));
INSERT @cases VALUES
(1,N'供应商正常新增',0,N'
 INSERT dbo.supplier(supplier_code,supplier_name) VALUES(''SUP-REG-T'',N''回归测试'');
 IF @@ROWCOUNT<>1 THROW 50030,N''未新增一行供应商'',1;'),
(2,N'供应商重复编码',2627,N'
 INSERT dbo.supplier(supplier_code,supplier_name) VALUES(''SUP-REG-T'',N''回归测试'');
 INSERT dbo.supplier(supplier_code,supplier_name) VALUES(''SUP-REG-T'',N''重复'');'),
(3,N'正常供应关系',0,N'
 INSERT dbo.supplier(supplier_code,supplier_name) VALUES(''SUP-REG-T'',N''回归测试'');
 DECLARE @s int=CONVERT(int,SCOPE_IDENTITY());
 INSERT dbo.material_supplier(material_id,supplier_id,supply_price) SELECT MIN(material_id),@s,9.90 FROM dbo.material;
 IF @@ROWCOUNT<>1 THROW 50030,N''未新增一行供应关系'',1;'),
(4,N'重复供应关系',2627,N'
 INSERT dbo.supplier(supplier_code,supplier_name) VALUES(''SUP-REG-T'',N''回归测试'');
 DECLARE @s int=CONVERT(int,SCOPE_IDENTITY()),@m int=(SELECT MIN(material_id) FROM dbo.material);
 INSERT dbo.material_supplier(material_id,supplier_id) VALUES(@m,@s);
 INSERT dbo.material_supplier(material_id,supplier_id) VALUES(@m,@s);'),
(5,N'供应关系非法外键',547,N'
 INSERT dbo.material_supplier(material_id,supplier_id) SELECT MIN(material_id),999999 FROM dbo.material;'),
(6,N'历史补货回填合法供应商',0,N'
 INSERT dbo.supplier(supplier_code,supplier_name) VALUES(''SUP-REG-T'',N''回归测试'');
 DECLARE @s int=CONVERT(int,SCOPE_IDENTITY());
 UPDATE dbo.restock_record SET supplier_id=@s WHERE record_id=(SELECT MIN(record_id) FROM dbo.restock_record);
 IF @@ROWCOUNT<>1 THROW 50030,N''未更新一行补货记录'',1;'),
(7,N'补货引用非法供应商',547,N'
 UPDATE dbo.restock_record SET supplier_id=999999 WHERE record_id=(SELECT MIN(record_id) FROM dbo.restock_record);
 IF @@ROWCOUNT<>1 THROW 50030,N''反例没有命中补货行'',1;'),
(8,N'批次原料单改库存',50001,N'
 UPDATE dbo.inventory SET quantity=quantity+1 WHERE material_id=(SELECT MIN(material_id) FROM dbo.material_batch);
 IF @@ROWCOUNT<>1 THROW 50030,N''反例没有命中库存行'',1;'),
(9,N'非批次原料调整',0,N'
 UPDATE dbo.inventory SET quantity=quantity+1 WHERE material_id=(
 SELECT MIN(i.material_id) FROM dbo.inventory i WHERE NOT EXISTS(SELECT 1 FROM dbo.material_batch b WHERE b.material_id=i.material_id));
 IF @@ROWCOUNT<>1 THROW 50030,N''未更新非批次库存'',1;'),
(10,N'批次先写库存后写',0,N'
 DECLARE @b int=(SELECT MIN(batch_id) FROM dbo.material_batch WHERE remaining_quantity+1<=in_quantity),@m int;
 SELECT @m=material_id FROM dbo.material_batch WHERE batch_id=@b;
 UPDATE dbo.material_batch SET remaining_quantity=remaining_quantity+1 WHERE batch_id=@b;
 IF @@ROWCOUNT<>1 THROW 50030,N''未更新批次'',1;
 UPDATE dbo.inventory SET quantity=quantity+1 WHERE material_id=@m;
 IF @@ROWCOUNT<>1 THROW 50030,N''未更新库存'',1;'),
(11,N'无预扣凭空恢复',50003,N'
 DECLARE @o int=(SELECT MAX(order_id) FROM dbo.orders),@m int;
 SELECT @m=MIN(i.material_id) FROM dbo.inventory i WHERE NOT EXISTS(
 SELECT 1 FROM dbo.inventory_log l WHERE l.order_id=@o AND l.material_id=i.material_id AND l.change_type=N''预扣'');
 INSERT dbo.inventory_log(material_id,change_type,quantity,order_id) VALUES(@m,N''恢复'',1,@o);'),
/* 用例12只验证单向存在校验，不代表完整取消或恢复数量配平。 */
(12,N'有同单同料预扣允许恢复',0,N'
 DECLARE @o int,@m int;
 SELECT TOP(1) @o=order_id,@m=material_id FROM dbo.inventory_log WHERE change_type=N''预扣'' ORDER BY log_id;
 INSERT dbo.inventory_log(material_id,change_type,quantity,order_id) VALUES(@m,N''恢复'',1,@o);
 IF @@ROWCOUNT<>1 THROW 50030,N''未写恢复流水'',1;'),
(13,N'新原料自动建库存并记录入库',0,N'
 INSERT dbo.material(material_code,material_name,unit,cost_price) VALUES(''REG-T-M1'',N''回归原料'',N''克'',1);
 DECLARE @m int=CONVERT(int,SCOPE_IDENTITY());
 IF (SELECT COUNT(*) FROM dbo.inventory WHERE material_id=@m AND quantity=0)<>1
 THROW 50030,N''触发器未自动创建唯一库存行'',1;
 UPDATE dbo.inventory SET quantity=10 WHERE material_id=@m;
 INSERT dbo.inventory_log(material_id,change_type,quantity) VALUES(@m,N''入库'',10);'),
(14,N'负库存被CHECK拒绝',547,N'
 UPDATE dbo.inventory SET quantity=-1 WHERE material_id=(SELECT MIN(i.material_id) FROM dbo.inventory i
 WHERE NOT EXISTS(SELECT 1 FROM dbo.material_batch b WHERE b.material_id=i.material_id));'),
(15,N'批次剩余超入库量被拒绝',547,N'
 UPDATE dbo.material_batch SET remaining_quantity=in_quantity+1 WHERE batch_id=(SELECT MIN(batch_id) FROM dbo.material_batch);');

PRINT N'【第2节】15项独立事务正反例，错误号必须精确匹配';
DECLARE @id int=1,@title nvarchar(80),@expected int,@sql nvarchar(max),@actual int,@message nvarchar(1000);
WHILE @id<=15
BEGIN
 SELECT @title=title,@expected=expected_error,@sql=stmt FROM @cases WHERE id=@id;
 SET @actual=0; SET @message=NULL;
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC sys.sp_executesql @sql;
  IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
 END TRY
 BEGIN CATCH
  SET @actual=ERROR_NUMBER(); SET @message=ERROR_MESSAGE();
  IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
 END CATCH;
 INSERT @results VALUES(@id,@title,@expected,@actual,CASE WHEN @actual=@expected THEN 1 ELSE 0 END,@message);
 SET @id+=1;
END;
SELECT * FROM @results ORDER BY id;
SELECT COUNT(*) AS 用例数,SUM(CONVERT(int,passed)) AS 通过数 FROM @results;

PRINT N'【第3节】新增供应商对象权限只读清单，角色用例见role_w6.sql';
SELECT o.name AS object_name,pr.name AS role_name,p.permission_name,p.state_desc
FROM sys.objects o LEFT JOIN sys.database_permissions p ON p.major_id=o.object_id AND p.class=1
LEFT JOIN sys.database_principals pr ON pr.principal_id=p.grantee_principal_id
WHERE o.name IN(N'supplier',N'material_supplier') ORDER BY o.name,pr.name,p.permission_name;

PRINT N'【第4节】迁移前基线/预期/当前实际';
DECLARE @metrics TABLE(name nvarchar(40),expected decimal(20,2),actual decimal(20,2));
INSERT @metrics VALUES
(N'订单总数',42,(SELECT COUNT(*) FROM dbo.orders)),
(N'有效订单数',37,(SELECT COUNT(*) FROM dbo.orders WHERE status<>N'已取消')),
(N'订单明细行数',71,(SELECT COUNT(*) FROM dbo.order_item)),
(N'有效销售额',2432,(SELECT SUM(amount) FROM dbo.orders WHERE status<>N'已取消')),
(N'有效销量(杯)',83,(SELECT SUM(i.quantity) FROM dbo.order_item i JOIN dbo.orders o ON o.order_id=i.order_id WHERE o.status<>N'已取消')),
(N'全口径销量(杯)',92,(SELECT SUM(quantity) FROM dbo.order_item)),
(N'全口径销售额',2683,(SELECT SUM(amount) FROM dbo.orders)),
(N'取消单销售额',251,(SELECT SUM(amount) FROM dbo.orders WHERE status=N'已取消')),
(N'订单明细视图行数',71,(SELECT COUNT(*) FROM dbo.v_order_detail)),
(N'商品销售统计行数',11,(SELECT COUNT(*) FROM dbo.v_product_sales)),
(N'库存查询行数',18,(SELECT COUNT(*) FROM dbo.v_inventory_status)),
(N'会员消费行数',10,(SELECT COUNT(*) FROM dbo.v_member_consumption));
SELECT name AS 项目,expected AS 迁移前基线,expected AS 预期,actual AS 当前实际,
 CASE WHEN actual=expected THEN N'一致' ELSE N'不一致' END AS 判定 FROM @metrics;
SELECT COUNT(*) AS 对比项数,SUM(CASE WHEN actual=expected THEN 1 ELSE 0 END) AS 一致 FROM @metrics;

DECLARE @counts TABLE(name sysname PRIMARY KEY,n int);
INSERT @counts VALUES('category',5),('spec',4),('material',18),('product',11),('option',16),
('product_spec_price',4),('recipe',24),('member',10),('employee',5),('orders',42),('order_item',71),
('inventory',18),('material_batch',12),('inventory_log',46),('loss_record',8),('restock_request',8),
('restock_record',5),('supplier',0),('material_supplier',0);
DECLARE @stock TABLE(material_id int PRIMARY KEY,quantity decimal(10,2));
INSERT @stock VALUES(1,4200),(2,3600),(3,5100),(4,2400),(5,1800),(6,900),(7,260),(8,12000),
(9,4800),(10,5200),(11,3800),(12,4100),(13,1200),(14,2500),(15,6800),(16,3200),(17,1900),(18,5400);
DECLARE @row_bad int=(SELECT COUNT(*) FROM @counts c OUTER APPLY(
 SELECT SUM(p.rows) AS n FROM sys.tables t JOIN sys.partitions p ON p.object_id=t.object_id AND p.index_id IN(0,1)
 WHERE t.name=c.name AND SCHEMA_NAME(t.schema_id)=N'dbo') a WHERE ISNULL(a.n,-1)<>c.n);
DECLARE @stock_bad int=(SELECT COUNT(*) FROM @stock s LEFT JOIN dbo.inventory i ON i.material_id=s.material_id
 WHERE i.quantity IS NULL OR s.quantity<>i.quantity);
DECLARE @amount_bad int=(SELECT COUNT(*) FROM dbo.orders o OUTER APPLY(
 SELECT SUM(quantity*unit_price) AS total FROM dbo.order_item WHERE order_id=o.order_id) x
 WHERE x.total IS NULL OR x.total<>o.amount);
DECLARE @batch_bad int=(SELECT COUNT(*) FROM(
 SELECT i.material_id FROM dbo.inventory i JOIN dbo.material_batch b ON b.material_id=i.material_id
 GROUP BY i.material_id,i.quantity HAVING i.quantity<>SUM(b.remaining_quantity)) q);
SELECT @row_bad AS 行数差异,@stock_bad AS 库存基线差异,@amount_bad AS 订单金额差异,@batch_bad AS 批次差异;

IF EXISTS(SELECT 1 FROM @results WHERE passed=0)
    THROW 50021,N'回归失败：至少一个写入正反例或预期错误号不符，详见用例表。',1;
IF EXISTS(SELECT 1 FROM @metrics WHERE actual IS NULL OR actual<>expected)
 OR @row_bad<>0 OR @stock_bad<>0 OR @amount_bad<>0 OR @batch_bad<>0
    THROW 50022,N'回归失败：业务基线、行数、库存或一致性存在差异。',1;
PRINT N'PASS：15/15写入正反例，12/12业务指标，19表行数与18种库存基线一致。';
PRINT N'纯新增supplier/material_supplier无源数据，两表0行；旧表行数不变。';
