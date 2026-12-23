/* ============================================================
   第六周 · 迁移脚本 migration.sql：v0.1 → 目标结构
   ------------------------------------------------------------
   负责人 ：组员二（脚本流）
   数据库 ：HeyTeaStoreDB
   依据   ：《重构方案.md》§三「目标模式 DDL」、§七「迁移执行约定」
   ------------------------------------------------------------
   【初始状态声明】运行本脚本前，数据库必须处于：
     · v0.1 结构：17 张表（session 1/sql/09_full_setup.sql 一键装载）
     · constraint.sql 第 1 节补充约束已应用
     · 结构指纹：17 表 / 113 列 / 17 PK / 25 FK / 11 UQ / 47 CK / 24 DF / 3 UX / 4 视图
     · 样例数据：02 / 04 / 06 已装载；各表行数见《迁移前基线结果.md》§2.2
     · 迁移前必须备份（任务书要求）——.bak 由组员三归档
   本脚本**不要求幂等**：每步前做重复检查，对象已存在则跳过并打印提示；
   重复执行所需的前提仍是上面这套初始状态。
   【旧表处理】本迁移为**纯增量**：17 张既有表全部**保留**，不删表、不改名、不重建，
     仅 restock_record 增加一个可空列 supplier_id；既有行数必须与基线完全一致（步骤 8 校验）。
   【数据迁移】无源数据可迁移：v0.1 中供应商信息无处可写（D1 实证），故 supplier /
     material_supplier 建空表；restock_record 的历史 5 行 supplier_id 保持 NULL。
   ------------------------------------------------------------
   【执行顺序】
     步骤 0 前置检查
     步骤 1 建 supplier
     步骤 2 建 material_supplier
     步骤 3 restock_record 加 supplier_id
     步骤 4 装触发器前复核 Σ 不变式（必须 0 行不一致）
     步骤 5 触发器一（库存总量与批次剩余一致性校验）
     步骤 6 触发器二（新原料自动建库存行）
     步骤 7 触发器三（恢复必有预扣，可选增强）
     步骤 8 行数对照（迁移前基线 / 迁移后实际）
   【失败恢复】每步包在事务里，失败即回滚并中断；已打印的步骤即「已完成清单」。
   【执行日志】留档方式：
     sqlcmd -S . -E -C -b -d HeyTeaStoreDB -i migration.sql > 迁移执行日志.txt 2>&1
   ------------------------------------------------------------
   【触发器错误号约定】回归用例按号断言
     50001 = 触发器一：有批次原料的库存总量 ≠ 批次剩余合计
     50002 = 保留号（第五周 D15B 原型的批次侧触发器，最终方案未采用，本库不装）
     50003 = 触发器三：恢复流水缺少同单同原料的预扣流水
   ------------------------------------------------------------
   【配套操作顺序规则】批次侧先写、库存侧后写、同一事务
     —— 触发器一的要求：批次入库/扣减与库存总量变更必须按此顺序、在同一事务内完成，
        否则触发器按设计报 50001。
   ============================================================ */

/* 目标库由sqlcmd -d或SSMS当前库选择；不再覆盖调用者选择。 */
IF DB_NAME()<>N'HeyTeaStoreDB' AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]%'
    THROW 50009,N'迁移目标须为HeyTeaStoreDB或其明确命名的独立副本。',1;
IF @@TRANCOUNT<>0
    THROW 50009,N'迁移应使用无外层事务的独立连接。',1;
GO

SET NOCOUNT ON;
GO


/* ============================================================
   步骤 0 · 前置检查：确认当前库确实是 v0.1 初始状态
   ============================================================ */

DECLARE @tbl INT = (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped = 0);
DECLARE @fk  INT = (SELECT COUNT(*) FROM sys.foreign_keys);
DECLARE @uq  INT = (SELECT COUNT(*) FROM sys.key_constraints WHERE type = 'UQ');
DECLARE @ck  INT = (SELECT COUNT(*) FROM sys.check_constraints);
DECLARE @df  INT = (SELECT COUNT(*) FROM sys.default_constraints);
DECLARE @ux  INT = (SELECT COUNT(*) FROM sys.indexes WHERE is_unique = 1 AND has_filter = 1
                    AND object_id IN (SELECT object_id FROM sys.tables WHERE is_ms_shipped = 0));

