/* Explicitly authorized teaching stock, not real procurement or shelf-life data.
   One initial receipt only; reruns never refill consumed stock or reset thresholds.
   Run separately from schema installation. All four materials commit together.
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
IF DB_NAME()<>N'HeyTeaStoreDB' AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 50230,N'教学备料仅允许在明确指定的课程库或独立测试库执行。',1;
IF @@TRANCOUNT<>0 OR (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0 AND object_id<>ISNULL(OBJECT_ID(N'dbo.inventory_audit',N'U'),0))<>19
    THROW 50230,N'需要无外层事务的v1.0课程库。',1;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @seed TABLE(code varchar(20),unit nvarchar(10),stock decimal(10,2),safety decimal(10,2));
    INSERT @seed VALUES('M019',N'克',900,300),('M020',N'克',900,300),
                       ('M021',N'个',30,10),('M022',N'克',900,300);
    DECLARE @marker nvarchar(100)=N'DEMO-ADDON-INITIAL-v1：教学样例入库，非真实采购；未提供效期，不建立批次';
    IF (SELECT COUNT(*) FROM @seed s JOIN dbo.material m ON m.material_code=s.code AND m.unit=s.unit)<>4
        THROW 50231,N'加料原料缺失或单位不符，请先执行customization_materials.sql。',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.employee WHERE employee_id=3 AND role=N'库管员' AND account_status=N'正常')
        THROW 50231,N'教学库管员E003不可用，请核对操作人。',1;
    DECLARE @locked int;
    SELECT @locked=COUNT(*) FROM dbo.inventory i WITH(UPDLOCK,HOLDLOCK)
    JOIN dbo.material m ON m.material_id=i.material_id JOIN @seed s ON s.code=m.material_code;
    IF @locked<>4 THROW 50231,N'加料库存档案不完整。',1;
    IF EXISTS(SELECT 1 FROM dbo.inventory_log l JOIN dbo.material m ON m.material_id=l.material_id
              JOIN @seed s ON s.code=m.material_code WHERE l.remark=@marker
              GROUP BY l.material_id HAVING COUNT(*)<>1)
        THROW 50231,N'教学入库标记重复，请人工核查，不自动修复。',1;
    DECLARE @pending TABLE(material_id int PRIMARY KEY,stock decimal(10,2),safety decimal(10,2));
    INSERT @pending SELECT m.material_id,s.stock,s.safety FROM @seed s
    JOIN dbo.material m ON m.material_code=s.code
    WHERE NOT EXISTS(SELECT 1 FROM dbo.inventory_log l WITH(UPDLOCK,HOLDLOCK)
                     WHERE l.material_id=m.material_id AND l.remark=@marker);
    IF EXISTS(SELECT 1 FROM @pending p JOIN dbo.inventory i ON i.material_id=p.material_id
              WHERE i.quantity<>0 OR i.safety_stock<>0)
       OR EXISTS(SELECT 1 FROM @pending p JOIN dbo.material_batch b ON b.material_id=p.material_id)
       OR EXISTS(SELECT 1 FROM @pending p JOIN dbo.inventory_log l ON l.material_id=p.material_id)
        THROW 50232,N'未初始化原料已有库存、阈值、批次或流水，请人工核对；拒绝覆盖。',1;
    UPDATE i SET quantity=p.stock,safety_stock=p.safety
    FROM dbo.inventory i JOIN @pending p ON p.material_id=i.material_id;
    INSERT dbo.inventory_log(material_id,change_type,quantity,employee_id,remark)
    SELECT material_id,N'入库',stock,3,@marker FROM @pending;
    DECLARE @added int=@@ROWCOUNT;
    COMMIT;
    SELECT @added AS teaching_receipts_added;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
