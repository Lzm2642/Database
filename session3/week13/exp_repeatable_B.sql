SET QUOTED_IDENTIFIER ON; SET LOCK_TIMEOUT 30000;
/* 王鹏杰：B真实补货+5。RC轮A1后执行B1；RR轮A3后执行B2。
   两轮之间reset；成功后检查单据已入库、P=15、@@TRANCOUNT=0。 */
-- B1：RC轮，补货提交后通知A执行A2。
SET QUOTED_IDENTIFIER ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' THROW 54300,N'只允许一次性库',1;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SET LOCK_TIMEOUT 30000;
DECLARE @rid INT=(SELECT request_id FROM dbo.w13_isolation_fixture WHERE id=1),@expiry DATETIME=DATEADD(day,7,GETDATE());
EXEC dbo.sp_restock_receive @rid,5,3,N'W13-ISO-RECEIPT',@expiry;
SELECT @@SPID AS B_SPID,N'B1 已提交' AS step,quantity,@@TRANCOUNT AS open_transactions FROM dbo.inventory WHERE material_id=2;
GO

IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' THROW 54300,N'只允许一次性库',1;
SET QUOTED_IDENTIFIER ON; SET LOCK_TIMEOUT 30000;
-- B2：RR轮，执行会在A提交前等待；观察后让A执行A4。
DECLARE @rid INT=(SELECT request_id FROM dbo.w13_isolation_fixture WHERE id=1),@expiry DATETIME=DATEADD(day,7,GETDATE());
EXEC dbo.sp_restock_receive @rid,5,3,N'W13-ISO-RECEIPT',@expiry;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT N'B2 放行后' AS step,quantity,@@TRANCOUNT AS open_transactions FROM dbo.inventory WHERE material_id=2;
GO
