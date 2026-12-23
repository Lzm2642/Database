IF @@TRANCOUNT<>0 THROW 54302,N'请先结束上一轮事务，再开始A步骤',1;
/* 王鹏杰：A读事务。先isolation_reset.sql。RC轮A1/B1/A2；
   重新重置后RR轮A3/B2(等待)/A4。只选中单步运行，不能全选。 */
-- A1：RC首读10，暂停给B1提交机会。
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' THROW 54300,N'只允许一次性库',1;
SET LOCK_TIMEOUT 30000;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
BEGIN TRAN;
SELECT @@SPID AS A_SPID,N'A1 RC首读' AS step,quantity FROM dbo.inventory WHERE material_id=2;
GO

IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' THROW 54300,N'只允许一次性库',1;
-- A2：B1已提交，再读15。
SELECT N'A2 RC二读' AS step,quantity FROM dbo.inventory WHERE material_id=2;
COMMIT;
SELECT @@TRANCOUNT AS open_transactions;
GO

IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' THROW 54300,N'只允许一次性库',1;
IF @@TRANCOUNT<>0 THROW 54302,N'请先结束上一轮事务，再开始A步骤',1;
-- A3：重置后RR首读10，保持事务，启动B2。
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
BEGIN TRAN;
SELECT N'A3 RR首读' AS step,quantity FROM dbo.inventory WHERE material_id=2;
GO

IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' THROW 54300,N'只允许一次性库',1;
-- A4：确认B2等待后，再读仍10；提交后B2才能完成入库。
SELECT N'A4 RR二读' AS step,quantity FROM dbo.inventory WHERE material_id=2;
COMMIT;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT @@TRANCOUNT AS open_transactions;
GO