PRINT N'【步骤 0】 前置检查';
PRINT N'  表数 = ' + CAST(@tbl AS varchar(10))
    + N'（初始状态应为 17；若为 19 说明已迁移过，后续步骤将逐项跳过）';
PRINT N'  FK = ' + CAST(@fk AS varchar(10)) + N' / UQ = ' + CAST(@uq AS varchar(10))
    + N' / CK = ' + CAST(@ck AS varchar(10)) + N' / DF = ' + CAST(@df AS varchar(10))
    + N' / 筛选唯一索引 = ' + CAST(@ux AS varchar(10));
PRINT N'  初始状态指纹应为：17 表 / 17 PK / 25 FK / 11 UQ / 47 CK / 24 DF / 3 UX';

IF @tbl = 0
BEGIN
    ;THROW 50010, N'前置检查失败：当前库没有任何用户表，可能连错了数据库。', 1;
END

IF OBJECT_ID(N'dbo.orders', N'U') IS NULL
   OR OBJECT_ID(N'dbo.material_batch', N'U') IS NULL
   OR OBJECT_ID(N'dbo.inventory_log', N'U') IS NULL
   OR OBJECT_ID(N'dbo.restock_record', N'U') IS NULL
BEGIN
    ;THROW 50011, N'前置检查失败：缺核心表（orders / material_batch / inventory_log / restock_record），当前库不是 v0.1 初始状态。', 1;
END

IF @tbl NOT IN(17,19)
 OR @ck<>47 OR @df<>24 OR @ux<>3
 OR (SELECT COUNT(*) FROM sys.key_constraints WHERE type='PK')<>@tbl
 OR (SELECT COUNT(*) FROM sys.views WHERE is_ms_shipped=0)<>4
 OR (@tbl=17 AND (@fk<>25 OR @uq<>11))
 OR (@tbl=19 AND (@fk<>28 OR @uq<>13))
 OR EXISTS(SELECT 1 FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1)
 OR EXISTS(SELECT 1 FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1)
BEGIN
    ;THROW 50011,N'初始结构指纹不符；须完整v0.1或已完成的目标结构，部分失败状态请先按记录恢复。',1;
END

PRINT N'  前置检查通过。';
GO


/* ============================================================
   步骤 1 · 建 supplier（供应商档案，强实体）
   ============================================================ */

IF OBJECT_ID(N'dbo.supplier', N'U') IS NOT NULL
    PRINT N'【步骤 1】 跳过：dbo.supplier 已存在。';
ELSE
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION;

        CREATE TABLE dbo.supplier (
            supplier_id    INT IDENTITY(1,1) NOT NULL,
            supplier_code  VARCHAR(20)       NOT NULL,
            supplier_name  NVARCHAR(100)     NOT NULL,
            contact_person NVARCHAR(60)      NULL,
            phone          VARCHAR(11)       NULL,
            address        NVARCHAR(200)     NULL,
            CONSTRAINT PK_supplier      PRIMARY KEY (supplier_id),
            CONSTRAINT UQ_supplier_code UNIQUE (supplier_code)
        );

        DECLARE @cols1 INT = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.supplier'));
        PRINT N'【步骤 1】 完成：创建 dbo.supplier，' + CAST(@cols1 AS varchar(10)) + N' 列，0 行（v0.1 无供应商源数据，不灌数据）。';

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        PRINT N'【步骤 1】 失败，已回滚：' + ERROR_MESSAGE();
        THROW;
    END CATCH
END
GO


/* ============================================================
   步骤 2 · 建 material_supplier（供应关系，关联实体，M:N 具体化）
   ============================================================ */

