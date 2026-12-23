/* 仅清理当前连接；取消查询后仍须显式执行。测试库由验证工具清理。 */
IF @@TRANCOUNT>0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SET LOCK_TIMEOUT -1;
EXEC sys.sp_set_session_context N'employee_id',NULL;
EXEC sys.sp_set_session_context N'inventory_source',NULL;
SELECT @@SPID AS session_id,@@TRANCOUNT AS open_transactions,
       transaction_isolation_level
FROM sys.dm_exec_sessions WHERE session_id=@@SPID;
GO
