/* ============================================================
   重跑前先删库 —— 独立成文件，方便反复使用。

   用法：SSMS 里连到本机实例（服务器名填 .），打开本文件，F5 整个执行。
   执行后 HeyTeaStoreDB 连同 17 张表、样例数据一并删除，
   需重跑 week3/09_full_setup.sql 才能重建。

   背景见 README 第七节「重跑说明」。
   ============================================================ */

USE master;
GO

-- 切单用户并踢掉所有现有连接，否则下一句 DROP 会报「数据库正在使用中」
ALTER DATABASE HeyTeaStoreDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
GO

DROP DATABASE HeyTeaStoreDB;
GO
