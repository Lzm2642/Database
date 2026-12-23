/* 在A1未提交时执行B1；采到等待后让A执行A2。
   预期54004，失败订单仍排队，库存及批次剩余均4。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET LOCK_TIMEOUT 30000;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54440,N'仅允许无外层事务的随机实验副本',1;
DECLARE @id INT=(SELECT order_id FROM dbo.orders WHERE order_no='W13-BIZ-B');
IF @id IS NULL THROW 54460,N'请先运行prepare_business_week13.sql',1;
BEGIN TRY
 EXEC dbo.sp_complete_order @order_id=@id,@operator_id=1;
 SELECT N'B1完成' AS step,@@TRANCOUNT AS open_transactions;
END TRY
BEGIN CATCH
 SELECT N'B1库存不足' AS step,ERROR_NUMBER() AS error_number,ERROR_MESSAGE() AS error_message,XACT_STATE() AS xact_state;
 IF @@TRANCOUNT>0 ROLLBACK;
END CATCH;
SELECT @@TRANCOUNT AS open_transactions;
GO
