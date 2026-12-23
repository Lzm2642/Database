/* ============================================================
   第 12 周 · 分类层级递归查询
   负责人：黎子木
   数据库：HeyTeaStoreDB（需先执行 migration_week12.sql）
   内容：
     - category.parent_id 自引用层级
     - 递归 CTE 查询指定分类的全部后代
     - 输出编号、父级、名称、层级、路径
     - 根 / 中间 / 叶子 / 不存在编号四组调用
   ============================================================ */

SET NOCOUNT ON;
GO

/* 可选：封装成过程，便于页面或测试反复调用 */
CREATE OR ALTER PROCEDURE dbo.sp_category_descendants
    @root_id INT
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH category_tree AS
    (
        /* 锚点：指定根节点 */
        SELECT
            c.category_id,
            c.parent_id,
            c.category_name,
            1 AS level,
            CAST(
                CONVERT(NVARCHAR(20), c.category_id) + N' ' + c.category_name
                AS NVARCHAR(MAX)
            ) AS path
        FROM dbo.category AS c
        WHERE c.category_id = @root_id

        UNION ALL

        /* 递归：子节点的 parent_id 指向上层 category_id */
        SELECT
            c.category_id,
            c.parent_id,
            c.category_name,
            t.level + 1,
            CAST(
                t.path + N' > ' + CONVERT(NVARCHAR(20), c.category_id) + N' ' + c.category_name
                AS NVARCHAR(MAX)
            ) AS path
        FROM dbo.category AS c
        INNER JOIN category_tree AS t
            ON c.parent_id = t.category_id
    )
    SELECT
        category_id AS 分类编号,
        parent_id AS 父级编号,
        category_name AS 分类名称,
        level AS 层级,
        path AS 路径
    FROM category_tree
    ORDER BY path
    OPTION (MAXRECURSION 100);
END
GO

PRINT N'=== 1. 根节点 1（芝士茶）全部后代 ===';
EXEC dbo.sp_category_descendants @root_id = 1;
GO

PRINT N'=== 2. 中间节点 6（芝士奶盖）及其后代 ===';
EXEC dbo.sp_category_descendants @root_id = 6;
GO

PRINT N'=== 3. 叶子节点 7（轻乳茶）===';
EXEC dbo.sp_category_descendants @root_id = 7;
GO

PRINT N'=== 4. 不存在的编号 999（应 0 行）===';
EXEC dbo.sp_category_descendants @root_id = 999;
GO
