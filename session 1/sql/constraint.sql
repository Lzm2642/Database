/* ============================================================
   第四周 · 完整性约束脚本 constraint.sql
   ------------------------------------------------------------
   负责人 ：组员一（数据库结构、样例数据、CRUD 与完整性约束）
   数据库 ：HeyTeaStoreDB
   执行顺序：01 → 02 → 03 → 04 → 05 → 06 → 07 → 08 → 【constraint.sql】
   前置条件：库与表已由 01 / 03 / 05 建好，样例数据已由 02 / 04 / 06 装载。
   ------------------------------------------------------------
   【任务书对应】第四周分工 §二·组员一 第 3、4 条：
     · 「编写 constraint.sql，补充并验证主键、外键、UNIQUE、CHECK、
        DEFAULT 和空值规则。约束必须在数据库中实际生效，不能只写在报告中。」
     · 「为每类关键约束准备正反例：合法数据应成功写入，违反规则的数据应
        失败；记录执行语句、预期结果和实际结果。」
   ------------------------------------------------------------
   【本脚本做四件事】
     第 1 节  补充约束 —— 把核对下来缺的一条补上（幂等，已存在则跳过）
     第 2 节  约束清单 —— 从数据字典读出六类约束，逐类列出并统计
     第 3 节  非空与默认值逐字段核对 —— 对照第二周字典的「空」「默认」两列
     第 4 节  正反例验证 —— 31 条用例，逐条给出预期与实际

   【怎么用】
     第 1—3 节是只读的，直接跑。
     第 4 节把全部正反例包在一个事务里，跑完自动 ROLLBACK，
     **不会在样例数据里留下任何测试行**，可以反复执行。
     最后会输出一张「验证结果」表和一行的汇总：
         不符合预期 = 0  →  全部约束都在实际生效。
   ------------------------------------------------------------
   【第 4 节的写法】每条用例用 BEGIN TRY / BEGIN CATCH 包住：
     写进去了  → 记「写入成功」；被拒绝了 → 记错误号和报错原文。
     再和「预期」一比，结论列直接标出「符合预期 / 不符合预期」。
     这样一次执行就能拿到完整的证据表，不需要逐条放开跑、
     再靠人眼去认哪条报错是哪条约束。
   ============================================================ */

USE [HeyTeaStoreDB];
GO

SET NOCOUNT ON;
GO

/* ------------------------------------------------------------
   【必要设置】orders、employee 上有筛选唯一索引，
   这两张表的 INSERT / UPDATE / DELETE 都要求 QUOTED_IDENTIFIER 为 ON。
   SSMS 默认 ON，sqlcmd 默认 OFF，显式写死保证两种方式都能跑。
   ------------------------------------------------------------ */
SET QUOTED_IDENTIFIER ON;
GO


/* ============================================================
   第 1 节 · 补充约束
   ------------------------------------------------------------
   【为什么要补这一条】对照第二周字典逐个字段核下来，六类约束里
   五类齐全（主码 17 / 外码 25 / 候选码 11+3 / 检查 46 / 默认值 24），
   非空与默认值逐字段无出入，**唯一缺的是下面这条域检查**：

     week2-relational-schema.md §2.11 给 member.phone 定义的域是
     「11 位手机号」，但 03_create_order_tables.sql 建表时只落了
     NOT NULL + UNIQUE，没落长度检查；而 §2.12 里同样是手机号的
     employee.phone 却有 CK_employee_phone 管着「要么为空，要么 11 位」。
     两张表的同一个业务含义，约束一个有一个没有，这是核对出来的不一致。

   补法与 employee 完全对齐：允许为空？不允许（member.phone 是必填），
   所以只判长度，不加 IS NULL 分支。

   【为什么写在这里而不是改 03】03 是第三周已交付的建表脚本，改动它
   还要连带重新生成 09_full_setup.sql。约束的「补充」本来就是第四周
   这件事，落在 constraint.sql 里最合适 —— 而且用 IF NOT EXISTS 包住，
   重复执行不会报错，空库重建时按顺序跑到这里就会把约束装上。
   ------------------------------------------------------------ */
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'CK_member_phone')
BEGIN
    ALTER TABLE dbo.member WITH CHECK
        ADD CONSTRAINT CK_member_phone CHECK (LEN(phone) = 11);

    PRINT N'已补充约束 CK_member_phone（member.phone 必须为 11 位）';
