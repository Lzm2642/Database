-- B：补货事务给 P 加 5，等待 A 释放锁
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF DB_NAME() <> N'HeyTeaStoreDB_W13Test' THROW 54201, N'请连接 W13Test 测试库', 1;
EXEC sys.sp_set_session_context N'employee_id', 3;
EXEC sys.sp_set_session_context N'inventory_source', N'W13-LOCK-B';
DECLARE @spid INT = @@SPID;
BEGIN TRAN;
UPDATE dbo.inventory SET quantity = quantity + 5 WHERE material_id = 2;
INSERT dbo.inventory_log(material_id, change_type, quantity, employee_id, remark)
VALUES (2, N'入库', 5, 3, N'W13-LOCK-B');
COMMIT;
SELECT @spid AS B_SPID, N'COMMIT' AS B_result, quantity AS P_final FROM dbo.inventory WHERE material_id = 2;
GO
