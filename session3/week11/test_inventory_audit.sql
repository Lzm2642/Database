/* 已安装 v1.0、第 10 周及 trigger.sql。全部测试数据回滚。 */
SET NOCOUNT ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 52100, N'请使用一次性测试库', 1;
IF @@TRANCOUNT <> 0 THROW 52100, N'请在独立连接中运行测试', 1;
EXEC sys.sp_set_session_context @key=N'employee_id', @value=NULL;
EXEC sys.sp_set_session_context @key=N'inventory_source', @value=NULL;
DECLARE @count BIGINT = (SELECT COUNT_BIG(*) FROM dbo.inventory_audit);
DECLARE @a INT, @b INT, @employee INT, @batch_material INT;
SELECT @employee = employee_id FROM dbo.employee WHERE employee_code='E003';
BEGIN TRANSACTION;
BEGIN TRY
    INSERT dbo.material(material_code,material_name,unit,cost_price)
    VALUES ('W11-AUDIT-A',N'审计测试甲',N'克',1), ('W11-AUDIT-B',N'审计测试乙',N'克',1);
    SELECT @a=material_id FROM dbo.material WHERE material_code='W11-AUDIT-A';
    SELECT @b=material_id FROM dbo.material WHERE material_code='W11-AUDIT-B';
    IF (SELECT COUNT(*) FROM dbo.inventory_audit WHERE material_id IN (@a,@b)
        AND change_type=N'插入' AND quantity_before=0 AND quantity_after=0
        AND employee_id IS NULL AND source=N'直接SQL') <> 2
        THROW 52100, N'原料自动创建库存时插入审计失败', 1;

    UPDATE dbo.inventory SET quantity=10 WHERE material_id IN (@a,@b);
    IF (SELECT COUNT(*) FROM dbo.inventory_audit WHERE material_id IN (@a,@b)
        AND quantity_before=0 AND quantity_after=10 AND delta=10 AND change_type=N'增加') <> 2
        THROW 52100, N'多行增加审计失败', 1;
    EXEC sys.sp_set_session_context @key=N'employee_id', @value=@employee;
    EXEC sys.sp_set_session_context @key=N'inventory_source', @value=N'SQL测试';
    UPDATE dbo.inventory SET quantity=7 WHERE material_id=@a;
    UPDATE dbo.inventory SET storage_location=N'测试架' WHERE material_id=@a;
    IF (SELECT COUNT(*) FROM dbo.inventory_audit WHERE material_id=@a AND employee_id=@employee
        AND source=N'SQL测试' AND ((change_type=N'减少' AND delta=-3)
                              OR (change_type=N'修改' AND delta=0))) <> 2
        THROW 52100, N'减少或元数据更新审计失败', 1;

    EXEC dbo.sp_inventory_adjust @a, 1, N'测试过程身份', @employee;
    IF NOT EXISTS (SELECT 1 FROM dbo.inventory_audit WHERE material_id=@a
        AND source=N'sp_inventory_adjust' AND employee_id=@employee
        AND quantity_before=7 AND quantity_after=8)
        THROW 52100, N'过程员工记录失败', 1;
    IF CONVERT(INT,SESSION_CONTEXT(N'employee_id')) <> @employee
       OR CONVERT(NVARCHAR(50),SESSION_CONTEXT(N'inventory_source')) <> N'SQL测试'
        THROW 52100, N'过程未恢复调用者上下文', 1;

    EXECUTE AS USER='app_user';
    BEGIN TRY
        EXEC dbo.sp_inventory_adjust @a, -1, N'受限身份', @employee;
    END TRY
    BEGIN CATCH
        REVERT;
        THROW;
    END CATCH;
    REVERT;
    IF NOT EXISTS (SELECT 1 FROM dbo.inventory_audit WHERE material_id=@a
        AND source=N'sp_inventory_adjust' AND employee_id=@employee AND delta=-1)
        THROW 52100, N'受限身份写入审计失败', 1;

    DELETE dbo.inventory WHERE material_id=@b;
    INSERT dbo.inventory(material_id,quantity) VALUES (@b,3);
    DELETE dbo.inventory_log WHERE material_id=@a;
    DELETE dbo.inventory WHERE material_id IN (@a,@b);
    IF (SELECT COUNT(*) FROM dbo.inventory_audit WHERE material_id IN (@a,@b) AND change_type=N'删除') <> 3
       OR NOT EXISTS (SELECT 1 FROM dbo.inventory_audit WHERE material_id=@b
                      AND change_type=N'插入' AND quantity_before=0 AND quantity_after=3)
        THROW 52100, N'单行插入或单行多行删除审计失败', 1;
    DELETE dbo.material WHERE material_id IN (@a,@b);
    IF NOT EXISTS (SELECT 1 FROM dbo.inventory_audit WHERE material_id=@a AND material_code='W11-AUDIT-A')
        THROW 52100, N'原料删除后审计快照丢失', 1;

    SELECT material_code,quantity_before,quantity_after,delta,change_type,employee_id,source,changed_at
    FROM dbo.inventory_audit WHERE material_id IN (@a,@b) ORDER BY audit_id;
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    EXEC sys.sp_set_session_context @key=N'employee_id', @value=NULL;
    EXEC sys.sp_set_session_context @key=N'inventory_source', @value=NULL;
    THROW;
END CATCH;
EXEC sys.sp_set_session_context @key=N'employee_id', @value=NULL;
EXEC sys.sp_set_session_context @key=N'inventory_source', @value=NULL;
IF (SELECT COUNT_BIG(*) FROM dbo.inventory_audit) <> @count
    THROW 52100, N'事务回滚后残留审计记录', 1;

SELECT TOP(1) @batch_material=i.material_id FROM dbo.inventory i
WHERE EXISTS(SELECT 1 FROM dbo.material_batch b WHERE b.material_id=i.material_id);
DECLARE @error INT;
BEGIN TRY
    BEGIN TRANSACTION;
    UPDATE dbo.inventory SET quantity=quantity+1 WHERE material_id=@batch_material;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @error=ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF ISNULL(@error,0) <> 50001 OR (SELECT COUNT_BIG(*) FROM dbo.inventory_audit) <> @count
    THROW 52100, N'一致性拒绝操作或无残留验证失败', 1;
IF OBJECTPROPERTY(OBJECT_ID('dbo.trg_inventory_audit'),'ExecIsLastUpdateTrigger')<>1
   OR OBJECTPROPERTY(OBJECT_ID('dbo.trg_inv_batch_consistency'),'ExecIsFirstUpdateTrigger')<>1
    THROW 52100, N'触发器顺序不正确', 1;
SELECT N'审计专项通过' AS result, @error AS rejected_error,
       @count AS audit_count_before, COUNT_BIG(*) AS audit_count_after
FROM dbo.inventory_audit;
GO