END
ELSE
BEGIN
    PRINT N'约束 CK_member_phone 已存在，跳过';
END
GO


/* ============================================================
   第 2 节 · 约束清单（从数据字典读出，不是照文档抄的）
   ------------------------------------------------------------
   这一段的意义：证明约束**真的在库里**，而不是只写在报告上。
   后面正反例的每一条，检的也都是这些实实在在存在的对象。
   ============================================================ */

/* ---- 2.1 主码（PRIMARY KEY）｜期望 17 行，17 张表各一条 ---- */
SELECT  t.name   AS 表名,
        kc.name  AS 主码约束名,
        c.name   AS 主码列,
        CASE c.is_identity WHEN 1 THEN N'自增' ELSE N'—' END AS 取值来源
FROM sys.key_constraints kc
JOIN sys.tables  t  ON t.object_id  = kc.parent_object_id
JOIN sys.index_columns ic ON ic.object_id = kc.parent_object_id
                         AND ic.index_id  = kc.unique_index_id
JOIN sys.columns c  ON c.object_id  = ic.object_id
                   AND c.column_id  = ic.column_id
WHERE kc.type = 'PK' AND t.is_ms_shipped = 0
ORDER BY t.name;
GO

/* ---- 2.2 外码（FOREIGN KEY）｜期望 25 行 ---- */
SELECT  fk.name  AS 外码名,
        tp.name  AS 子表,
        cp.name  AS 子表列,
        tr.name  AS 引用表,
        cr.name  AS 引用列
FROM sys.foreign_keys fk
JOIN sys.foreign_key_columns fkc ON fkc.constraint_object_id = fk.object_id
JOIN sys.tables  tp ON tp.object_id = fk.parent_object_id
JOIN sys.columns cp ON cp.object_id = tp.object_id AND cp.column_id = fkc.parent_column_id
JOIN sys.tables  tr ON tr.object_id = fk.referenced_object_id
JOIN sys.columns cr ON cr.object_id = tr.object_id AND cr.column_id = fkc.referenced_column_id
WHERE tp.is_ms_shipped = 0
ORDER BY tp.name, fk.name;
GO

/* ---- 2.3 候选码（UNIQUE）与筛选唯一索引｜期望 14 条、17 个列级行 ----
   前 11 条是普通 UNIQUE 约束；后 3 条是「筛选唯一索引」。
   为什么要用筛选唯一索引：SQL Server 的 UNIQUE 约束把两个 NULL 当成
   相同值，可空字段一旦写成 UNIQUE，第二行 NULL 就会被拒绝。改成
   CREATE UNIQUE INDEX ... WHERE col IS NOT NULL 才是正确写法。
   （对应正例 5、6 与反例 17）                                     */
SELECT  t.name  AS 表名,
        i.name  AS 唯一对象名,
        c.name  AS 列名,
        CASE WHEN i.is_unique_constraint = 1 THEN N'UNIQUE 约束'
             ELSE N'筛选唯一索引' END        AS 类型,
        ISNULL(i.filter_definition, N'—')    AS 筛选条件
FROM sys.indexes i
JOIN sys.tables  t  ON t.object_id  = i.object_id
JOIN sys.index_columns ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id
JOIN sys.columns c  ON c.object_id  = ic.object_id AND c.column_id = ic.column_id
WHERE i.is_unique = 1 AND i.is_primary_key = 0 AND t.is_ms_shipped = 0
ORDER BY t.name, i.name, ic.key_ordinal;
GO

/* ---- 2.4 检查约束（CHECK）｜期望 47 行（原 46 + 第 1 节补的 1）---- */
SELECT  t.name   AS 表名,
        cc.name  AS 约束名,
        cc.definition AS 表达式,
        CASE cc.is_disabled WHEN 1 THEN N'已停用' ELSE N'生效中' END AS 状态
FROM sys.check_constraints cc
JOIN sys.tables t ON t.object_id = cc.parent_object_id
WHERE t.is_ms_shipped = 0
ORDER BY t.name, cc.name;
GO

/* ---- 2.5 默认值（DEFAULT）｜期望 24 行 ---- */
SELECT  t.name AS 表名,
        c.name AS 列名,
        dc.name AS 默认值约束名,
        dc.definition AS 默认表达式
