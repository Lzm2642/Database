:On Error exit
-- 从 session3/week10 运行 sqlcmd，使用 -d 指定已安装第 10 周对象的一次性测试库。
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 51120, N'请使用一次性测试库', 1;
GO
:r test_sales.sql
:r test_sales_summary.sql
:r test_discount.sql
:r test_inventory.sql
