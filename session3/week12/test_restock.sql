/* 王鹏杰：补货事务 SQL 专项；仅允许随机一次性库。测试真实提交，最后清理专用数据。
   原始库存0；单据A=12.50、B=7。A正常提交一次，重复拒绝；B写入后注错，七表恢复。 */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT<>0
    THROW 54100, N'只允许在独立连接的一次性测试库运行', 1;
DECLARE @operator INT=(SELECT employee_id FROM dbo.employee WHERE employee_code='E003');
DECLARE @reviewer INT=(SELECT employee_id FROM dbo.employee WHERE employee_code='E001');
DECLARE @material INT,@request INT,@failure_request INT,@error INT;
INSERT dbo.material(material_code,material_name,unit,cost_price)
VALUES ('W12R-M1',N'补货事务演示原料',N'克',1);
SET @material=CONVERT(INT,SCOPE_IDENTITY());
INSERT dbo.restock_request(material_id,quantity,applicant_id,reviewer_id,status,review_time)
VALUES (@material,12.50,@operator,@reviewer,N'已通过',GETDATE());
SET @request=CONVERT(INT,SCOPE_IDENTITY());
INSERT dbo.restock_request(material_id,quantity,applicant_id,reviewer_id,status,review_time)
VALUES (@material,7,@operator,@reviewer,N'已通过',GETDATE());
SET @failure_request=CONVERT(INT,SCOPE_IDENTITY());
DECLARE @expiry DATETIME=DATEADD(day,30,GETDATE());
SELECT N'初始数据' AS stage, @request AS normal_request,@failure_request AS failure_request,
       quantity AS initial_quantity FROM dbo.inventory WHERE material_id=@material;
EXEC dbo.sp_restock_receive @request,12.50,@operator,N'W12R-NORMAL',@expiry;
IF @@TRANCOUNT<>0 THROW 54100,N'正常提交后事务未结束',1;
IF NOT EXISTS (SELECT 1 FROM dbo.inventory WHERE material_id=@material AND quantity=12.50)
   OR NOT EXISTS (SELECT 1 FROM dbo.restock_request WHERE request_id=@request AND status=N'已入库' AND received_time IS NOT NULL)
   OR NOT EXISTS (SELECT 1 FROM dbo.restock_record r JOIN dbo.material_batch b ON b.batch_id=r.batch_id
                  WHERE r.request_id=@request AND r.quantity=12.50 AND b.batch_no='W12R-NORMAL'
                    AND b.remaining_quantity=12.50 AND b.in_time=r.in_time)
   OR NOT EXISTS (SELECT 1 FROM dbo.inventory_audit WHERE material_id=@material
                  AND quantity_before=0 AND quantity_after=12.50 AND delta=12.50
                  AND employee_id=@operator AND source=N'sp_restock_receive')
    THROW 54100,N'正常入库/批次/单据/审计对应关系不正确',1;

/* 七张表快照，随后每次拒绝都必须完全恢复（Python专项另逐字段比对）。 */
SELECT N'inventory' AS t,COUNT_BIG(*) AS n,CHECKSUM_AGG(BINARY_CHECKSUM(*)) AS h INTO #before FROM dbo.inventory
UNION ALL SELECT N'material_batch',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.material_batch
UNION ALL SELECT N'inventory_log',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.inventory_log
UNION ALL SELECT N'restock_record',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.restock_record
UNION ALL SELECT N'restock_request',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.restock_request
UNION ALL SELECT N'inventory_audit',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.inventory_audit
UNION ALL SELECT N'material',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.material;
BEGIN TRY
    EXEC dbo.sp_restock_receive @request,12.50,@operator,N'W12R-REPEAT',@expiry;
END TRY
BEGIN CATCH
    SET @error=ERROR_NUMBER();
END CATCH;
IF ISNULL(@error,0)<>54006 THROW 54100,N'重复入库未按54006拒绝',1;
SELECT N'重复入库拒绝' AS stage,@error AS error_number;
SET @error=0;
EXEC sys.sp_set_session_context @key=N'employee_id',@value=9999;
EXEC sys.sp_set_session_context @key=N'inventory_source',@value=N'调用方原上下文';
BEGIN TRY
    EXEC dbo.sp_restock_receive @failure_request,7,@operator,N'W12R-FAIL',@expiry,1;
END TRY
BEGIN CATCH
    SET @error=ERROR_NUMBER();
END CATCH;
IF @error<>54007 OR @@TRANCOUNT<>0 THROW 54100,N'失败注入错误号或事务计数不正确',1;
IF CONVERT(INT,SESSION_CONTEXT(N'employee_id'))<>9999
   OR CONVERT(NVARCHAR(50),SESSION_CONTEXT(N'inventory_source'))<>N'调用方原上下文'
    THROW 54100,N'过程污染调用方审计上下文',1;
EXEC sys.sp_set_session_context @key=N'employee_id',@value=NULL;
EXEC sys.sp_set_session_context @key=N'inventory_source',@value=NULL;
SELECT N'inventory' AS t,COUNT_BIG(*) AS n,CHECKSUM_AGG(BINARY_CHECKSUM(*)) AS h INTO #after FROM dbo.inventory
UNION ALL SELECT N'material_batch',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.material_batch
UNION ALL SELECT N'inventory_log',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.inventory_log
UNION ALL SELECT N'restock_record',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.restock_record
UNION ALL SELECT N'restock_request',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.restock_request
UNION ALL SELECT N'inventory_audit',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.inventory_audit
UNION ALL SELECT N'material',COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.material;
IF EXISTS (SELECT * FROM #before EXCEPT SELECT * FROM #after)
   OR EXISTS (SELECT * FROM #after EXCEPT SELECT * FROM #before)
    THROW 54100,N'拒绝/注错后七张表未恢复',1;
SELECT b.t,b.n AS before_rows,a.n AS after_rows,b.h AS before_hash,a.h AS after_hash
FROM #before b JOIN #after a ON a.t=b.t ORDER BY b.t;
SELECT N'库存/流水/补货记录写入后注错，七表恢复' AS stage,@error AS error_number,@@TRANCOUNT AS open_transactions;
DELETE dbo.restock_record WHERE material_id=@material;
DELETE dbo.restock_request WHERE material_id=@material;
DELETE dbo.inventory_log WHERE material_id=@material;
DELETE dbo.material_batch WHERE material_id=@material;
DELETE dbo.inventory WHERE material_id=@material;
DELETE dbo.material WHERE material_id=@material;
DELETE dbo.inventory_audit WHERE material_id=@material;
PRINT N'补货事务SQL专项通过：正常提交、重复拒绝、中途回滚、审计联动、上下文恢复';
GO
