/* User-confirmed teaching addon material master data, 2026-10-29.
   No new tables; no quantity, batch or historical transaction is fabricated.
   Cost defaults to 0 (not maintained); shelf-life fields stay NULL (not provided).
   Run with an explicit target database; safe to repeat, conflicting master data is rejected.
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
IF DB_NAME()<>N'HeyTeaStoreDB' AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]%'
    THROW 50210,N'请显式选择HeyTeaStoreDB或独立副本。',1;
IF @@TRANCOUNT<>0 OR (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0 AND object_id<>ISNULL(OBJECT_ID(N'dbo.inventory_audit',N'U'),0))<>19
    THROW 50210,N'需要无外层事务的v1.0数据库。',1;
IF NOT EXISTS(SELECT 1 FROM sys.triggers WHERE name=N'trg_material_new_inventory' AND is_disabled=0)
    THROW 50210,N'需要启用自动建立库存的触发器。',1;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @materials TABLE(code varchar(20),name nvarchar(50),unit nvarchar(10));
    INSERT @materials VALUES('M019',N'芋圆',N'克'),('M020',N'芋头泥',N'克'),
                            ('M021',N'椰椰雪糕',N'个'),('M022',N'桂花冻',N'克');
    IF EXISTS(SELECT 1 FROM @materials x JOIN dbo.material m WITH(UPDLOCK,HOLDLOCK) ON m.material_code=x.code
              WHERE m.material_name<>x.name OR m.unit<>x.unit)
        THROW 50211,N'原料编号已有不同名称或单位，拒绝覆盖。',1;
    IF EXISTS(SELECT 1 FROM @materials x JOIN dbo.material m ON m.material_name=x.name
              WHERE m.material_code<>x.code)
        THROW 50211,N'同名原料已有其他编号，请先核对映射。',1;
    INSERT dbo.material(material_code,material_name,unit)
    SELECT x.code,x.name,x.unit FROM @materials x
    WHERE NOT EXISTS(SELECT 1 FROM dbo.material m WITH(UPDLOCK,HOLDLOCK) WHERE m.material_code=x.code);
    /* inventory is created by the trigger with zero quantity; never insert it twice. */
    IF EXISTS(SELECT 1 FROM @materials x JOIN dbo.material m ON m.material_code=x.code
              LEFT JOIN dbo.inventory i ON i.material_id=m.material_id WHERE i.material_id IS NULL)
        THROW 50212,N'原料未自动创建库存，请核对触发器。',1;
    COMMIT;
    SELECT m.material_code,m.material_name,m.unit,m.cost_price,m.shelf_life_days,i.quantity
    FROM @materials x JOIN dbo.material m ON m.material_code=x.code
    JOIN dbo.inventory i ON i.material_id=m.material_id ORDER BY m.material_code;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
