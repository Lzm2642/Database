/* 独立初始化死锁演示行：P90=10，Q89=8，无批次。仅随机副本。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET LOCK_TIMEOUT 30000;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54440,N'仅允许无外层事务的随机实验副本',1;
IF EXISTS(SELECT 1 FROM dbo.material WHERE material_id IN(89,90) AND material_code NOT IN('W13-Q','W13-P'))
    THROW 54440,N'演示编号被其他原料占用',1;
IF EXISTS(SELECT 1 FROM dbo.material_batch WHERE material_id IN(89,90))
    THROW 54440,N'演示行不能挂批次',1;
BEGIN TRY
 BEGIN TRAN;
 SET IDENTITY_INSERT dbo.material ON;
 IF NOT EXISTS(SELECT 1 FROM dbo.material WHERE material_id=89)
  INSERT dbo.material(material_id,material_code,material_name,unit,cost_price) VALUES(89,'W13-Q',N'死锁演示Q',N'克',0);
 IF NOT EXISTS(SELECT 1 FROM dbo.material WHERE material_id=90)
  INSERT dbo.material(material_id,material_code,material_name,unit,cost_price) VALUES(90,'W13-P',N'死锁演示P',N'克',0);
 SET IDENTITY_INSERT dbo.material OFF;
 IF NOT EXISTS(SELECT 1 FROM dbo.inventory WHERE material_id=89)
  INSERT dbo.inventory(material_id,quantity,safety_stock) VALUES(89,8,0);
 IF NOT EXISTS(SELECT 1 FROM dbo.inventory WHERE material_id=90)
  INSERT dbo.inventory(material_id,quantity,safety_stock) VALUES(90,10,0);
 UPDATE dbo.inventory SET quantity=8 WHERE material_id=89;
 UPDATE dbo.inventory SET quantity=10 WHERE material_id=90;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 SET IDENTITY_INSERT dbo.material OFF;
 THROW;
END CATCH;
SELECT material_id,quantity FROM dbo.inventory WHERE material_id IN(89,90) ORDER BY material_id;
GO
