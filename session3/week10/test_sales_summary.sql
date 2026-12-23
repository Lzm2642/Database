/* ============================================================
   第 10 周 · 销售汇总表值函数测试
   负责人：黎子木
   运行：sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d <测试库> -i test_sales_summary.sql
   预期：
     1. 2026-09-01 至 2026-09-30：11 个商品，销售数量 83，销售金额 2432.00
     2. 无销售日期：0 行
     3. 开始日期晚于结束日期：0 行，不报错
     4. 开始/结束日期为空：0 行，不报错
     5. 单日 2026-09-21：7 个商品，销售数量 9，销售金额 242.00
     6. 与存储过程商品明细的汇总数字对拍
   ============================================================ */

IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 51120, N'请使用一次性测试库', 1;

SET NOCOUNT ON;
GO

PRINT N'=== 1. 正常范围：2026-09-01 至 2026-09-30 ===';
SELECT *
FROM dbo.fn_sales_summary('2026-09-01', '2026-09-30')
ORDER BY 商品编号;
GO

PRINT N'=== 1.1 正常范围汇总：应为 11 行 / 83 杯 / 2432.00 ===';
SELECT
    COUNT(*) AS 商品行数,
    SUM(销售数量) AS 销售数量,
    CAST(SUM(销售金额) AS DECIMAL(10, 2)) AS 销售金额
FROM dbo.fn_sales_summary('2026-09-01', '2026-09-30');
GO

PRINT N'=== 2. 无销售记录：2000-01-01 至 2000-01-02（应为 0 行） ===';
SELECT COUNT(*) AS 返回行数
FROM dbo.fn_sales_summary('2000-01-01', '2000-01-02');
GO

PRINT N'=== 3. 开始日期晚于结束日期（应为 0 行，不报错） ===';
SELECT COUNT(*) AS 返回行数
FROM dbo.fn_sales_summary('2026-09-30', '2026-09-01');
GO

PRINT N'=== 4. 开始日期为空（应为 0 行，不报错） ===';
SELECT COUNT(*) AS 返回行数
FROM dbo.fn_sales_summary(NULL, '2026-09-30');
GO

PRINT N'=== 5. 结束日期为空（应为 0 行，不报错） ===';
SELECT COUNT(*) AS 返回行数
FROM dbo.fn_sales_summary('2026-09-01', NULL);
GO

PRINT N'=== 6. 单日范围：2026-09-21（应包含当天） ===';
SELECT *
FROM dbo.fn_sales_summary('2026-09-21', '2026-09-21')
ORDER BY 商品编号;
GO

PRINT N'=== 6.1 单日汇总：应为 7 行 / 9 杯 / 242.00 ===';
SELECT
    COUNT(*) AS 商品行数,
    SUM(销售数量) AS 销售数量,
    CAST(SUM(销售金额) AS DECIMAL(10, 2)) AS 销售金额
FROM dbo.fn_sales_summary('2026-09-21', '2026-09-21');
GO

PRINT N'=== 7. 在 SELECT 中通过 CROSS APPLY 调用 ===';
SELECT
    p.product_code AS 商品编号,
    x.销售数量,
    x.销售金额
FROM dbo.product AS p
CROSS APPLY dbo.fn_sales_summary('2026-09-01', '2026-09-30') AS x
WHERE x.商品编号 = p.product_code
ORDER BY p.product_code;
GO
