-- A：P 库存 10，订单 A 购买 P×6
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF DB_NAME() <> N'HeyTeaStoreDB_W13Test' THROW 54201, N'请连接 W13Test 测试库', 1;
EXEC sys.sp_set_session_context N'employee_id', 3;
EXEC sys.sp_set_session_context N'inventory_source', N'W13-RACE-A';
BEGIN TRAN;
UPDATE dbo.inventory SET quantity = quantity - 6
WHERE material_id = 2 AND quantity >= 6;
DECLARE @affected INT = @@ROWCOUNT;
IF @affected = 1
BEGIN
    UPDATE dbo.w13_race_order SET status = N'已完成', finished_at = SYSDATETIME()
    WHERE order_no = N'W13-RACE-A';
    COMMIT;
    SELECT N'A' AS session_name, N'成功' AS result, quantity AS P_final FROM dbo.inventory WHERE material_id = 2;
END
ELSE
BEGIN
    ROLLBACK;
    SELECT N'A' AS session_name, N'库存不足' AS result, quantity AS P_final FROM dbo.inventory WHERE material_id = 2;
END
SELECT order_no, status FROM dbo.w13_race_order WHERE order_no = N'W13-RACE-A';
GO