IF OBJECT_ID(N'dbo.material_supplier', N'U') IS NOT NULL
    PRINT N'【步骤 2】 跳过：dbo.material_supplier 已存在。';
ELSE
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION;

        CREATE TABLE dbo.material_supplier (
            ms_id         INT IDENTITY(1,1) NOT NULL,
            material_id   INT               NOT NULL,
            supplier_id   INT               NOT NULL,
            supply_price  DECIMAL(10,2)     NULL,
            min_order_qty DECIMAL(10,2)     NULL,
            CONSTRAINT PK_material_supplier    PRIMARY KEY (ms_id),
            CONSTRAINT UQ_ms_material_supplier UNIQUE (material_id, supplier_id),
            CONSTRAINT FK_ms_material          FOREIGN KEY (material_id) REFERENCES dbo.material(material_id),
            CONSTRAINT FK_ms_supplier          FOREIGN KEY (supplier_id) REFERENCES dbo.supplier(supplier_id)
        );

        DECLARE @cols2 INT = (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.material_supplier'));
        PRINT N'【步骤 2】 完成：创建 dbo.material_supplier，' + CAST(@cols2 AS varchar(10)) + N' 列，0 行、2 个外码、1 个复合唯一码。';

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        PRINT N'【步骤 2】 失败，已回滚：' + ERROR_MESSAGE();
        THROW;
    END CATCH
END
GO


/* ============================================================
   步骤 3 · restock_record 加可空外码 supplier_id
   ------------------------------------------------------------
   可空：历史补货记录（迁移前基线为 5 行）无供应商来源，迁移后保持 NULL，无损；
   新增采购按实际供应商回填。
   ============================================================ */

IF COL_LENGTH(N'dbo.restock_record', N'supplier_id') IS NOT NULL
    PRINT N'【步骤 3】 跳过：restock_record.supplier_id 已存在。';
ELSE
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION;

        ALTER TABLE dbo.restock_record
            ADD supplier_id INT NULL
                CONSTRAINT FK_restock_record_supplier FOREIGN KEY REFERENCES dbo.supplier(supplier_id);

        PRINT N'【步骤 3】 完成：restock_record 增加可空外码 supplier_id。';

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        PRINT N'【步骤 3】 失败，已回滚：' + ERROR_MESSAGE();
        THROW;
    END CATCH
END
GO

/* 新加的列必须在**下一个批次**里才能引用：
   同一批次是先编译后执行，编译时 supplier_id 还不存在，引用会报「列名无效」(207)。 */
IF COL_LENGTH(N'dbo.restock_record', N'supplier_id') IS NOT NULL
BEGIN
    DECLARE @n3 INT, @null3 INT;
    SELECT @n3 = COUNT(*), @null3 = SUM(CASE WHEN supplier_id IS NULL THEN 1 ELSE 0 END)
    FROM dbo.restock_record;
    PRINT N'【步骤 3 校验】 restock_record 现有 ' + CAST(@n3 AS varchar(10)) + N' 行，其中 '
        + CAST(ISNULL(@null3, 0) AS varchar(10)) + N' 行为 NULL（历史行无供应商来源，符合预期）。';
END
GO


/* ============================================================
   步骤 4 · 装触发器前复核 Σ 不变式（必须 0 行不一致）
   ------------------------------------------------------------
   口径与《迁移前基线结果.md》§六一致：只覆盖启用了批次管理的原料
   （INNER JOIN material_batch）。未启用批次的原料不参与校验。
   触发器一装上后只对「写入时刻」校验，装之前必须先确认存量数据是干净的。
   ============================================================ */

DECLARE @bad INT = (
    SELECT COUNT(*) FROM (
        SELECT i.material_id
        FROM dbo.inventory i
        JOIN dbo.material m ON m.material_id = i.material_id
        JOIN dbo.material_batch b ON b.material_id = i.material_id
        GROUP BY i.material_id, i.quantity
        HAVING i.quantity <> SUM(b.remaining_quantity)
    ) x
);
DECLARE @batched INT = (SELECT COUNT(DISTINCT material_id) FROM dbo.material_batch);

PRINT N'【步骤 4】 Σ 不变式复核：启用批次的原料 ' + CAST(@batched AS varchar(10))
    + N' 种，不一致 ' + CAST(@bad AS varchar(10)) + N' 行。';

IF @bad > 0
BEGIN
    ;THROW 50012, N'步骤 4 未通过：存量数据存在 Σ 批次剩余 ≠ 库存总量的原料，先修数据再装触发器一。', 1;
END

PRINT N'【步骤 4】 通过：可以安装触发器一。';
GO


/* ============================================================
   步骤 5 · 触发器一：库存总量与批次剩余一致性校验（错误号 50001）
   ------------------------------------------------------------
   装在 inventory 侧（批次侧已验证会时序误伤，见《重构方案》§3.4 D15B）；
   条件化：只检查「存在批次」的原料，未启用批次的原料不参与。
   ============================================================ */

IF OBJECT_ID(N'dbo.trg_inv_batch_consistency', N'TR') IS NOT NULL
    PRINT N'【步骤 5】 跳过：触发器一 dbo.trg_inv_batch_consistency 已存在。';
ELSE
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION;

        EXEC(N'
CREATE TRIGGER dbo.trg_inv_batch_consistency
ON dbo.inventory
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1
        FROM inserted i
        WHERE EXISTS (SELECT 1 FROM dbo.material_batch b WHERE b.material_id = i.material_id)
          AND i.quantity <> ISNULL((SELECT SUM(b2.remaining_quantity)
                                    FROM dbo.material_batch b2
                                    WHERE b2.material_id = i.material_id), 0)
    )
    BEGIN
        ROLLBACK TRANSACTION;
        ;THROW 50001, N''触发器拦截：有批次原料的库存总量与批次剩余合计不一致（批次侧先写、库存侧后写、同一事务）'', 1;
    END
END');

        PRINT N'【步骤 5】 完成：触发器一已装在 inventory 侧，错误号 50001。';

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        PRINT N'【步骤 5】 失败，已回滚：' + ERROR_MESSAGE();
        THROW;
    END CATCH
END
GO


/* ============================================================
   步骤 6 · 触发器二：新原料自动建库存行（无错误号）
   ------------------------------------------------------------
   消除 D5 的「新增原料 → 记流水被外码 547 拒绝」排障场景；
   quantity / safety_stock 初值 0，storage_location 为 NULL。
   ============================================================ */

IF OBJECT_ID(N'dbo.trg_material_new_inventory', N'TR') IS NOT NULL
    PRINT N'【步骤 6】 跳过：触发器二 dbo.trg_material_new_inventory 已存在。';
ELSE
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION;

        EXEC(N'
CREATE TRIGGER dbo.trg_material_new_inventory
ON dbo.material
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dbo.inventory (material_id, quantity, safety_stock, storage_location)
    SELECT material_id, 0, 0, NULL FROM inserted;
END');

        PRINT N'【步骤 6】 完成：触发器二已装在 material 侧，新原料自动建 inventory 行。';

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        PRINT N'【步骤 6】 失败，已回滚：' + ERROR_MESSAGE();
        THROW;
    END CATCH
END
GO


/* ============================================================
   步骤 7 · 触发器三：恢复必有预扣（可选增强，错误号 50003）
   ------------------------------------------------------------
   只做「恢复必有预扣」单向——恢复总是晚于预扣，单条 INSERT 上判定安全；
   「预扣必须配平」方向不做（时序不允许，D15B 同类误伤），保留应用层口径。
   可选增强：把 @装触发器三 置 0 即跳过。全组未确认前默认执行。
   ============================================================ */

DECLARE @装触发器三 BIT = 1;

IF @装触发器三 = 0
    PRINT N'【步骤 7】 跳过：可选增强，本次未启用。';
ELSE IF OBJECT_ID(N'dbo.trg_restore_requires_hold', N'TR') IS NOT NULL
    PRINT N'【步骤 7】 跳过：触发器三 dbo.trg_restore_requires_hold 已存在。';
ELSE
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION;

        EXEC(N'
CREATE TRIGGER dbo.trg_restore_requires_hold
ON dbo.inventory_log
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1
        FROM inserted i
        WHERE i.change_type = N''恢复'' AND i.order_id IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM dbo.inventory_log h
                          WHERE h.change_type = N''预扣''
                            AND h.order_id = i.order_id
                            AND h.material_id = i.material_id)
    )
    BEGIN
        ROLLBACK TRANSACTION;
        ;THROW 50003, N''触发器拦截：恢复流水缺少同单同原料的预扣流水（凭空恢复）'', 1;
    END
END');

        PRINT N'【步骤 7】 完成：触发器三已装在 inventory_log 侧，错误号 50003。';

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        PRINT N'【步骤 7】 失败，已回滚：' + ERROR_MESSAGE();
        THROW;
    END CATCH
END
GO


/* ============================================================
   步骤 8 · 行数对照：迁移前基线 / 迁移后实际
   ------------------------------------------------------------
   迁移前数字取自《迁移前基线结果.md》§2.2（本机实测），此处硬编码以便脚本自证；
   预期所有既有表「一致」，新增两表为 0 行。
   ============================================================ */

DECLARE @基线 TABLE (表名 sysname, 迁移前 INT);
INSERT INTO @基线 (表名, 迁移前) VALUES
    (N'category', 5), (N'employee', 5), (N'inventory', 18), (N'inventory_log', 46),
    (N'loss_record', 8), (N'material', 18), (N'material_batch', 12), (N'member', 10),
    (N'option', 16), (N'order_item', 71), (N'orders', 42), (N'product', 11),
    (N'product_spec_price', 4), (N'recipe', 24), (N'restock_record', 5),
    (N'restock_request', 8), (N'spec', 4);

SELECT  b.表名,
        b.迁移前                              AS 迁移前基线,
        ISNULL(a.行数, 0)                     AS 迁移后实际,
        CASE WHEN ISNULL(a.行数, 0) = b.迁移前 THEN N'一致' ELSE N'不一致' END AS 结论
FROM @基线 b
LEFT JOIN (
    SELECT t.name AS 表名, SUM(p.rows) AS 行数
    FROM sys.tables t
    JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
    WHERE t.is_ms_shipped = 0
    GROUP BY t.name
) a ON a.表名 = b.表名
ORDER BY b.表名;

-- 迁移后结构指纹
SELECT  (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped = 0)                         AS 表,
        (SELECT COUNT(*) FROM sys.key_constraints WHERE type = 'PK')                      AS PK,
        (SELECT COUNT(*) FROM sys.foreign_keys)                                           AS FK,
        (SELECT COUNT(*) FROM sys.key_constraints WHERE type = 'UQ')                      AS UQ,
        (SELECT COUNT(*) FROM sys.check_constraints)                                      AS CK,
        (SELECT COUNT(*) FROM sys.default_constraints)                                    AS DF,
        (SELECT COUNT(*) FROM sys.indexes WHERE is_unique = 1 AND has_filter = 1
             AND object_id IN (SELECT object_id FROM sys.tables WHERE is_ms_shipped = 0)) AS 筛选唯一索引,
        (SELECT COUNT(*) FROM sys.triggers WHERE parent_class_desc = 'OBJECT_OR_COLUMN')  AS 触发器;

-- 新增表行数（预期 0）
SELECT  N'supplier' AS 表, COUNT(*) AS 行数 FROM dbo.supplier
UNION ALL SELECT N'material_supplier', COUNT(*) FROM dbo.material_supplier;
GO


/* ============================================================
   迁移结束标记
   ============================================================ */

PRINT N'=== migration.sql 执行完毕：v0.1 → 目标结构 ===';
PRINT N'下一步：跑 regression.sql，把结果与《迁移前基线结果.md》做三列对比。';
GO
