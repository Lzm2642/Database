/* 改进B：与原反例业务净变动相同，统一按89(Q)→90(P)升序拿锁。
   A1→B1等待→A2提交→B1返回→B2。暂停点事务1，结束0。
   双方结束后由第三连接普通读取终值：P14/Q5。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET LOCK_TIMEOUT 30000;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54440,N'仅允许无外层事务的随机实验副本',1;
BEGIN TRAN;
SELECT N'B1取得Q(89)' AS step,@@SPID AS spid,quantity,@@TRANCOUNT AS open_transactions
FROM dbo.inventory WITH(UPDLOCK,ROWLOCK) WHERE material_id=89;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>1
 THROW 54420,N'请先执行第一步',1;
BEGIN TRY
 UPDATE dbo.inventory SET quantity=quantity+1 WHERE material_id=89;
 UPDATE dbo.inventory SET quantity=quantity+5 WHERE material_id=90;
 COMMIT;
 SELECT N'B2提交' AS step,@@TRANCOUNT AS open_transactions;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
