/* 第 13 周并发实验重置脚本（黎子木）
   只在一次性测试库运行；P=material_id 2，Q=material_id 3。
   这两个原料在测试库中没有批次，可直接重置库存。 */

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'HeyTeaStoreDB_W13Test'
    THROW 54201, N'请先连接 HeyTeaStoreDB_W13Test 测试库，不要对正式库执行', 1;

IF OBJECT_ID(N'dbo.w13_race_order', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.w13_race_order
    (
        order_no    VARCHAR(30) NOT NULL PRIMARY KEY,
        status      NVARCHAR(10) NOT NULL,
        finished_at DATETIME2 NULL
    );
END;

EXEC sys.sp_set_session_context N'employee_id', 3;
EXEC sys.sp_set_session_context N'inventory_source', N'W13-RESET';

/* P 库存 10，Q 库存 8；测试库中 P/Q 没有批次 */
UPDATE dbo.inventory SET quantity = 10 WHERE material_id = 2;
UPDATE dbo.inventory SET quantity = 8  WHERE material_id = 3;

/* 清理本实验的测试订单标记 */
DELETE FROM dbo.w13_race_order;
INSERT INTO dbo.w13_race_order(order_no, status)
VALUES (N'W13-RACE-A', N'排队中'),
       (N'W13-RACE-B', N'排队中');

/* 只清理本实验写入的流水标记 */
DELETE FROM dbo.inventory_log WHERE remark LIKE N'W13-%';

SELECT material_id, quantity
FROM dbo.inventory
WHERE material_id IN (2, 3)
ORDER BY material_id;

SELECT order_no, status
FROM dbo.w13_race_order
ORDER BY order_no;
GO
