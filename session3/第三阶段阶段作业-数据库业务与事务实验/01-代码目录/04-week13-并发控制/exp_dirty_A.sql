IF @@TRANCOUNT<>0 THROW 54302,N'请先结束上一轮事务，再开始A步骤',1;
/* 王鹏杰：A补货事务；与exp_dirty_B.sql配对。
   随机测试库先运行isolation_reset.sql。选中A1、B对应步骤、A2交替执行，不全选。
   每轮重置；A回滚后P恢复10，结束RC、@@TRANCOUNT=0。 */
-- A1：执行后暂停，B可脏读15；RC可能等待（取决于RCSI）。
SET QUOTED_IDENTIFIER ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' THROW 54300,N'只允许一次性库',1;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SET LOCK_TIMEOUT 30000;
SELECT @@SPID AS A_SPID,DB_NAME() AS db_name,CONVERT(NVARCHAR(40),SYSDATETIMEOFFSET(),127) AS step_time;
BEGIN TRAN;
DECLARE @rid INT=(SELECT request_id FROM dbo.w13_isolation_fixture WHERE id=1),@expiry DATETIME=DATEADD(day,7,GETDATE());
EXEC dbo.sp_restock_receive @rid,5,3,N'W13-ISO-RECEIPT',@expiry;
SELECT N'A1 未提交' AS step,quantity,@@TRANCOUNT AS open_transactions FROM dbo.inventory WHERE material_id=2;
GO

IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' THROW 54300,N'只允许一次性库',1;
-- A2：B已读15或确认RC被阻塞后执行；让B继续。
IF @@TRANCOUNT>0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT N'A2 回滚' AS step,quantity,@@TRANCOUNT AS open_transactions FROM dbo.inventory WHERE material_id=2;
GO
