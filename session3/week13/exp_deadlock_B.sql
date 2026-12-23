/* 死锁反例：P90=10/Q89=8，先执行prepare_deadlock_week13.sql。
   A1持有P、B1持有Q；A2等待Q，再启动B2请求P；保存1205和现场锁。
   P/Q为无批次的演示行，不等同真实订单过程；真实业务另有补验。
   牺牲方状态由CATCH实际记录并回滚；幸存方提交。
   A净变动P-1/Q-4，B净变动P+5/Q+1；改进版保持这些变动。
   暂停点事务1，结束后0；分步运行，不一次执行整个文件。 */
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET QUOTED_IDENTIFIER ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT <> 0
    THROW 54410, N'请使用无外层事务的一次性测试库', 1;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SET LOCK_TIMEOUT 60000;
SELECT @@SPID AS B_SPID, DB_NAME() AS db_name, CONVERT(NVARCHAR(40), SYSDATETIMEOFFSET(), 127) AS start_time;

/* ---------- B1：补货事务先占住 Q（89），停在持有 Q 的状态 ---------- */
BEGIN TRAN;
UPDATE dbo.inventory SET quantity = quantity + 1 WHERE material_id = 89;
SELECT N'B1 已持有 Q(89) 的排他锁（库存 9），接着执行 B2 请求 P' AS step,
       quantity AS Q_value, @@TRANCOUNT AS open_transactions
FROM dbo.inventory WHERE material_id = 89;
GO

/* ---------- B2：请求 P（90，A 持有），与 A2 请求 Q 构成循环 ---------- */
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET QUOTED_IDENTIFIER ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT <> 1 THROW 54410, N'B2 必须先执行 B1（当前没有打开的事务）', 1;
DECLARE @err INT = NULL, @msg NVARCHAR(2048) = NULL;
BEGIN TRY
    /* 这一步要对 P(90) 的行请求 X 锁，而 A 握着 → 等待；A 也在等 Q → 成环 */
    UPDATE dbo.inventory SET quantity = quantity + 5 WHERE material_id = 90;
    COMMIT;
    SELECT N'B2 提交（A 先被结束）' AS step, quantity AS P_value, 0 AS open_transactions
    FROM dbo.inventory WHERE material_id = 90;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    SET @msg = ERROR_MESSAGE();
    SELECT N'B2 收到错误（可能被当作牺牲品）' AS step, @err AS error_number,
           @msg AS error_message, XACT_STATE() AS xact_state, @@TRANCOUNT AS open_transactions;
    IF XACT_STATE() <> 0 ROLLBACK;
END CATCH;

SELECT N'B2 结束后的库存' AS step, i.material_id, i.quantity
FROM dbo.inventory AS i WHERE i.material_id IN (89, 90) ORDER BY i.material_id;
GO
