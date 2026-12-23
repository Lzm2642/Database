/* 真实订单：先cleanup→reset→prepare_business。P2库存10，每单P6。
   A1调用真实完成过程但外层事务暂不提交；B1等待后A2提交，B报54004。
   无预扣的实验订单，不改变网页下单预扣策略。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET LOCK_TIMEOUT 30000;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54440,N'仅允许无外层事务的随机实验副本',1;
DECLARE @id INT=(SELECT order_id FROM dbo.orders WHERE order_no='W13-BIZ-A');
IF @id IS NULL THROW 54450,N'请先运行prepare_business_week13.sql',1;
BEGIN TRY
 BEGIN TRAN;
 EXEC dbo.sp_complete_order @order_id=@id,@operator_id=1;
 SELECT N'A1完成，暂不提交' AS step,@@SPID AS spid,@@TRANCOUNT AS open_transactions;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>1
 THROW 54450,N'请先执行A1并确认B1已等待',1;
COMMIT;
SELECT N'A2提交' AS step,@@TRANCOUNT AS open_transactions;
GO
