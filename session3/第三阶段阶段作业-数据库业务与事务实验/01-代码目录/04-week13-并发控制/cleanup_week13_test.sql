/* 先在A/B运行isolation_cleanup.sql释放事务，再执行本文件及reset。审计保留。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET LOCK_TIMEOUT 30000;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54440,N'仅允许无外层事务的随机实验副本',1;
BEGIN TRY
 BEGIN TRAN;
 DELETE l FROM dbo.inventory_log l JOIN dbo.orders o ON o.order_id=l.order_id
 WHERE o.order_no IN('W13-BIZ-A','W13-BIZ-B','W13-WAIT','W13-T13-A','W13-T13-B');
 DELETE i FROM dbo.order_item i JOIN dbo.orders o ON o.order_id=i.order_id
 WHERE o.order_no IN('W13-BIZ-A','W13-BIZ-B','W13-WAIT','W13-T13-A','W13-T13-B');
 DELETE dbo.orders WHERE order_no IN('W13-BIZ-A','W13-BIZ-B','W13-WAIT','W13-T13-A','W13-T13-B');
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
