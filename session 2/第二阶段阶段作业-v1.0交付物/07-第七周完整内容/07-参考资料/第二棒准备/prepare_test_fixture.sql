/* 仅供第二棒专用测试库，当前未执行。
   前提：HeyTeaStoreDB_W2Test已具备v1.0表、约束与3个触发器。
   禁止改库名检查来对正式库运行；本文件不建库、不清理已有数据。
   每组测试须恢复干净测试库快照，或使用独立夹具，不能重复覆盖测试结果。
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
IF @@TRANCOUNT<>0
    THROW 50110, N'夹具必须在无外层事务的独立连接中运行。', 1;
IF DB_NAME()<>N'HeyTeaStoreDB_W2Test'
    THROW 50101, N'拒绝执行：只允许在 HeyTeaStoreDB_W2Test 准备夹具。', 1;
IF (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0)<>19
    THROW 50102, N'测试库必须具备19表v1.0结构。', 1;
IF NOT EXISTS(SELECT 1 FROM sys.triggers WHERE name=N'trg_material_new_inventory' AND is_disabled=0)
 OR NOT EXISTS(SELECT 1 FROM sys.triggers WHERE name=N'trg_inv_batch_consistency' AND is_disabled=0)
 OR NOT EXISTS(SELECT 1 FROM sys.triggers WHERE name=N'trg_restore_requires_hold' AND is_disabled=0)
    THROW 50103, N'缺少本棒依赖的启用触发器。', 1;
IF EXISTS(SELECT 1 FROM dbo.material WHERE material_code IN('TST-M001','TST-M007','TST-M002'))
 OR EXISTS(SELECT 1 FROM dbo.product WHERE product_code IN('TST-P005','TST-P008'))
 OR EXISTS(SELECT 1 FROM dbo.material_batch WHERE batch_no IN('TST-TEA-A','TST-TEA-B','TST-CHEESE-A','TST-CHEESE-B'))
    THROW 50104, N'夹具编号已存在；请恢复测试库，不覆盖已有测试数据。', 1;
IF NOT EXISTS(SELECT 1 FROM dbo.category)
    THROW 50105, N'测试库需要至少一个分类。', 1;
SET XACT_ABORT ON;

BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @now datetime=GETDATE(),@tea int,@cheese int,@plain int,@p5 int,@p8 int;
 DECLARE @cat int=(SELECT MIN(category_id) FROM dbo.category);
 INSERT dbo.material(material_code,material_name,unit,cost_price,shelf_life_days)
 VALUES('TST-M001',N'第二棒测试茶叶',N'克',1.00,1);
 SET @tea=CONVERT(int,SCOPE_IDENTITY());
 INSERT dbo.material(material_code,material_name,unit,cost_price,shelf_life_days)
 VALUES('TST-M007',N'第二棒测试奶盖',N'克',1.00,1);
 SET @cheese=CONVERT(int,SCOPE_IDENTITY());
 INSERT dbo.material(material_code,material_name,unit,cost_price,shelf_life_days)
 VALUES('TST-M002',N'第二棒测试纯茶',N'克',1.00,1);
 SET @plain=CONVERT(int,SCOPE_IDENTITY());
 /* 新材料的inventory由触发器创建，本脚本只UPDATE，不再次INSERT。 */
 INSERT dbo.product(product_code,product_name,category_id,price,status)
 VALUES('TST-P005',N'第二棒批次测试饮品',@cat,25.00,N'在售');
 SET @p5=CONVERT(int,SCOPE_IDENTITY());
 INSERT dbo.product(product_code,product_name,category_id,price,status)
 VALUES('TST-P008',N'第二棒纯茶测试饮品',@cat,18.00,N'在售');
 SET @p8=CONVERT(int,SCOPE_IDENTITY());
 INSERT dbo.recipe(product_id,material_id,quantity)
 VALUES(@p5,@tea,6.000),(@p5,@cheese,30.000),(@p8,@plain,5.000);
 INSERT dbo.material_batch(material_id,batch_no,in_quantity,remaining_quantity,in_time,expire_time,status)
 VALUES(@tea,'TST-TEA-A',4.00,4.00,DATEADD(minute,-1,@now),DATEADD(minute,60,@now),N'在库'),
       (@tea,'TST-TEA-B',16.00,16.00,DATEADD(minute,-1,@now),DATEADD(minute,120,@now),N'在库'),
       (@cheese,'TST-CHEESE-A',20.00,20.00,DATEADD(minute,-1,@now),DATEADD(minute,60,@now),N'在库'),
       (@cheese,'TST-CHEESE-B',80.00,80.00,DATEADD(minute,-1,@now),DATEADD(minute,120,@now),N'在库');
 /* 必须批次先写，库存后写，且同一事务。 */
 UPDATE dbo.inventory SET quantity=20.00 WHERE material_id=@tea;
 UPDATE dbo.inventory SET quantity=100.00 WHERE material_id=@cheese;
 UPDATE dbo.inventory SET quantity=5.00 WHERE material_id=@plain;
 INSERT dbo.inventory_log(material_id,batch_id,change_type,quantity,remark)
 SELECT material_id,batch_id,N'入库',remaining_quantity,N'第二棒专用测试夹具初始量'
 FROM dbo.material_batch WHERE material_id IN(@tea,@cheese);
 INSERT dbo.inventory_log(material_id,change_type,quantity,remark)
 VALUES(@plain,N'入库',5.00,N'第二棒专用测试夹具初始量');
 COMMIT TRANSACTION;
 SELECT material_code,material_id FROM dbo.material WHERE material_id IN(@tea,@cheese,@plain);
 SELECT product_code,product_id FROM dbo.product WHERE product_id IN(@p5,@p8);
 SELECT batch_no,batch_id,remaining_quantity,expire_time FROM dbo.material_batch WHERE material_id IN(@tea,@cheese);
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
 THROW;
END CATCH;
