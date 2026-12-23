:On Error exit
-- ============================================================
-- 第 11 周 · 统一测试入口（陈建宇整合）
-- ------------------------------------------------------------
-- 从 session3/week11 目录运行（:r 按当前工作目录解析相对路径）：
--   sqlcmd -S <server> -E -C -b -f 65001 -d <一次性测试库> -i test_week11.sql
-- 前置：一次性测试库已安装 v1.0、第 10 周对象和 trigger.sql 全量
--       （库存审计段 + 订单完成段）。
-- 内容：三个专项按顺序执行，全部通过时以退出码 0 结束：
--   1) test_inventory_audit.sql   王鹏杰：库存审计触发器
--   2) test_order_complete.sql    陈建宇：订单完成触发器
--   3) test_window.sql → window_query.sql：执行原查询并校验三个实际结果
-- 可重复运行：每个专项自身事务回滚，不改变基线数据。
-- ============================================================
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 52100, N'请使用一次性测试库', 1;
GO
/* orders 上有筛选唯一索引；sqlcmd 默认 OFF，全链路显式打开，
   避免订单完成专项的 INSERT/UPDATE 报 1934。 */
SET QUOTED_IDENTIFIER ON;
GO
:r test_inventory_audit.sql
:r test_order_complete.sql
:r test_window.sql
GO
PRINT N'=== 第 11 周统一测试通过：库存审计 / 订单完成 / 窗口查询 ===';
GO
