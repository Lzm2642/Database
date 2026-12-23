/* 陈建宇：第 13 周并发实验重置（一次性测试库版）。
   与黎子木 00_reset_week13.sql（固定演示库 HeyTeaStoreDB_W13Test）分开：
   这里只在自动生成的 HeyTeaStoreDB_W2Test_<12hex> 上运行。
   ------------------------------------------------------------
   P = material_id 2、Q = material_id 3，基线 10 / 8。
   真实库存行会被 trg_inv_batch_consistency 校验 Σ 批次余量，所以必须同时准备
   两行匹配批次（W13-CTL-P-BASE / W13-CTL-Q-BASE）；不建批次而改库存会触发 50001。
   同时保留两张「已通过」的补货单（P +5、Q +6），供补货事务 sp_restock_receive 真实调用。
   不修改 RCSI，不改数据库选项。
   ============================================================ */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT <> 0
    THROW 54440, N'请使用无外层事务的一次性测试库（自动生成的 W2Test 库）', 1;

DECLARE @operator INT = (SELECT employee_id FROM dbo.employee WHERE employee_code = 'E003');
DECLARE @reviewer INT = (SELECT employee_id FROM dbo.employee WHERE employee_code = 'E001');
DECLARE @me INT = (SELECT TOP (1) employee_id FROM dbo.employee
                   WHERE account_status = N'正常' AND role = N'店长' ORDER BY employee_id);
IF @operator IS NULL OR @reviewer IS NULL OR @me IS NULL
    THROW 54440, N'缺少所需员工（E003 库管员 / E001 店长）', 1;

BEGIN TRY
    BEGIN TRAN;

    /* 1) 清理上一个实验遗留：补货记录 → 流水 → 批次 → 补货单。
       测试库里没有别的补货业务，P/Q 上「已通过、数量 5/6、同一申请人/审核人」
       的补货单只可能来自本脚本，可以按此精确识别。 */
    DELETE r
    FROM dbo.restock_record AS r
    JOIN dbo.material_batch AS b ON b.batch_id = r.batch_id
    WHERE b.batch_no LIKE N'W13-%';
    DELETE FROM dbo.inventory_log WHERE remark LIKE N'W13-%' OR remark LIKE N'WEB-RECEIPT:W13-%';
    DELETE FROM dbo.material_batch WHERE batch_no LIKE N'W13-%';
    DELETE FROM dbo.restock_request
        WHERE material_id IN (2, 3) AND status = N'已通过'
          AND quantity IN (5, 6) AND applicant_id = @operator AND reviewer_id = @reviewer;

    /* 2) 拒绝与其他实验批次混用同一批基线 */
    IF EXISTS (SELECT 1 FROM dbo.material_batch WHERE material_id IN (2, 3))
        THROW 54441, N'P/Q 存在其他批次，拒绝混用基线', 1;

    /* 3) 随机副本增加批次原料索引，帮助按原料定位批次。
       正式库不变。死锁段另用无批次演示行；不能宣称实验副本未加索引。
       不据本实验推测页锁、扫描或“自锁”等未另行取证的因果。 */
    IF NOT EXISTS (SELECT 1 FROM sys.indexes
                   WHERE object_id = OBJECT_ID(N'dbo.material_batch')
                     AND name = N'IX_material_batch_material_w13')
        CREATE INDEX IX_material_batch_material_w13 ON dbo.material_batch(material_id);

    INSERT dbo.material_batch(material_id, batch_no, in_quantity, remaining_quantity, expire_time)
    VALUES (2, 'W13-CTL-P-BASE', 10, 10, DATEADD(day, 7, GETDATE())),
           (3, 'W13-CTL-Q-BASE',  8,  8, DATEADD(day, 7, GETDATE()));

    EXEC sys.sp_set_session_context @key = N'employee_id', @value = @me;
    EXEC sys.sp_set_session_context @key = N'inventory_source', @value = N'W13-RESET';

    UPDATE dbo.inventory SET quantity = 10 WHERE material_id = 2;
    UPDATE dbo.inventory SET quantity = 8  WHERE material_id = 3;

    /* 4) 两张已通过的补货单：P +5、Q +6（供真实补货过程使用） */
    INSERT dbo.restock_request(material_id, quantity, applicant_id, reviewer_id, status, review_time)
    VALUES (2, 5, @operator, @reviewer, N'已通过', GETDATE()),
           (3, 6, @operator, @reviewer, N'已通过', GETDATE());

    IF (SELECT COUNT(*) FROM dbo.inventory WHERE material_id IN (2, 3) AND quantity > 0) <> 2
        THROW 54442, N'P/Q 库存行缺失', 1;

    EXEC sys.sp_set_session_context @key = N'employee_id', @value = NULL;
    EXEC sys.sp_set_session_context @key = N'inventory_source', @value = NULL;

    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    EXEC sys.sp_set_session_context @key = N'employee_id', @value = NULL;
    EXEC sys.sp_set_session_context @key = N'inventory_source', @value = NULL;
    THROW;
END CATCH;
GO

/* 5) 自检：P/Q = 10/8 且与批次合计一致，两张补货单已就绪 */
SELECT i.material_id, i.quantity,
       (SELECT SUM(remaining_quantity) FROM dbo.material_batch b WHERE b.material_id = i.material_id) AS batch_total
FROM dbo.inventory AS i WHERE i.material_id IN (2, 3) ORDER BY i.material_id;

SELECT material_id, quantity, status FROM dbo.restock_request
WHERE material_id IN (2, 3) AND status = N'已通过' ORDER BY material_id;

SELECT @@TRANCOUNT AS open_transactions;
GO
