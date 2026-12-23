/* 死锁反例：P90=10/Q89=8，先执行prepare_deadlock_week13.sql。
   A1持有P、B1持有Q；A2等待Q，再启动B2请求P；保存1205和现场锁。
   P/Q为无批次的演示行，不等同真实订单过程；真实业务另有补验。
   牺牲方状态由CATCH实际记录并回滚；幸存方提交。
   A净变动P-1/Q-4，B净变动P+5/Q+1；改进版保持这些变动。
   暂停点事务1，结束后0；分步运行，不一次执行整个文件。 */
SET NOCOUNT ON;
SET XACT_ABORT OFF;                /* CATCH保存实际事务状态 */
SET QUOTED_IDENTIFIER ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT <> 0
    THROW 54400, N'请使用无外层事务的一次性测试库', 1;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SET LOCK_TIMEOUT 60000;            /* 等待要留给监控采集，别提前超时 */
SELECT @@SPID AS A_SPID, DB_NAME() AS db_name,
       (SELECT transaction_isolation_level FROM sys.dm_exec_sessions WHERE session_id = @@SPID) AS iso_level,
       CONVERT(NVARCHAR(40), SYSDATETIMEOFFSET(), 127) AS start_time;

/* ---------- A1：订单事务先占住 P（90），停在持有 P 的状态 ----------
   一句 UPDATE 就拿下该库存行的键 X 锁，这就是「A 占着 P」的最小证据。 */
BEGIN TRAN;
UPDATE dbo.inventory SET quantity = quantity - 1 WHERE material_id = 90;
SELECT N'A1 已持有 P(90) 的排他锁，等 B1 完成后再执行 A2' AS step,
       quantity AS P_value, @@TRANCOUNT AS open_transactions
FROM dbo.inventory WHERE material_id = 90;
GO

/* ---------- A2：在 B1 已锁 Q、B2 已在等 P 之后执行：请求 Q（89） ---------- */
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET QUOTED_IDENTIFIER ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%' OR @@TRANCOUNT <> 1 THROW 54400, N'A2 必须先执行 A1（当前没有打开的事务）', 1;
DECLARE @err INT = NULL, @msg NVARCHAR(2048) = NULL;
BEGIN TRY
    /* 同一事务内直接冲 Q 的键行 → 等 B，而 B 正在等 A 手里的 P → 成环 */
    UPDATE dbo.inventory SET quantity = quantity - 4 WHERE material_id = 89;
    COMMIT;
    SELECT N'A2 提交（B 先被结束）' AS step, quantity AS Q_value, 0 AS open_transactions
    FROM dbo.inventory WHERE material_id = 89;
END TRY
BEGIN CATCH
    /* 记录实际事务状态，必要时清理；不能提交被终止的事务。 */
    SET @err = ERROR_NUMBER();
    SET @msg = ERROR_MESSAGE();
    SELECT N'A2 收到错误（可能被当作牺牲品）' AS step, @err AS error_number,
           @msg AS error_message, XACT_STATE() AS xact_state, @@TRANCOUNT AS open_transactions;
    IF XACT_STATE() <> 0 ROLLBACK;
END CATCH;

/* 本轮结束后看 P/Q 是否回到基线：被回滚的一方，扣减不生效 */
SELECT N'A2 结束后的库存' AS step, i.material_id, i.quantity
FROM dbo.inventory AS i WHERE i.material_id IN (89, 90) ORDER BY i.material_id;
GO
