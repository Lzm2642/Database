-- A：订单事务扣 P 2，保持 8 秒后回滚
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF DB_NAME() <> N'HeyTeaStoreDB_W13Test' THROW 54201, N'请连接 W13Test 测试库', 1;
EXEC sys.sp_set_session_context N'employee_id', 3;
EXEC sys.sp_set_session_context N'inventory_source', N'W13-LOCK-A';
DECLARE @spid INT = @@SPID;
BEGIN TRAN;
UPDATE dbo.inventory SET quantity = quantity - 2 WHERE material_id = 2;
SELECT @spid AS A_SPID, quantity AS P_after_A_update FROM dbo.inventory WHERE material_id = 2;
WAITFOR DELAY '00:00:08';
ROLLBACK;
SELECT @spid AS A_SPID, N'ROLLBACK' AS A_result, quantity AS P_final FROM dbo.inventory WHERE material_id = 2;
GO
