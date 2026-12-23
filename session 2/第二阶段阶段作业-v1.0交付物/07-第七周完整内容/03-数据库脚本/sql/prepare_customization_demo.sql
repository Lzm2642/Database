/* Explicitly synthetic demo stock, only in a disposable W2Test database. */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 50220,N'演示备料只允许在随机W2Test副本执行。',1;
IF @@TRANCOUNT<>0 THROW 50220,N'演示备料不得有外层事务。',1;
IF EXISTS(SELECT 1 FROM dbo.material_batch WHERE batch_no LIKE 'TST-SPEC-%')
    THROW 50220,N'演示批次已存在，不重复备料。',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @now datetime=GETDATE();
 /* Old expired batches stay expired. Add separately identified fresh test batches. */
 INSERT dbo.material_batch(material_id,batch_no,in_quantity,remaining_quantity,in_time,expire_time)
 SELECT material_id,'TST-SPEC-'+material_code,500,500,@now,DATEADD(day,1,@now)
 FROM dbo.material WHERE material_code IN ('M007','M016');
 UPDATE i SET quantity=quantity+500 FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id
 WHERE m.material_code IN ('M007','M016');
 INSERT dbo.inventory_log(material_id,batch_id,change_type,quantity,employee_id,remark)
 SELECT material_id,batch_id,N'入库',500,3,N'TST规格演示新鲜夹具，不是真实备料'
 FROM dbo.material_batch WHERE batch_no LIKE 'TST-SPEC-%';
 UPDATE i SET quantity=quantity+CASE WHEN m.material_code='M021' THEN 10 ELSE 100 END
 FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id
 WHERE m.material_code IN ('M019','M020','M021','M022');
 INSERT dbo.inventory_log(material_id,change_type,quantity,employee_id,remark)
 SELECT material_id,N'入库',CASE WHEN material_code='M021' THEN 10 ELSE 100 END,3,N'TST规格演示夹具，不是真实备料'
 FROM dbo.material WHERE material_code IN ('M019','M020','M021','M022');
 COMMIT;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
