/* Authorized teaching receipt, 2026-11-02. New batches only; never revive old stock.
   Explicit opt-in, one receipt per fixed batch number, no refill on rerun. */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
IF DB_NAME()<>N'HeyTeaStoreDB' AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 50240,N'请明确指定课程库或独立测试库。',1;
IF @@TRANCOUNT<>0 OR (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0 AND object_id<>ISNULL(OBJECT_ID(N'dbo.inventory_audit',N'U'),0))<>19
    THROW 50240,N'需要无外层事务的v1.0数据库。',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @plan TABLE(code varchar(20),unit nvarchar(10),quantity decimal(10,2));
 INSERT @plan VALUES('M007',N'克',1000),('M008',N'毫升',6000),('M009',N'克',2000),
                    ('M013',N'克',1000),('M016',N'克',1600);
 IF (SELECT COUNT(*) FROM @plan p JOIN dbo.material m ON m.material_code=p.code
      AND m.unit=p.unit AND m.shelf_life_days BETWEEN 1 AND 36500)<>5
    THROW 50241,N'原料档案、单位或保质期缺失，不自动假定效期。',1;
 IF NOT EXISTS(SELECT 1 FROM dbo.employee WHERE employee_id=3 AND employee_code='E003'
               AND role=N'库管员' AND account_status=N'正常')
    THROW 50241,N'教学库管账号不可用。',1;
 DECLARE @locked int;
 SELECT @locked=COUNT(*) FROM dbo.inventory i WITH(UPDLOCK,HOLDLOCK)
 JOIN dbo.material m ON m.material_id=i.material_id JOIN @plan p ON p.code=m.material_code;
 IF @locked<>5 THROW 50241,N'库存档案不完整。',1;
 IF EXISTS(SELECT 1 FROM @plan p JOIN dbo.material m ON m.material_code=p.code
           JOIN dbo.inventory i ON i.material_id=m.material_id
           WHERE i.quantity<>(SELECT ISNULL(SUM(b.remaining_quantity),0)
             FROM dbo.material_batch b WITH(UPDLOCK,HOLDLOCK) WHERE b.material_id=m.material_id))
    THROW 50241,N'既有批次与库存不一致，拒绝叠加新批次。',1;
 IF EXISTS(SELECT 1 FROM @plan p JOIN dbo.material m ON m.material_code=p.code
           JOIN dbo.material_batch b ON b.batch_no='DEMO-FRESH-20261102-'+p.code
           WHERE b.material_id<>m.material_id OR b.in_quantity<>p.quantity)
    THROW 50241,N'教学批次号已用于不同原料或数量，请人工核对。',1;
 DECLARE @new TABLE(batch_id int,material_id int,quantity decimal(10,2));
 DECLARE @now datetime=GETDATE();
 INSERT dbo.material_batch(material_id,batch_no,in_quantity,remaining_quantity,in_time,expire_time)
 OUTPUT inserted.batch_id,inserted.material_id,inserted.in_quantity INTO @new
 SELECT m.material_id,'DEMO-FRESH-20261102-'+p.code,p.quantity,p.quantity,@now,DATEADD(day,m.shelf_life_days,@now)
 FROM @plan p JOIN dbo.material m ON m.material_code=p.code
 WHERE NOT EXISTS(SELECT 1 FROM dbo.material_batch b WITH(UPDLOCK,HOLDLOCK)
                  WHERE b.batch_no='DEMO-FRESH-20261102-'+p.code);
 UPDATE i SET quantity=i.quantity+n.quantity FROM dbo.inventory i JOIN @new n ON n.material_id=i.material_id;
 INSERT dbo.inventory_log(material_id,batch_id,change_type,quantity,employee_id,remark)
 SELECT material_id,batch_id,N'入库',quantity,3,N'DEMO-FRESH-20261102：教学新批次补货，非真实采购；原批次效期不变' FROM @new;
 DECLARE @added int=@@ROWCOUNT;
 COMMIT;
 SELECT @added AS teaching_receipts_added;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
