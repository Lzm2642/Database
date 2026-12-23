/* Existing teaching stock -> batches, not another receipt.
   User-authorized demo assumption: cold cabinet C, expiry 7 days from registration.
   Do not infer a real product shelf life; do not rewrite historical stock logs. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET LOCK_TIMEOUT 10000;
IF DB_NAME()<>N'HeyTeaStoreDB' AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
 THROW 50270,N'请明确指定课程库或独立测试库。',1;
IF @@TRANCOUNT<>0 THROW 50270,N'分批建账不得有外层事务。',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @plan TABLE(code varchar(20),name nvarchar(50));
 INSERT @plan VALUES('M019',N'芋圆'),('M022',N'桂花冻');
 DECLARE @locked int;
 SELECT @locked=COUNT(*) FROM @plan p JOIN dbo.material m ON m.material_code=p.code AND m.material_name=p.name AND m.unit=N'克'
 JOIN dbo.inventory i WITH(UPDLOCK,HOLDLOCK) ON i.material_id=m.material_id;
 IF @locked<>2 THROW 50271,N'原料或库存档案不完整。',1;
 IF EXISTS(SELECT 1 FROM @plan p JOIN dbo.material m ON m.material_code=p.code
 JOIN dbo.material_batch b WITH(UPDLOCK,HOLDLOCK) ON b.batch_no='DEMO-SPLIT-20261102-'+p.code
 WHERE b.material_id<>m.material_id OR b.in_quantity<>900)
  THROW 50271,N'教学批次号已用于其他记录，拒绝覆盖。',1;
 DECLARE @pending TABLE(material_id int PRIMARY KEY,code varchar(20));
 INSERT @pending SELECT m.material_id,p.code FROM @plan p JOIN dbo.material m ON m.material_code=p.code
 WHERE NOT EXISTS(SELECT 1 FROM dbo.material_batch b WITH(UPDLOCK,HOLDLOCK) WHERE b.batch_no='DEMO-SPLIT-20261102-'+p.code);
 IF EXISTS(SELECT 1 FROM @pending p JOIN dbo.inventory i ON i.material_id=p.material_id WHERE i.quantity<>900)
 OR EXISTS(SELECT 1 FROM @pending p JOIN dbo.material_batch b WITH(UPDLOCK,HOLDLOCK) ON b.material_id=p.material_id)
  THROW 50272,N'待分批原料须仍为未分批的900克，请先核对库存。',1;
 IF EXISTS(SELECT 1 FROM @pending p JOIN dbo.inventory_log l ON l.material_id=p.material_id
 JOIN dbo.orders o ON o.order_id=l.order_id WHERE l.change_type=N'预扣' AND l.batch_id IS NULL
 AND o.status=N'排队中' AND o.make_start_time IS NULL)
  THROW 50273,N'原料存在可取消订单的未分批预扣，请先处理订单后再建账。',1;
 DECLARE @now datetime=GETDATE();
 INSERT dbo.material_batch(material_id,batch_no,in_quantity,remaining_quantity,in_time,expire_time)
 SELECT material_id,'DEMO-SPLIT-20261102-'+code,900,900,@now,DATEADD(day,7,@now) FROM @pending;
 UPDATE i SET storage_location=N'冷藏柜C' FROM dbo.inventory i JOIN @pending p ON p.material_id=i.material_id
 WHERE i.storage_location IS NULL OR LTRIM(RTRIM(i.storage_location))=N'';
 IF EXISTS(SELECT 1 FROM @plan p JOIN dbo.material m ON m.material_code=p.code JOIN dbo.inventory i ON i.material_id=m.material_id
 WHERE i.quantity<>(SELECT ISNULL(SUM(b.remaining_quantity),0) FROM dbo.material_batch b WHERE b.material_id=m.material_id))
  THROW 50274,N'分批后账面与批次不一致，本次操作回滚。',1;
 COMMIT;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
