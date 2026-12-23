/* 王鹏杰：补货入库事务。先安装 migration_restock_week12.sql。
   sp_receive_batch 为原网页批次入库的数据库入口；
   sp_restock_receive 在同一事务中复用它，并写补货记录及单据状态。
   独立调用自行提交；外层已有事务时使用保存点，不提交调用方事务。
   54005 单据/原料/员工无效，54006 数量/批次/库存/重复入库非法，54007 失败注入。 */
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.sp_receive_batch
    @material_id INT,
    @quantity DECIMAL(10,2),
    @operator_id INT,
    @batch_no NVARCHAR(100),
    @expire_time DATETIME,
    @simulate_failure BIT = 0,
    @batch_id INT = NULL OUTPUT,
    @already_received BIT = 0 OUTPUT,
    @emit_result BIT = 1,
    @source NVARCHAR(50) = N'sp_receive_batch'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @outer INT = @@TRANCOUNT;
    DECLARE @previous_employee SQL_VARIANT = SESSION_CONTEXT(N'employee_id');
    DECLARE @previous_source SQL_VARIANT = SESSION_CONTEXT(N'inventory_source');
    DECLARE @before DECIMAL(10,2), @batch_total DECIMAL(38,2), @count BIGINT;
    DECLARE @existing_material INT, @existing_qty DECIMAL(10,2), @existing_expiry DATETIME;
    DECLARE @now DATETIME, @marker NVARCHAR(100) = N'WEB-RECEIPT:' + @batch_no;
    SET @batch_id = NULL;
    SET @already_received = 0;
    IF @outer = 0 BEGIN TRANSACTION;
    ELSE SAVE TRANSACTION week12_receive_batch;
    BEGIN TRY
        IF @quantity IS NULL OR @quantity <= 0
           OR @batch_no IS NULL OR LEN(@batch_no) NOT BETWEEN 1 AND 30
           OR DATALENGTH(@batch_no) <> LEN(@batch_no) * 2
           OR REPLACE(REPLACE(REPLACE(@batch_no,N'-',N''),N'.',N''),N'_',N'')
                COLLATE Latin1_General_100_BIN2 LIKE N'%[^A-Za-z0-9]%'
           OR LEFT(@batch_no,1) COLLATE Latin1_General_100_BIN2 NOT LIKE N'[A-Za-z0-9]'
           OR @expire_time IS NULL OR @simulate_failure IS NULL
            THROW 54006, N'数量、批次号或截止时间非法', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.employee WITH (HOLDLOCK)
            WHERE employee_id=@operator_id AND account_status=N'正常' AND role IN (N'店长',N'库管员'))
            THROW 54005, N'员工不存在、已停用或没有入库权限', 1;
        SELECT @before=quantity FROM dbo.inventory WITH (UPDLOCK,HOLDLOCK)
        WHERE material_id=@material_id;
        IF @before IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.material WHERE material_id=@material_id)
            THROW 54005, N'原料或库存不存在', 1;
        SELECT @count=COUNT_BIG(*), @batch_total=SUM(remaining_quantity)
        FROM dbo.material_batch WITH (UPDLOCK,HOLDLOCK) WHERE material_id=@material_id;
        SELECT @batch_id=batch_id, @existing_material=material_id,
               @existing_qty=in_quantity, @existing_expiry=expire_time
        FROM dbo.material_batch WITH (UPDLOCK,HOLDLOCK) WHERE batch_no=@batch_no;
        IF @batch_id IS NOT NULL
        BEGIN
            IF @existing_material<>@material_id OR @existing_qty<>@quantity OR @existing_expiry<>@expire_time
               OR NOT EXISTS (SELECT 1 FROM dbo.inventory_log
                   WHERE material_id=@material_id AND batch_id=@batch_id AND change_type=N'入库'
                     AND quantity=@quantity AND remark=@marker)
                THROW 54006, N'批次号已用于另一笔入库', 1;
            SET @already_received=1;
        END
        ELSE
        BEGIN
            IF (@count>0 AND @batch_total<>@before) OR (@count=0 AND @before<>0)
                THROW 54006, N'库存与批次待核对，未分批余额须先建账', 1;
            IF CAST(@before AS DECIMAL(11,2))+@quantity>99999999.99
                THROW 54006, N'入库后库存超出允许范围', 1;
            SET @now=GETDATE();
            IF @expire_time<=@now THROW 54006, N'保质截止时间必须晚于入库时间', 1;
            EXEC sys.sp_set_session_context @key=N'employee_id', @value=@operator_id;
            EXEC sys.sp_set_session_context @key=N'inventory_source', @value=@source;
            INSERT dbo.material_batch(material_id,batch_no,in_quantity,remaining_quantity,in_time,expire_time)
            VALUES (@material_id,@batch_no,@quantity,@quantity,@now,@expire_time);
            SET @batch_id=CONVERT(INT,SCOPE_IDENTITY());
            UPDATE dbo.inventory SET quantity=quantity+@quantity WHERE material_id=@material_id;
            INSERT dbo.inventory_log(material_id,batch_id,change_type,quantity,employee_id,remark)
            VALUES (@material_id,@batch_id,N'入库',@quantity,@operator_id,@marker);
            IF @simulate_failure=1 THROW 54007, N'测试注入：库存和流水写入后失败', 1;
        END;
        EXEC sys.sp_set_session_context @key=N'employee_id', @value=@previous_employee;
        EXEC sys.sp_set_session_context @key=N'inventory_source', @value=@previous_source;
        IF @outer=0 COMMIT TRANSACTION;
        IF @emit_result=1
            SELECT @material_id AS material_id, @batch_id AS batch_id,
                   @quantity AS quantity, @already_received AS already_received;
    END TRY
    BEGIN CATCH
        IF @outer=0 AND XACT_STATE()<>0 ROLLBACK TRANSACTION;
        ELSE IF @outer>0 AND XACT_STATE()=1 ROLLBACK TRANSACTION week12_receive_batch;
        EXEC sys.sp_set_session_context @key=N'employee_id', @value=@previous_employee;
        EXEC sys.sp_set_session_context @key=N'inventory_source', @value=@previous_source;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE dbo.sp_restock_receive
    @request_id INT,
    @quantity DECIMAL(10,2),
    @operator_id INT,
    @batch_no NVARCHAR(100),
    @expire_time DATETIME,
    @simulate_failure BIT = 0,
    @material_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @outer INT=@@TRANCOUNT, @material INT, @requested DECIMAL(10,2);
    DECLARE @status NVARCHAR(10), @batch_id INT, @duplicate BIT, @received DATETIME, @record_id INT;
    IF @outer=0 BEGIN TRANSACTION;
    ELSE SAVE TRANSACTION week12_restock;
    BEGIN TRY
        SELECT @material=material_id, @requested=quantity, @status=status
        FROM dbo.restock_request WITH (UPDLOCK,HOLDLOCK) WHERE request_id=@request_id;
        IF @material IS NULL THROW 54005, N'补货单不存在', 1;
        IF @status=N'已入库' OR EXISTS (SELECT 1 FROM dbo.restock_record WITH (UPDLOCK,HOLDLOCK) WHERE request_id=@request_id)
            THROW 54006, N'补货单已入库，不能重复入库', 1;
        IF @status<>N'已通过' OR (@material_id IS NOT NULL AND @material_id<>@material)
            THROW 54005, N'补货单未通过审核或原料不匹配', 1;
        IF @quantity IS NULL OR @quantity<=0 OR @quantity<>@requested OR @simulate_failure IS NULL
            THROW 54006, N'入库数量须与补货单一致且大于零', 1;
        EXEC dbo.sp_receive_batch @material_id=@material, @quantity=@quantity,
             @operator_id=@operator_id, @batch_no=@batch_no, @expire_time=@expire_time,
             @batch_id=@batch_id OUTPUT, @already_received=@duplicate OUTPUT,
             @emit_result=0, @source=N'sp_restock_receive';
        IF @duplicate=1 THROW 54006, N'批次号已用于其他入库，不能关联到新补货单', 1;
        SELECT @received=in_time FROM dbo.material_batch WHERE batch_id=@batch_id;
        INSERT dbo.restock_record(request_id,material_id,quantity,operator_id,in_time,batch_id)
        VALUES (@request_id,@material,@quantity,@operator_id,@received,@batch_id);
        SET @record_id=CONVERT(INT,SCOPE_IDENTITY());
        IF @simulate_failure=1 THROW 54007, N'测试注入：库存、流水和补货记录写入后，单据完成前失败', 1;
        UPDATE dbo.restock_request SET status=N'已入库',received_time=@received WHERE request_id=@request_id;
        IF @outer=0 COMMIT TRANSACTION;
        SELECT @request_id AS request_id,@material AS material_id,@batch_id AS batch_id,
               @record_id AS record_id,@quantity AS quantity,CAST(0 AS BIT) AS already_received;
    END TRY
    BEGIN CATCH
        IF @outer=0 AND XACT_STATE()<>0 ROLLBACK TRANSACTION;
        ELSE IF @outer>0 AND XACT_STATE()=1 ROLLBACK TRANSACTION week12_restock;
        THROW;
    END CATCH;
END;
GO
/* 通过所有权链执行固定 DML，不新增应用角色的单据表直接写权限。 */
GRANT EXECUTE ON dbo.sp_receive_batch TO role_app;
GRANT EXECUTE ON dbo.sp_restock_receive TO role_app;
GO
