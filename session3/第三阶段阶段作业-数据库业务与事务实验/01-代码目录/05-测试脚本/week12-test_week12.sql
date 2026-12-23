/* ============================================================
   第 12 周 · 统一测试入口（陈建宇 · 任务 4）
   ------------------------------------------------------------
   运行：在 session3/week12 目录下
         sqlcmd -S <server> -E -C -b -f 65001 -d <一次性测试库> -i test_week12.sql

   覆盖：
     1. 递归查询（黎子木）      migration_week12.sql → recursive_query.sql → test_recursive.sql
     2. 订单完成事务（陈建宇）  order_transaction.sql → test_order_transaction.sql
     3. 补货入库事务（王鹏杰）  migration_restock_week12.sql → restock_transaction.sql → test_restock.sql
   三段各自带数据库守卫；本入口只负责按顺序串联。
   ============================================================ */
:On Error exit
SET NOCOUNT ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 53290, N'请使用一次性测试库', 1;
GO
SET QUOTED_IDENTIFIER ON;
GO

PRINT N'=== 1/3 递归查询（黎子木）===';

:r test_recursive.sql

PRINT N'=== 2/3 订单完成事务（陈建宇）===';

:r test_order_transaction.sql

PRINT N'=== 3/3 补货入库事务（王鹏杰）===';

:r test_restock.sql

GO
PRINT N'=== 第 12 周统一测试：递归 / 订单 / 补货 三段全部通过 ===';
GO
