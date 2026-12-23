/* ============================================================
   第 12 周 · 事务测试汇总（订单段 陈建宇 / 补货段 王鹏杰）
   ------------------------------------------------------------
   运行：在 session3/week12 目录下
         sqlcmd -S <server> -E -C -b -f 65001 -d <一次性测试库> -i test_transactions.sql
         （:r 用相对路径，工作目录必须是 session3/week12）

   分段：
     · 订单完成事务 —— 陈建宇，test_order_transaction.sql
     · 补货入库事务 —— 王鹏杰，test_restock.sql
   两段各自带守卫、各自清理数据，可单独运行，也可由本入口串联。
   ============================================================ */
:On Error exit
SET NOCOUNT ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 53280, N'请使用一次性测试库', 1;
GO
SET QUOTED_IDENTIFIER ON;
GO

PRINT N'=== 订单完成事务（陈建宇）===';

:r test_order_transaction.sql

PRINT N'=== 补货入库事务（王鹏杰）===';

:r test_restock.sql

GO
PRINT N'=== 事务测试：订单完成段 + 补货入库段均通过 ===';
GO
