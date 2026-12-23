/* 真实订单/补货写等待补验，保留黎子木原始演示文件。
   每轮cleanup→reset→prepare_business；A1→B1等待→A2提交或A3回滚(二选一)。
   提交轮P13，回滚轮P15；暂停点事务1，结束0。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET LOCK_TIMEOUT 30000;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54440,N'仅允许无外层事务的随机实验副本',1;
DECLARE @id INT=(SELECT order_id FROM dbo.orders WHERE order_no='W13-WAIT');
IF @id IS NULL THROW 54470,N'请先准备实验订单',1;
BEGIN TRY
 BEGIN TRAN;
 EXEC dbo.sp_complete_order @order_id=@id,@operator_id=1;
 SELECT N'A1已扣P2，暂不提交' AS step,@@SPID AS spid,@@TRANCOUNT AS open_transactions;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>1 THROW 54470,N'请先执行A1',1;
COMMIT;
SELECT N'A2提交' AS step,@@TRANCOUNT AS open_transactions;
GO
/* 回滚轮只选择本块，不执行上面的A2。 */
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>1 THROW 54470,N'请先执行A1，回滚轮不执行A2',1;
ROLLBACK;
SELECT N'A3回滚' AS step,@@TRANCOUNT AS open_transactions;
GO
