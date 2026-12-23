/* 仅在已安装第 10 周对象的一次性测试库运行。成功和失败均回滚测试数据。 */
SET NOCOUNT ON;
SET XACT_ABORT OFF;

IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 51100, N'请使用一次性测试库', 1;

DECLARE @material_id INT, @employee_id INT, @batch_id INT, @missing INT = -1;
DECLARE @book DECIMAL(10, 2), @goal DECIMAL(10, 2), @actual DECIMAL(10, 2);
DECLARE @now DATETIME = GETDATE(), @logs BIGINT, @expired DATETIME, @received DATETIME;
DECLARE @quoted DECIMAL(10, 2), @quote_error INT;
SELECT @employee_id = employee_id FROM dbo.employee WHERE employee_code = 'E003';
SELECT TOP (1) @material_id = i.material_id, @book = i.quantity
FROM dbo.inventory AS i
WHERE i.quantity BETWEEN 4 AND 90000000
  AND NOT EXISTS (SELECT 1 FROM dbo.material_batch AS b WHERE b.material_id = i.material_id)
ORDER BY i.material_id;
IF @material_id IS NULL OR @employee_id IS NULL
    THROW 51100, N'缺少非批次库存或库管员测试数据', 1;

BEGIN TRANSACTION;
BEGIN TRY
    SELECT @logs = COUNT_BIG(*) FROM dbo.inventory_log WHERE material_id = @material_id;
    SET @goal = @book + 3;
    SET @actual = dbo.fn_replenishment_qty(@material_id, @goal);
    IF @actual IS NULL OR @actual <> 3
       OR ISNULL(dbo.fn_replenishment_qty(@material_id, @book), -1) <> 0
       OR ISNULL(dbo.fn_replenishment_qty(@material_id, @book - 1), -1) <> 0
       OR dbo.fn_replenishment_qty(@missing, @goal) IS NOT NULL
       OR dbo.fn_replenishment_qty(@material_id, NULL) IS NOT NULL
       OR dbo.fn_replenishment_qty(@material_id, -1) IS NOT NULL
        THROW 51100, N'补货量边界验证失败', 1;
    SELECT N'补货边界' AS test, @material_id AS material_id, @goal AS target_stock,
           3 AS expected, @actual AS actual, N'等于/超过目标为 0，非法输入为 NULL' AS verified;

    EXECUTE AS USER = 'app_user';
    BEGIN TRY
        IF ISNULL(dbo.fn_replenishment_qty(@material_id, @goal), -1) <> 3
            THROW 51100, N'应用身份调用补货函数失败', 1;
        EXEC dbo.sp_replenishment_quote @material_id, @goal, @quoted OUTPUT;
        IF ISNULL(@quoted, -1) <> 3
            THROW 51100, N'应用身份调用补货过程失败', 1;
        EXEC dbo.sp_replenishment_quote @material_id, @book, @quoted OUTPUT;
        IF ISNULL(@quoted, -1) <> 0
            THROW 51100, N'达标补货过程返回值不正确', 1;
        BEGIN TRY
            EXEC dbo.sp_replenishment_quote @missing, @goal, @quoted OUTPUT;
        END TRY
        BEGIN CATCH
            SET @quote_error = ERROR_NUMBER();
        END CATCH;
        IF ISNULL(@quote_error, 0) <> 51002
            THROW 51100, N'无效原料应由补货调用过程返回 51002', 1;
        EXEC dbo.sp_inventory_adjust @material_id, 1, N'测试重复盘盈', @employee_id;
        EXEC dbo.sp_inventory_adjust @material_id, 1, N'测试重复盘盈', @employee_id;
        EXEC dbo.sp_inventory_adjust @material_id, -2, N'测试盘亏', @employee_id;
    END TRY
    BEGIN CATCH
        REVERT;
        THROW;
    END CATCH;
    REVERT;
    SELECT N'应用身份补货过程' AS test, @missing AS material_id, @goal AS target_stock,
           51002 AS expected_error, @quote_error AS actual_error,
           N'有效原料不足返回差额，达标返回零' AS verified;
    IF (SELECT quantity FROM dbo.inventory WHERE material_id = @material_id) <> @book
       OR (SELECT COUNT_BIG(*) FROM dbo.inventory_log WHERE material_id = @material_id) <> @logs + 3
        THROW 51100, N'正负调整或重复调用记录不符', 1;
    SELECT N'应用身份、重复调用和正负调整' AS test, @book AS expected_stock, quantity AS actual_stock,
           @logs + 3 AS expected_logs, (SELECT COUNT_BIG(*) FROM dbo.inventory_log WHERE material_id = @material_id) AS actual_logs
    FROM dbo.inventory WHERE material_id = @material_id;

    SET @received = DATEADD(day, -2, @now);
    SET @expired = DATEADD(day, -1, @now);
    INSERT dbo.material_batch(material_id, batch_no, in_quantity, remaining_quantity, in_time, expire_time)
    VALUES (@material_id, 'W10-INVENTORY-TEST', @book, @book, @received, @expired);
    SET @batch_id = CONVERT(INT, SCOPE_IDENTITY());
    IF ISNULL(dbo.fn_replenishment_qty(@material_id, @goal), -1) <> @goal
        THROW 51100, N'过期批次被计入可用库存', 1;

    DECLARE @cases TABLE (id INT IDENTITY, name NVARCHAR(30), material INT, qty DECIMAL(10, 2),
                         reason NVARCHAR(100), employee INT, batch INT, expected INT);
    INSERT @cases(name, material, qty, reason, employee, batch, expected) VALUES
       (N'空数量', @material_id, NULL, N'测试', @employee_id, @batch_id, 51001),
       (N'空原因', @material_id, 1, N' ', @employee_id, @batch_id, 51001),
       (N'零调整量', @material_id, 0, N'测试', @employee_id, @batch_id, 51003),
       (N'无效原料', @missing, 1, N'测试', @employee_id, NULL, 51002),
       (N'无效员工', @material_id, 1, N'测试', @missing, @batch_id, 51002),
       (N'缺少批次', @material_id, 1, N'测试', @employee_id, NULL, 51001),
       (N'过期批次扣减', @material_id, -1, N'测试', @employee_id, @batch_id, 51003),
       (N'库存不足', @material_id, -90000001, N'测试', @employee_id, @batch_id, 51003);
    DECLARE @i INT = 1, @name NVARCHAR(30), @input_material INT, @qty DECIMAL(10, 2),
            @reason NVARCHAR(100), @input_employee INT, @input_batch INT, @expected INT, @error INT;
    WHILE @i <= (SELECT COUNT(*) FROM @cases)
    BEGIN
        SELECT @name = name, @input_material = material, @qty = qty, @reason = reason,
               @input_employee = employee, @input_batch = batch, @expected = expected
        FROM @cases WHERE id = @i;
        SET @error = NULL;
        BEGIN TRY
            EXEC dbo.sp_inventory_adjust @input_material, @qty, @reason, @input_employee, @input_batch;
        END TRY
        BEGIN CATCH
            SET @error = ERROR_NUMBER();
        END CATCH;
        IF ISNULL(@error, 0) <> @expected
           OR (SELECT quantity FROM dbo.inventory WHERE material_id = @material_id) <> @book
           OR (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_id = @batch_id) <> @book
           OR (SELECT COUNT_BIG(*) FROM dbo.inventory_log WHERE material_id = @material_id) <> @logs + 3
            THROW 51100, N'异常用例错误码或无残留校验失败', 1;
        SELECT @name AS test, @input_material AS material_id, @qty AS delta, @reason AS reason,
               @input_employee AS employee_id, @input_batch AS batch_id,
               @expected AS expected_error, @error AS actual_error, N'库存、批次、流水均未变化' AS verified;
        SET @i += 1;
    END;

    UPDATE dbo.material_batch SET expire_time = DATEADD(day, 1, @now) WHERE batch_id = @batch_id;
    EXEC dbo.sp_inventory_adjust @material_id, -1, N'测试有效批次扣减', @employee_id, @batch_id;
    IF (SELECT quantity FROM dbo.inventory WHERE material_id = @material_id) <> @book - 1
       OR (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_id = @batch_id) <> @book - 1
       OR (SELECT COUNT_BIG(*) FROM dbo.inventory_log WHERE material_id = @material_id) <> @logs + 4
       OR ISNULL(dbo.fn_replenishment_qty(@material_id, @goal), -1) <> 4
        THROW 51100, N'有效批次扣减或补货量校验失败', 1;

    -- 在流水的写入点制造真实错误，检查过程回滚到自己的保存点。
    EXEC(N'CREATE TRIGGER dbo.trg_week10_inventory_test ON dbo.inventory_log AFTER INSERT AS
        BEGIN
            SET NOCOUNT ON;
            SET XACT_ABORT OFF;
            IF EXISTS (SELECT 1 FROM inserted WHERE remark = N''测试流水失败'')
                THROW 51101, N''测试流水失败'', 1;
        END;');
    SET @error = NULL;
    BEGIN TRY
        EXEC dbo.sp_inventory_adjust @material_id, -1, N'测试流水失败', @employee_id, @batch_id;
    END TRY
    BEGIN CATCH
        SET @error = ERROR_NUMBER();
    END CATCH;
    IF ISNULL(@error, 0) <> 51101
       OR (SELECT quantity FROM dbo.inventory WHERE material_id = @material_id) <> @book - 1
       OR (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_id = @batch_id) <> @book - 1
       OR (SELECT COUNT_BIG(*) FROM dbo.inventory_log WHERE material_id = @material_id) <> @logs + 4
        THROW 51100, N'流水故障后留有半笔数据', 1;
    SELECT N'流水失败回滚' AS test, 51101 AS expected_error, @error AS actual_error,
           N'库存、批次、流水均未变化' AS verified;
    ROLLBACK TRANSACTION;
    PRINT N'库存调整与补货量 SQL 验证通过，测试数据已回滚。';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
