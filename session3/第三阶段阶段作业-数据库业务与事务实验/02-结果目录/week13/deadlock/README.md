# 死锁与改进的证据（陈建宇 · 任务 5）

> 2026-12-07修订说明：本目录两份原始JSON对应旧版本，保留历史。复核发现其中 `deadlock.A2/B2` 被后续订单结果变量覆盖，原1205仍见errors/events；不得当作修订后原始结果。当前重新执行的完整证据见[本轮并发记录](../review-fix-full-20261207/concurrency-evidence.json)及[统一摘要](../review-fix-full-20261207/summary.json)。改进已改为89→90升序，业务净变动保持原反例，两边成功后P14/Q5。

本目录只放**证据文件本身**，解读见 `../../README.md` 第 4—5 节。

| 文件 | 来源 | 内容 |
| --- | --- | --- |
| `concurrency-evidence-final.json` | `../final/concurrency-evidence.json` 原样拷贝 | 第一次整链：A=77、B=88，A 被选为牺牲品 |
| `concurrency-evidence-final-rerun.json` | `../final-rerun/concurrency-evidence.json` 原样拷贝 | 第二次整链：A=82、B=83，B 被选为牺牲品 |

两次记录里都包含：

- `metadata`：服务器版本、库名、`rcsi = false`、两个会话的 `transaction_isolation_level = 2`（READ COMMITTED）；
- `events`：按时间顺序的采样，含
  - `A waits B (before B2)`：`blocking_session_id = B`、`wait_type = LCK_M_X`（反向环形成前的单向等待）；
  - `deadlock`：被终止方的 `error_number = 1205`、`xact_state = -1`、`error_message` 原文；
  - `B waits A on P (fixed)`：改进段中 B 排在 A 的 P 行上（**普通等待，不是死锁**）；
  - `fixed durations`：A2 耗时（0.002—0.003 s）；
- `deadlock.inventory_after_rollback`：牺牲方回滚、幸存方提交后的 P/Q 终值；
- `fixed.inventory_final`：改进段两轮跑完的终值 `P(90) = 13`、`Q(89) = 10`，且 `errors = []`（全程无 1205）。

两次的终值不同（A 牺牲 → `90=15/89=9`；B 牺牲 → `90=9/89=4`）**不是异常**：死锁由 SQL Server 自行挑选牺牲方，只保留幸存方的变更，`verify_week13.py` 按牺牲方推期望值、不写死单一数字。详见 `../../README.md` 4.1 节。

> 这两个 JSON 是**整链运行时自动落盘的原始产物**，不是手工整理的摘录；`result/final/summary.json`、`result/final-rerun/summary.json` 里同名的 `events` 与 `deadlock_1205` / `deadlock_fixed` 断言项可与本目录逐项对上。
