/* 王鹏杰：隔离对照专用重置。仅随机W2Test库；P/Q沿用2/3、10/8。
   为真实sp_restock_receive准备匹配批次。不可在黎子木无批次固定演示库混跑。
   每轮确保A/B已结束事务，再由独立连接执行；不修改RCSI。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET LOCK_TIMEOUT 10000;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54300,N'请使用无外层事务的随机一次性测试库',1;
IF OBJECT_ID(N'dbo.w13_isolation_fixture',N'U') IS NULL
    CREATE TABLE dbo.w13_isolation_fixture(id INT PRIMARY KEY,request_id INT NULL);
BEGIN TRY
 BEGIN TRAN;
 DECLARE @rid INT=(SELECT request_id FROM dbo.w13_isolation_fixture WHERE id=1);
 DELETE dbo.restock_record WHERE request_id=@rid;
 DELETE dbo.restock_request WHERE request_id=@rid;
 DELETE dbo.inventory_log WHERE remark=N'WEB-RECEIPT:W13-ISO-RECEIPT';
 DELETE dbo.material_batch WHERE batch_no=N'W13-ISO-RECEIPT';
 IF EXISTS(SELECT 1 FROM dbo.material_batch WHERE material_id IN(2,3)
           AND batch_no NOT IN ('W13-ISO-P-BASE','W13-ISO-Q-BASE'))
     THROW 54301,N'P/Q存在其他实验批次，拒绝混用基线',1;
 IF NOT EXISTS(SELECT 1 FROM dbo.material_batch WHERE batch_no='W13-ISO-P-BASE')
     INSERT dbo.material_batch(material_id,batch_no,in_quantity,remaining_quantity,expire_time)
     VALUES(2,'W13-ISO-P-BASE',10,10,DATEADD(day,7,GETDATE()));
 IF NOT EXISTS(SELECT 1 FROM dbo.material_batch WHERE batch_no='W13-ISO-Q-BASE')
     INSERT dbo.material_batch(material_id,batch_no,in_quantity,remaining_quantity,expire_time)
     VALUES(3,'W13-ISO-Q-BASE',8,8,DATEADD(day,7,GETDATE()));
 UPDATE dbo.material_batch SET remaining_quantity=in_quantity,status=N'在库'
 WHERE batch_no IN('W13-ISO-P-BASE','W13-ISO-Q-BASE');
 EXEC sys.sp_set_session_context N'employee_id',3;
 EXEC sys.sp_set_session_context N'inventory_source',N'W13-ISO-RESET';
 UPDATE dbo.inventory SET quantity=CASE material_id WHEN 2 THEN 10 ELSE 8 END WHERE material_id IN(2,3);
 INSERT dbo.restock_request(material_id,quantity,applicant_id,reviewer_id,status,review_time)
 VALUES(2,5,3,1,N'已通过',GETDATE());
 SET @rid=CONVERT(INT,SCOPE_IDENTITY());
 DELETE dbo.w13_isolation_fixture;
 INSERT dbo.w13_isolation_fixture VALUES(1,@rid);
 COMMIT;
 EXEC sys.sp_set_session_context N'employee_id',NULL;
 EXEC sys.sp_set_session_context N'inventory_source',NULL;
 SELECT material_id,quantity FROM dbo.inventory WHERE material_id IN(2,3) ORDER BY material_id;
 SELECT @rid AS request_id,@@TRANCOUNT AS open_transactions;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 EXEC sys.sp_set_session_context N'employee_id',NULL;
 EXEC sys.sp_set_session_context N'inventory_source',NULL;
 THROW;
END CATCH;
GO