FROM sys.default_constraints dc
JOIN sys.tables  t ON t.object_id  = dc.parent_object_id
JOIN sys.columns c ON c.object_id  = dc.parent_object_id
                  AND c.column_id  = dc.parent_column_id
WHERE t.is_ms_shipped = 0
ORDER BY t.name, c.column_id;
GO

/* ---- 2.6 非空（NOT NULL）按表统计｜期望 17 行 ---- */
SELECT  t.name AS 表名,
        SUM(CASE WHEN c.is_nullable = 0 THEN 1 ELSE 0 END) AS 非空列,
        SUM(CASE WHEN c.is_nullable = 1 THEN 1 ELSE 0 END) AS 可空列,
        COUNT(*) AS 列合计
FROM sys.columns c
JOIN sys.tables  t ON t.object_id = c.object_id
WHERE t.is_ms_shipped = 0
GROUP BY t.name
ORDER BY t.name;
GO

/* ---- 2.7 六类约束汇总｜上面各节的数字在这里对总账 ---- */
SELECT N'主码 PK'        AS 约束类别, COUNT(*) AS 实际数量, 17 AS 期望数量 FROM sys.key_constraints kc JOIN sys.tables t ON t.object_id = kc.parent_object_id WHERE kc.type='PK' AND t.is_ms_shipped=0
UNION ALL SELECT N'外码 FK',        COUNT(*), 25 FROM sys.foreign_keys fk JOIN sys.tables t ON t.object_id = fk.parent_object_id WHERE t.is_ms_shipped=0
UNION ALL SELECT N'候选码 UNIQUE',   COUNT(*), 11 FROM sys.key_constraints kc JOIN sys.tables t ON t.object_id = kc.parent_object_id WHERE kc.type='UQ' AND t.is_ms_shipped=0
UNION ALL SELECT N'筛选唯一索引',     COUNT(*),  3 FROM sys.indexes i JOIN sys.tables t ON t.object_id = i.object_id WHERE i.is_unique=1 AND i.is_primary_key=0 AND i.has_filter=1 AND t.is_ms_shipped=0
UNION ALL SELECT N'检查 CHECK',      COUNT(*), 47 FROM sys.check_constraints cc JOIN sys.tables t ON t.object_id = cc.parent_object_id WHERE t.is_ms_shipped=0
UNION ALL SELECT N'默认值 DEFAULT',   COUNT(*), 24 FROM sys.default_constraints dc JOIN sys.tables t ON t.object_id = dc.parent_object_id WHERE t.is_ms_shipped=0;
GO


/* ============================================================
   第 3 节 · 非空与默认值逐字段核对
   ------------------------------------------------------------
   任务书把「是否允许空值」单独列成一类，但它不是独立对象，
   而是列属性，所以在数据字典里表现成 sys.columns 的两列。
   这张表拿去找 week2-relational-schema.md 每张表的「空」「默认」
   两列对 —— 对完的结果记在《约束验证结果》里，这里是原始输出。
   ============================================================ */
SELECT  t.name AS 表名,
        c.column_id AS 序,
        c.name AS 列名,
        CONCAT(
            TYPE_NAME(c.user_type_id),
            CASE WHEN TYPE_NAME(c.user_type_id) IN ('nvarchar','nchar','varchar','char','varbinary','binary')
                 THEN CONCAT('(',
                        CASE WHEN c.max_length = -1 THEN 'MAX'
                             ELSE CAST(c.max_length /
                                  CASE WHEN TYPE_NAME(c.user_type_id) IN ('nvarchar','nchar')
                                       THEN 2 ELSE 1 END AS VARCHAR(10))
                        END, ')')
                 WHEN TYPE_NAME(c.user_type_id) IN ('decimal','numeric')
                 THEN CONCAT('(', c.precision, ',', c.scale, ')')
                 ELSE '' END
        ) AS 类型,
        CASE c.is_nullable WHEN 0 THEN N'否' ELSE N'是' END AS 允许空,
        CASE c.is_identity WHEN 1 THEN N'自增'
             ELSE ISNULL(dc.definition, N'—') END        AS 默认值
FROM sys.columns c
JOIN sys.tables  t ON t.object_id = c.object_id
LEFT JOIN sys.default_constraints dc ON dc.parent_object_id = c.object_id
                                    AND dc.parent_column_id = c.column_id
WHERE t.is_ms_shipped = 0
ORDER BY t.name, c.column_id;
GO


