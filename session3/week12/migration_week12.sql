/* ============================================================
   第 12 周 · 分类层级迁移
   负责人：黎子木
   数据库：HeyTeaStoreDB（v1.0 + 第 10/11 周对象）
   内容：
     1. category 增加 parent_id
     2. 增加自引用外码和“不能以自己为父级”检查
     3. 增加样例分类树：根、子、孙、另一条分支
   说明：脚本幂等，可重复执行；现有 5 个分类保留为根节点。
   ============================================================ */

SET NOCOUNT ON;
SET XACT_ABORT ON;

/* ---------- 1. parent_id 列 ---------- */
IF COL_LENGTH('dbo.category', 'parent_id') IS NULL
BEGIN
    ALTER TABLE dbo.category
    ADD parent_id INT NULL;
    PRINT N'已增加 category.parent_id';
END
ELSE
    PRINT N'category.parent_id 已存在，跳过';
GO

/* ---------- 2. 自引用外码 ---------- */
IF NOT EXISTS (
    SELECT 1
    FROM sys.foreign_keys
    WHERE name = N'FK_category_parent'
      AND parent_object_id = OBJECT_ID(N'dbo.category')
)
BEGIN
    ALTER TABLE dbo.category
    ADD CONSTRAINT FK_category_parent
        FOREIGN KEY (parent_id) REFERENCES dbo.category(category_id);
    PRINT N'已增加 FK_category_parent';
END
ELSE
    PRINT N'FK_category_parent 已存在，跳过';
GO

/* ---------- 3. 不能以自己为父级 ---------- */
IF NOT EXISTS (
    SELECT 1
    FROM sys.check_constraints
    WHERE name = N'CK_category_parent_not_self'
      AND parent_object_id = OBJECT_ID(N'dbo.category')
)
BEGIN
    ALTER TABLE dbo.category
    ADD CONSTRAINT CK_category_parent_not_self
        CHECK (parent_id IS NULL OR parent_id <> category_id);
    PRINT N'已增加 CK_category_parent_not_self';
END
ELSE
    PRINT N'CK_category_parent_not_self 已存在，跳过';
GO

/* ---------- 4. 样例层级 ----------
   现有 1–5 为根节点；新增：
     6 芝士奶盖   父 1
     7 轻乳茶     父 6
     8 葡萄果茶   父 2
     9 多肉葡萄系列 父 8
     10 茉莉纯茶  父 3
   这样有根 1 → 子 6 → 孙 7，另有 2 → 8 → 9 分支。
   ------------------------------------------------------------ */
IF EXISTS (SELECT 1 FROM dbo.category WHERE category_id IN (6,7,8,9,10))
BEGIN
    -- 只插入缺失的节点；用 IDENTITY_INSERT 固定示例编号
    SET IDENTITY_INSERT dbo.category ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_id = 6)
        INSERT INTO dbo.category (category_id, category_name, parent_id)
        VALUES (6, N'芝士奶盖', 1);

    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_id = 7)
        INSERT INTO dbo.category (category_id, category_name, parent_id)
        VALUES (7, N'轻乳茶', 6);

    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_id = 8)
        INSERT INTO dbo.category (category_id, category_name, parent_id)
        VALUES (8, N'葡萄果茶', 2);

    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_id = 9)
        INSERT INTO dbo.category (category_id, category_name, parent_id)
        VALUES (9, N'多肉葡萄系列', 8);

    IF NOT EXISTS (SELECT 1 FROM dbo.category WHERE category_id = 10)
        INSERT INTO dbo.category (category_id, category_name, parent_id)
        VALUES (10, N'茉莉纯茶', 3);

    SET IDENTITY_INSERT dbo.category OFF;
END
ELSE
BEGIN
    SET IDENTITY_INSERT dbo.category ON;

    INSERT INTO dbo.category (category_id, category_name, parent_id)
    VALUES (6, N'芝士奶盖', 1),
           (7, N'轻乳茶', 6),
           (8, N'葡萄果茶', 2),
           (9, N'多肉葡萄系列', 8),
           (10, N'茉莉纯茶', 3);

    SET IDENTITY_INSERT dbo.category OFF;
END
GO

/* ---------- 5. 自检 ---------- */
SELECT
    COUNT(*) AS 分类总数,
    SUM(CASE WHEN parent_id IS NULL THEN 1 ELSE 0 END) AS 根节点数,
    SUM(CASE WHEN parent_id IS NOT NULL THEN 1 ELSE 0 END) AS 子节点数,
    MAX(parent_id) AS 当前最大父级编号
FROM dbo.category;

SELECT category_id, category_name, parent_id
FROM dbo.category
WHERE category_id IN (1,2,3,6,7,8,9,10)
ORDER BY category_id;
GO
