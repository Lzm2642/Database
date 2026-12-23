/* ============================================================
   第 10 周 · 销售统计存储过程测试
   负责人：黎子木
   运行：sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d <测试库> -i test_sales.sql
   预期（结果集 1 为订单数/销售数量/销售金额/优惠金额/实收金额五列，
         口径定案见《交接记录.md》§九）：
     1. 2026-09-01 至 2026-09-30：订单数 37，销售数量 83，销售金额 2432.00，
        优惠 0.00，实收 2432.00
     2. 无销售日期：汇总 0/0/0/0/0，商品明细为空，不报错
     3. 开始日期晚于结束日期：错误 51001
     4. 开始日期为空：错误 51001
     5. 结束日期为空：错误 51001
     6. 单日范围：只统计当天订单
   ============================================================ */

IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 51120, N'请使用一次性测试库', 1;

SET NOCOUNT ON;
GO

PRINT N'=== 1. 正常日期范围：2026-09-01 至 2026-09-30 ===';
EXEC dbo.sp_sales_statistics
    @start_date = '2026-09-01',
    @end_date   = '2026-09-30';
GO

PRINT N'=== 2. 无销售记录：2000-01-01 至 2000-01-02（应返回 0/空，不报错） ===';
EXEC dbo.sp_sales_statistics
    @start_date = '2000-01-01',
    @end_date   = '2000-01-02';
GO

PRINT N'=== 3. 开始日期晚于结束日期（应抛 51001） ===';
BEGIN TRY
    EXEC dbo.sp_sales_statistics
        @start_date = '2026-09-30',
        @end_date   = '2026-09-01';
    THROW 51120, N'没有抛出日期顺序错误', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 51001 THROW;
    SELECT ERROR_NUMBER() AS 错误号, ERROR_MESSAGE() AS 错误信息;
END CATCH;
GO

PRINT N'=== 4. 开始日期为空（应抛 51001） ===';
BEGIN TRY
    EXEC dbo.sp_sales_statistics
        @start_date = NULL,
        @end_date   = '2026-09-30';
    THROW 51120, N'没有抛出开始日期为空错误', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 51001 THROW;
    SELECT ERROR_NUMBER() AS 错误号, ERROR_MESSAGE() AS 错误信息;
END CATCH;
GO

PRINT N'=== 5. 结束日期为空（应抛 51001） ===';
BEGIN TRY
    EXEC dbo.sp_sales_statistics
        @start_date = '2026-09-01',
        @end_date   = NULL;
    THROW 51120, N'没有抛出结束日期为空错误', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 51001 THROW;
    SELECT ERROR_NUMBER() AS 错误号, ERROR_MESSAGE() AS 错误信息;
END CATCH;
GO

PRINT N'=== 6. 单日范围：2026-09-21（验证结束日期包含当天） ===';
EXEC dbo.sp_sales_statistics
    @start_date = '2026-09-21',
    @end_date   = '2026-09-21';
GO
