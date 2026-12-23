/* 第13周单会话业务回归入口。真正的并发、等待和1205由verify_week13.py执行。
   仅随机副本；每次清理自有夹具后重置，再验证真实订单10/6/4，最后恢复基线。 */
:On Error exit
:r cleanup_week13_test.sql
:r 00_reset_week13_test.sql
:r prepare_business_week13.sql
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
DECLARE @a INT=(SELECT order_id FROM dbo.orders WHERE order_no='W13-BIZ-A');
DECLARE @b INT=(SELECT order_id FROM dbo.orders WHERE order_no='W13-BIZ-B');
DECLARE @err INT=0;
EXEC dbo.sp_complete_order @order_id=@a,@operator_id=1;
BEGIN TRY
 EXEC dbo.sp_complete_order @order_id=@b,@operator_id=1;
END TRY
BEGIN CATCH
 SET @err=ERROR_NUMBER();
END CATCH;
IF @err<>54004 THROW 54482,N'第二单须因库存不足54004失败',1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id=2)<>4
 OR (SELECT SUM(remaining_quantity) FROM dbo.material_batch WHERE material_id=2)<>4
 THROW 54482,N'库存和批次合计须都为4',1;
IF (SELECT status FROM dbo.orders WHERE order_id=@a)<>N'已完成'
 OR (SELECT status FROM dbo.orders WHERE order_id=@b)<>N'排队中'
 THROW 54482,N'订单状态不符合一成一败',1;
IF EXISTS(SELECT 1 FROM dbo.inventory_log WHERE order_id=@b)
 THROW 54482,N'失败单不能留下扣减流水',1;
IF @@TRANCOUNT<>0 THROW 54482,N'事务未结束',1;
SELECT N'顺序回归通过；双会话证据另见验证器' AS result,@err AS failed_error,4 AS remaining_quantity;
GO
:r cleanup_week13_test.sql
:r 00_reset_week13_test.sql
