/* 第12周递归验收：直接测试交付过程，不复制一份CTE代替它。
   一次性库只读验证，覆盖根、中间、叶、空结果、另一分支、完整路径。 */
SET NOCOUNT ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 54100,N'递归验收请使用一次性测试库',1;
IF OBJECT_ID(N'dbo.sp_category_descendants',N'P') IS NULL
    THROW 54101,N'缺少实际交付的递归过程',1;
IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name=N'FK_category_parent'
               AND parent_object_id=OBJECT_ID(N'dbo.category') AND is_disabled=0 AND is_not_trusted=0)
 OR NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name=N'CK_category_parent_not_self'
               AND parent_object_id=OBJECT_ID(N'dbo.category') AND is_disabled=0 AND is_not_trusted=0)
    THROW 54102,N'分类层级外码或检查约束不完整/未启用/不可信',1;
IF (SELECT COUNT(*) FROM dbo.category)<>10 OR (SELECT COUNT(*) FROM dbo.product)<>11
    THROW 54103,N'分类或商品基线数量不符',1;
CREATE TABLE #actual (category_id INT,parent_id INT,category_name NVARCHAR(100),level INT,path NVARCHAR(MAX));
INSERT #actual EXEC dbo.sp_category_descendants @root_id=1;
IF (SELECT COUNT(*) FROM #actual)<>3
 OR EXISTS (SELECT category_id,parent_id,level FROM #actual EXCEPT
            SELECT * FROM (VALUES(1,CONVERT(INT,NULL),1),(6,1,2),(7,6,3)) v(id,pid,lvl))
 OR NOT EXISTS (SELECT 1 FROM #actual WHERE category_id=7
                AND path=N'1 芝士茶 > 6 芝士奶盖 > 7 轻乳茶')
    THROW 54105,N'根节点实际过程返回的成员、层级或完整路径错误',1;
SELECT N'根节点' AS scenario,* FROM #actual ORDER BY category_id;
TRUNCATE TABLE #actual;
INSERT #actual EXEC dbo.sp_category_descendants @root_id=6;
IF (SELECT COUNT(*) FROM #actual)<>2
 OR EXISTS (SELECT category_id,parent_id,level FROM #actual EXCEPT
            SELECT * FROM (VALUES(6,1,1),(7,6,2)) v(id,pid,lvl))
 OR NOT EXISTS (SELECT 1 FROM #actual WHERE category_id=7 AND path=N'6 芝士奶盖 > 7 轻乳茶')
    THROW 54108,N'中间节点实际结果错误',1;
SELECT N'中间节点' AS scenario,* FROM #actual ORDER BY category_id;
TRUNCATE TABLE #actual;
INSERT #actual EXEC dbo.sp_category_descendants @root_id=7;
IF (SELECT COUNT(*) FROM #actual)<>1
 OR NOT EXISTS (SELECT 1 FROM #actual WHERE category_id=7 AND parent_id=6 AND level=1 AND path=N'7 轻乳茶')
    THROW 54110,N'叶节点实际结果错误',1;
SELECT N'叶子节点' AS scenario,* FROM #actual;
TRUNCATE TABLE #actual;
INSERT #actual EXEC dbo.sp_category_descendants @root_id=999;
IF EXISTS (SELECT 1 FROM #actual) THROW 54111,N'不存在的编号没有返回空结果',1;
SELECT N'不存在编号' AS scenario,COUNT(*) AS returned_rows FROM #actual;
TRUNCATE TABLE #actual;
INSERT #actual EXEC dbo.sp_category_descendants @root_id=2;
IF (SELECT COUNT(*) FROM #actual)<>3
 OR EXISTS (SELECT category_id,parent_id,level FROM #actual EXCEPT
            SELECT * FROM (VALUES(2,CONVERT(INT,NULL),1),(8,2,2),(9,8,3)) v(id,pid,lvl))
 OR NOT EXISTS (SELECT 1 FROM #actual WHERE category_id=9 AND path=N'2 水果茶 > 8 葡萄果茶 > 9 多肉葡萄系列')
    THROW 54112,N'另一分支结果错误或串入无关分支',1;
SELECT N'另一分支' AS scenario,* FROM #actual ORDER BY category_id;
DROP TABLE #actual;
PRINT N'递归过程实际调用验收通过：根/中间/叶/空结果/另一分支及完整路径。';
GO
