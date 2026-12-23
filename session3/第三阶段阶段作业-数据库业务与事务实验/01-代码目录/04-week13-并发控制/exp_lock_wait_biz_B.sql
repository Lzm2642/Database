/* 真实补货：P已审核补货单入库5，等待A订单事务释放锁。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET LOCK_TIMEOUT 30000;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54440,N'仅允许无外层事务的随机实验副本',1;
DECLARE @id INT=(SELECT MIN(request_id) FROM dbo.restock_request WHERE material_id=2 AND quantity=5 AND status=N'已通过');
DECLARE @expires DATETIME=DATEADD(day,7,GETDATE());
IF @id IS NULL THROW 54471,N'请先重置补货单',1;
EXEC dbo.sp_restock_receive @request_id=@id,@quantity=5,@operator_id=3,@batch_no=N'W13-WAIT-RECEIPT',@expire_time=@expires;
SELECT N'B1补货提交' AS step,@@SPID AS spid,@@TRANCOUNT AS open_transactions;
GO