/* ============================================================
   第 4 节 · 正反例验证（31 条）
   ------------------------------------------------------------
   全部包在一个事务里，跑完 ROLLBACK，样例数据不留痕、可反复执行。
   SET XACT_ABORT OFF 是必需的：约束冲突只回滚当前语句，
   事务本身还能继续用；若为 ON，一次冲突就把整个事务变成不可提交状态，
   后面的用例就全废了。
   ============================================================ */
SET XACT_ABORT OFF;
GO

BEGIN TRY
    BEGIN TRANSACTION;

    /* ---- 取几条真实存在的值当"参照物"，避免把 ID 写死 ---- */
    DECLARE @cat_id   INT = (SELECT MIN(category_id) FROM dbo.category);
    DECLARE @prod_id  INT = (SELECT MIN(product_id)  FROM dbo.product);
    DECLARE @mat_id   INT = (SELECT MIN(material_id) FROM dbo.material);
    DECLARE @emp_id   INT = (SELECT MIN(employee_id) FROM dbo.employee);
    DECLARE @order_id INT = (SELECT MIN(order_id)    FROM dbo.orders);
    DECLARE @dup_prod_code  VARCHAR(20) = (SELECT TOP 1 product_code FROM dbo.product ORDER BY product_id);
    DECLARE @dup_pickup     VARCHAR(10) = (SELECT TOP 1 pickup_no FROM dbo.orders WHERE pickup_no IS NOT NULL ORDER BY order_id);
    DECLARE @dup_recipe_p   INT = (SELECT TOP 1 product_id  FROM dbo.recipe ORDER BY recipe_id);
    DECLARE @dup_recipe_m   INT = (SELECT TOP 1 material_id FROM dbo.recipe ORDER BY recipe_id);
    DECLARE @lost_member    INT = (SELECT MAX(member_id) + 999 FROM dbo.member);

    CREATE TABLE #验证结果 (
        序号   INT,
        类别   NVARCHAR(20),
        用例   NVARCHAR(160),
        预期   NVARCHAR(20),
        错误号 INT           NULL,
        实际   NVARCHAR(200) NULL,
        结论   NVARCHAR(20)
    );

    /* ========================================================
       A 组 · 正例：合法数据应当写入成功（8 条）
       ======================================================== */

    /* 正例 1 · DEFAULT：商品只给必填列，price / status 走默认值 */
    BEGIN TRY
        INSERT INTO dbo.product (product_code, product_name, category_id)
        VALUES ('TEST-P01', N'约束测试商品', @cat_id);
        INSERT INTO #验证结果 VALUES (1, N'DEFAULT',
            N'商品只给 product_code / product_name / category_id，price 与 status 不写',
            N'写入成功', NULL, N'写入成功', N'符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (1, N'DEFAULT',
            N'商品只给 product_code / product_name / category_id，price 与 status 不写',
            N'写入成功', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'不符合预期');
    END CATCH;

    /* 正例 2 · DEFAULT：订单只给三个业务字段，金额 / 状态 / 下单时间走默认值 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no)
        VALUES ('TEST9000', N'到店', 'T001');
        INSERT INTO #验证结果 VALUES (2, N'DEFAULT',
            N'到店订单只给 order_no / source / pickup_no，amount / status / order_time 不写',
            N'写入成功', NULL, N'写入成功', N'符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (2, N'DEFAULT',
            N'到店订单只给 order_no / source / pickup_no，amount / status / order_time 不写',
            N'写入成功', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'不符合预期');
    END CATCH;

    /* 正例 3 · 可空：非会员下单，member_id 留空 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no, member_id)
        VALUES ('TEST9001', N'到店', 'T002', NULL);
        INSERT INTO #验证结果 VALUES (3, N'可空',
            N'非会员下单：orders.member_id 留空（第二周字典标注"是"）',
            N'写入成功', NULL, N'写入成功', N'符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (3, N'可空',
            N'非会员下单：orders.member_id 留空（第二周字典标注"是"）',
            N'写入成功', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'不符合预期');
    END CATCH;

    /* 正例 4 · 可空：干货类原料没有"开封后可用时长" */
    BEGIN TRY
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price,
                                  shelf_life_days, opened_shelf_life_hours)
        VALUES ('TEST-M01', N'约束测试原料', N'克', 1.00, 540, NULL);
        INSERT INTO #验证结果 VALUES (4, N'可空',
            N'干货类原料：material.opened_shelf_life_hours 留空',
            N'写入成功', NULL, N'写入成功', N'符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (4, N'可空',
            N'干货类原料：material.opened_shelf_life_hours 留空',
            N'写入成功', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'不符合预期');
    END CATCH;

    /* 正例 5 · 筛选唯一索引：连续两条外卖单取餐号都是空，都该放行
       —— 这两条若当初写成普通 UNIQUE 约束，第二条必被拒绝 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, platform, platform_order_no, pickup_no)
        VALUES ('TEST9002', N'外卖', N'美团', 'MT-TEST-A', NULL);
        INSERT INTO dbo.orders (order_no, source, platform, platform_order_no, pickup_no)
        VALUES ('TEST9003', N'外卖', N'美团', 'MT-TEST-B', NULL);
        INSERT INTO #验证结果 VALUES (5, N'筛选唯一索引',
            N'两条外卖单 pickup_no 都是 NULL，都要能写入（可空候选码各自独立）',
            N'写入成功', NULL, N'写入成功', N'符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (5, N'筛选唯一索引',
            N'两条外卖单 pickup_no 都是 NULL，都要能写入（可空候选码各自独立）',
            N'写入成功', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'不符合预期');
    END CATCH;

    /* 正例 6 · 筛选唯一索引：员工的联系电话可为空，且可以有多个空 */
    BEGIN TRY
        INSERT INTO dbo.employee (employee_code, employee_name, role, phone)
        VALUES ('TEST-E01', N'测试员工甲', N'店员', NULL);
        INSERT INTO dbo.employee (employee_code, employee_name, role, phone)
        VALUES ('TEST-E02', N'测试员工乙', N'店员', NULL);
        INSERT INTO #验证结果 VALUES (6, N'筛选唯一索引',
            N'两名员工 phone 都为 NULL，都要能写入（UX_employee_phone 带 WHERE 条件）',
            N'写入成功', NULL, N'写入成功', N'符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (6, N'筛选唯一索引',
            N'两名员工 phone 都为 NULL，都要能写入（UX_employee_phone 带 WHERE 条件）',
            N'写入成功', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'不符合预期');
    END CATCH;

    /* 正例 7 · 候选码：配方新增一个尚未出现过的 (商品, 原料) 组合 */
    BEGIN TRY
        INSERT INTO dbo.recipe (product_id, material_id, quantity)
        VALUES (@dup_recipe_p, (SELECT MAX(material_id) FROM dbo.material), 1.000);
        INSERT INTO #验证结果 VALUES (7, N'候选码',
            N'配方写入一个未出现过的 (product_id, material_id) 组合',
            N'写入成功', NULL, N'写入成功', N'符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (7, N'候选码',
            N'配方写入一个未出现过的 (product_id, material_id) 组合',
            N'写入成功', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'不符合预期');
    END CATCH;

    /* 正例 8 · 补充约束：11 位手机号是合法值 */
    BEGIN TRY
        INSERT INTO dbo.member (phone, member_name, points)
        VALUES ('13800000099', N'约束测试会员', 0);
        INSERT INTO #验证结果 VALUES (8, N'补充约束',
            N'member.phone 写入 11 位手机号（第 1 节补的 CK_member_phone）',
            N'写入成功', NULL, N'写入成功', N'符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (8, N'补充约束',
            N'member.phone 写入 11 位手机号（第 1 节补的 CK_member_phone）',
            N'写入成功', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'不符合预期');
    END CATCH;

    /* ========================================================
       B 组 · 反例：非法数据应当被拒绝（23 条）
       ======================================================== */

    /* 反例 1 · 主码：库存表插一条已存在的 material_id */
    BEGIN TRY
        INSERT INTO dbo.inventory (material_id, quantity, safety_stock)
        VALUES (@mat_id, 100.00, 100.00);
        INSERT INTO #验证结果 VALUES (9, N'主码 PK',
            N'inventory 插入一条已存在的 material_id（主码重复）',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (9, N'主码 PK',
            N'inventory 插入一条已存在的 material_id（主码重复）',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 2 · 候选码：商品业务编号重复 */
    BEGIN TRY
        INSERT INTO dbo.product (product_code, product_name, category_id)
        VALUES (@dup_prod_code, N'编号重复测试商品', @cat_id);
        INSERT INTO #验证结果 VALUES (10, N'候选码 UNIQUE',
            N'product 插入一条已存在的 product_code',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (10, N'候选码 UNIQUE',
            N'product 插入一条已存在的 product_code',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 3 · 复合候选码：配方里同一对 (商品, 原料) 出现两次 */
    BEGIN TRY
        INSERT INTO dbo.recipe (product_id, material_id, quantity)
        VALUES (@dup_recipe_p, @dup_recipe_m, 2.000);
        INSERT INTO #验证结果 VALUES (11, N'候选码 UNIQUE',
            N'recipe 重复写入同一对 (product_id, material_id)',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (11, N'候选码 UNIQUE',
            N'recipe 重复写入同一对 (product_id, material_id)',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 4 · 外码：订单明细引用不存在的商品 */
    BEGIN TRY
        INSERT INTO dbo.order_item (order_id, product_id, quantity, unit_price)
        VALUES (@order_id, 999999, 1, 20.00);
        INSERT INTO #验证结果 VALUES (12, N'外码 FK',
            N'order_item 引用不存在的 product_id = 999999',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (12, N'外码 FK',
            N'order_item 引用不存在的 product_id = 999999',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 5 · 外码：订单引用不存在的会员 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no, member_id)
        VALUES ('TEST9010', N'到店', 'T010', @lost_member);
        INSERT INTO #验证结果 VALUES (13, N'外码 FK',
            N'orders 引用不存在的 member_id',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (13, N'外码 FK',
            N'orders 引用不存在的 member_id',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 6 · 外码：库存流水关联一张不存在的订单 */
    BEGIN TRY
        INSERT INTO dbo.inventory_log (material_id, change_type, quantity, order_id)
        VALUES (@mat_id, N'预扣', -1.00, 999999);
        INSERT INTO #验证结果 VALUES (14, N'外码 FK',
            N'inventory_log 关联不存在的 order_id = 999999',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (14, N'外码 FK',
            N'inventory_log 关联不存在的 order_id = 999999',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 7 · 非空：订单号不给值 */
    BEGIN TRY
        INSERT INTO dbo.orders (source, pickup_no, amount, status)
        VALUES (N'到店', 'T011', 20.00, N'排队中');
        INSERT INTO #验证结果 VALUES (15, N'非空 NOT NULL',
            N'orders.order_no 不给值（该列非空且无默认值）',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (15, N'非空 NOT NULL',
            N'orders.order_no 不给值（该列非空且无默认值）',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 8 · 非空：明细单价不给值 */
    BEGIN TRY
        INSERT INTO dbo.order_item (order_id, product_id, quantity)
        VALUES (@order_id, @prod_id, 1);
        INSERT INTO #验证结果 VALUES (16, N'非空 NOT NULL',
            N'order_item.unit_price 不给值（该列非空且无默认值）',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (16, N'非空 NOT NULL',
            N'order_item.unit_price 不给值（该列非空且无默认值）',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 9 · CHECK 枚举域：订单状态写域外值 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
        VALUES ('TEST9011', N'到店', 'T012', 20.00, N'配送中');
        INSERT INTO #验证结果 VALUES (17, N'CHECK 值域',
            N'orders.status 写入域外值 N''配送中''（域：排队中/制作中/已完成/已取消）',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (17, N'CHECK 值域',
            N'orders.status 写入域外值 N''配送中''（域：排队中/制作中/已完成/已取消）',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 10 · CHECK 枚举域：原料计量单位写域外值 */
    BEGIN TRY
        INSERT INTO dbo.material (material_code, material_name, unit, cost_price)
        VALUES ('TEST-M02', N'单位测试原料', N'瓶', 1.00);
        INSERT INTO #验证结果 VALUES (18, N'CHECK 值域',
            N'material.unit 写入域外值 N''瓶''（域：克/毫升/个/包）',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (18, N'CHECK 值域',
            N'material.unit 写入域外值 N''瓶''（域：克/毫升/个/包）',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 11 · CHECK 跨字段：外卖单没填平台信息 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
        VALUES ('TEST9012', N'外卖', NULL, 20.00, N'排队中');
        INSERT INTO #验证结果 VALUES (19, N'CHECK 跨字段',
            N'外卖单不填 platform / platform_order_no',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (19, N'CHECK 跨字段',
            N'外卖单不填 platform / platform_order_no',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 12 · CHECK 跨字段：外卖单却填了取餐号 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no, platform, platform_order_no, amount, status)
        VALUES ('TEST9013', N'外卖', 'T013', N'美团', 'MT-TEST-C', 20.00, N'排队中');
        INSERT INTO #验证结果 VALUES (20, N'CHECK 跨字段',
            N'外卖单却填了 pickup_no',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (20, N'CHECK 跨字段',
            N'外卖单却填了 pickup_no',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 13 · CHECK 跨字段：到店单却填了配送状态 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no, delivery_status, amount, status)
        VALUES ('TEST9014', N'到店', 'T014', N'配送中', 20.00, N'排队中');
        INSERT INTO #验证结果 VALUES (21, N'CHECK 跨字段',
            N'到店单却填了 delivery_status',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (21, N'CHECK 跨字段',
            N'到店单却填了 delivery_status',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 14 · CHECK 跨字段：已取消却不留原因和时间 —— 第一周规则 12 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
        VALUES ('TEST9015', N'到店', 'T015', 20.00, N'已取消');
        INSERT INTO #验证结果 VALUES (22, N'CHECK 跨字段',
            N'订单置为"已取消"但不写 cancel_reason / cancel_time',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (22, N'CHECK 跨字段',
            N'订单置为"已取消"但不写 cancel_reason / cancel_time',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 15 · CHECK 金额：订单金额为负 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
        VALUES ('TEST9016', N'到店', 'T016', -1.00, N'排队中');
        INSERT INTO #验证结果 VALUES (23, N'CHECK 金额',
            N'orders.amount 写成 -1.00',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (23, N'CHECK 金额',
            N'orders.amount 写成 -1.00',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 16 · CHECK 数量：明细数量为 0 */
    BEGIN TRY
        INSERT INTO dbo.order_item (order_id, product_id, quantity, unit_price)
        VALUES (@order_id, @prod_id, 0, 25.00);
        INSERT INTO #验证结果 VALUES (24, N'CHECK 数量',
            N'order_item.quantity 写成 0',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (24, N'CHECK 数量',
            N'order_item.quantity 写成 0',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 17 · 筛选唯一索引：两个订单占用同一个取餐号 */
    BEGIN TRY
        INSERT INTO dbo.orders (order_no, source, pickup_no, amount, status)
        VALUES ('TEST9017', N'到店', @dup_pickup, 20.00, N'排队中');
        INSERT INTO #验证结果 VALUES (25, N'筛选唯一索引',
            N'新订单使用一个已被占用的 pickup_no',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (25, N'筛选唯一索引',
            N'新订单使用一个已被占用的 pickup_no',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 18 · 补充约束：手机号不足 11 位 */
    BEGIN TRY
        INSERT INTO dbo.member (phone, member_name, points)
        VALUES ('1380000', N'短号测试会员', 0);
        INSERT INTO #验证结果 VALUES (26, N'补充约束',
            N'member.phone 写入 7 位号码（第 1 节补的 CK_member_phone 应拦下）',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (26, N'补充约束',
            N'member.phone 写入 7 位号码（第 1 节补的 CK_member_phone 应拦下）',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 19 · CHECK 跨字段：批次剩余量超过入库量 */
    BEGIN TRY
        INSERT INTO dbo.material_batch (material_id, batch_no, in_quantity, remaining_quantity,
                                        in_time, expire_time)
        VALUES (@mat_id, 'TEST-B01', 10.00, 20.00, GETDATE(), DATEADD(day, 7, GETDATE()));
        INSERT INTO #验证结果 VALUES (27, N'CHECK 跨字段',
            N'批次 remaining_quantity (20) 大于 in_quantity (10)',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (27, N'CHECK 跨字段',
            N'批次 remaining_quantity (20) 大于 in_quantity (10)',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 20 · CHECK 跨字段：预扣却记成正数 —— 符号与变动类型必须对得上 */
    BEGIN TRY
        INSERT INTO dbo.inventory_log (material_id, change_type, quantity, order_id)
        VALUES (@mat_id, N'预扣', 5.00, @order_id);
        INSERT INTO #验证结果 VALUES (28, N'CHECK 跨字段',
            N'变动类型"预扣"却把 quantity 记成 +5.00（预扣应为负）',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (28, N'CHECK 跨字段',
            N'变动类型"预扣"却把 quantity 记成 +5.00（预扣应为负）',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 21 · CHECK 跨字段：预扣必须能追溯到订单 */
    BEGIN TRY
        INSERT INTO dbo.inventory_log (material_id, change_type, quantity, order_id)
        VALUES (@mat_id, N'预扣', -5.00, NULL);
        INSERT INTO #验证结果 VALUES (29, N'CHECK 跨字段',
            N'"预扣"却把 order_id 留空（预扣/恢复必须可追溯到订单）',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (29, N'CHECK 跨字段',
            N'"预扣"却把 order_id 留空（预扣/恢复必须可追溯到订单）',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 22 · CHECK 跨字段：报损经办人不能给自己复核 */
    BEGIN TRY
        INSERT INTO dbo.loss_record (material_id, quantity, loss_type, handler_id, approver_id)
        VALUES (@mat_id, 1.00, N'破损', @emp_id, @emp_id);
        INSERT INTO #验证结果 VALUES (30, N'CHECK 跨字段',
            N'报损的 approver_id 与 handler_id 是同一个人',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (30, N'CHECK 跨字段',
            N'报损的 approver_id 与 handler_id 是同一个人',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* 反例 23 · CHECK 跨字段：已通过的补货申请必须留下审核人与审核时间 */
    BEGIN TRY
        INSERT INTO dbo.restock_request (material_id, quantity, applicant_id, status)
        VALUES (@mat_id, 100.00, @emp_id, N'已通过');
        INSERT INTO #验证结果 VALUES (31, N'CHECK 跨字段',
            N'补货申请置为"已通过"但不写 reviewer_id / review_time',
            N'被拒绝', NULL, N'写入成功', N'不符合预期');
    END TRY
    BEGIN CATCH
        INSERT INTO #验证结果 VALUES (31, N'CHECK 跨字段',
            N'补货申请置为"已通过"但不写 reviewer_id / review_time',
            N'被拒绝', ERROR_NUMBER(), LEFT(ERROR_MESSAGE(), 200), N'符合预期');
    END CATCH;

    /* ========================================================
       C 组 · 默认值实际落库情况（正例 1、2 写进去的值长什么样）
       ======================================================== */
    SELECT N'正例 1' AS 来源, N'dbo.product  "TEST-P01"' AS 写入对象,
           CONCAT(N'price = ', price, N'（默认 0.00）,  status = ', status,
                  N'（默认 在售）,  description = ',
                  ISNULL(description, N'NULL')) AS 落库结果
    FROM dbo.product WHERE product_code = 'TEST-P01'
    UNION ALL
    SELECT N'正例 2', N'dbo.orders  "TEST9000"',
           CONCAT(N'amount = ', amount, N'（默认 0.00）,  status = ', status,
                  N'（默认 排队中）,  order_time = ', CONVERT(VARCHAR(19), order_time, 120),
                  N'（默认 GETDATE()）')
    FROM dbo.orders WHERE order_no = 'TEST9000';

    /* ========================================================
       D 组 · 验证结果总表
       ======================================================== */
    SELECT 序号, 类别, 用例, 预期, 错误号, 实际, 结论
    FROM #验证结果
    ORDER BY 序号;

    SELECT  COUNT(*) AS 用例总数,
            SUM(CASE WHEN 结论 = N'符合预期' THEN 1 ELSE 0 END) AS 符合预期,
            SUM(CASE WHEN 结论 <> N'符合预期' THEN 1 ELSE 0 END) AS 不符合预期,
            CASE WHEN SUM(CASE WHEN 结论 <> N'符合预期' THEN 1 ELSE 0 END) = 0
                 THEN N'通过：六类约束全部在实际生效'
                 ELSE N'不通过：有约束没有生效，见上表结论列' END AS 总体判定
    FROM #验证结果;

    /* ---- 收尾：测试数据全部丢弃，样例数据原样不变 ---- */
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    PRINT N'已回滚事务，测试行未写入样例数据。';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;
    PRINT N'脚本执行中断，已回滚。错误信息：' + ERROR_MESSAGE();
    THROW;
END CATCH;
GO

/* ---- 收尾确认：样例数据的行数应当与跑本脚本之前完全一致 ---- */
SELECT  t.name AS 表名, SUM(p.rows) AS 行数
FROM sys.tables t
JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
WHERE t.is_ms_shipped = 0
GROUP BY t.name
ORDER BY t.name;
GO
