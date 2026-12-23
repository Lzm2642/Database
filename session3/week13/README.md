# 第13周并发实验与复现

本周围绕库存完成写等待、隔离级别、死锁及业务回归。黎子木负责原写等待/抢库存演示，王鹏杰负责隔离对照及交叉复核，陈建宇负责死锁与整合。2026-12-07修订补齐复核项，保留原成员的历史证据。

第三阶段总入口见[上级README](../README.md)，完整报告见[阶段报告v2.0](../阶段报告-v2.0.md)。当前修订结果保存到 `result/review-fix-full-20261207/`；旧 `final` / `final-rerun` 对应修订前版本，其中已知结果字段归档问题见复核文档，不能当作当前脚本结果。

## 环境和一键复现

需要Windows、SQL Server、ODBC Driver 18、ODBC版sqlcmd及可建删个人测试库的本地身份。运行身份需能查看本实验连接的请求和锁；权限不足时由教师/助教协助采集，不增加应用角色权限。

在仓库根目录用PowerShell执行：

```powershell
python -m venv 'session 2/week7-9/.venv313'
& 'session 2/week7-9/.venv313/Scripts/pip.exe' install -r 'session 2/week7-9/requirements.txt'
$env:W2_TEST_SERVER='lpc:.\SQLEXPRESS'
$env:W2_TEST_RESULT_LABEL='my-week13-run'
& 'session 2/week7-9/.venv313/Scripts/python.exe' 'session3/week13/tools/verify_week13.py'
```

已有虚拟环境可跳过前两行。完整验收前清除上次排查使用的 `W13_SKIP_PYTEST`、`W13_SKIP_REGRESSION`、`W13_KEEP_DB`、`W13_PREPARE_ONLY` 环境变量。

工具自动安装v0.1→week6迁移→应用扩展→week10程序对象→week11触发器→week12事务，使用不同随机副本隔离并发、旧周SQL和应用测试夹具；隔离专项也自动建立自己的副本。正式库只读，不修改RCSI。

当前统一入口执行：

1. 死锁反例：两条真实连接相反顺序访问演示行，记录1205、现场锁和回滚终值。
2. 升序改进：相同业务变动，89→90统一加锁，实际采到普通等待。
3. 真实订单/补货写等待：P扣2暂不提交，真实补货加5；提交轮13、回滚轮15。
4. 真实订单抢库存：P初始10，两单各需6；捕获B等A后提交A，核对一成一败、最终4。
5. 单会话业务回归入口 `test_week13.sql`，第10—12周SQL回归。
6. 调用 `tools/verify_isolation.py`，重放五组实际隔离对照及锁证据。
7. 应用全量pytest、会话恢复和随机库清理。

`full_validation_passed` 只在上述必需步骤全部通过、没有跳过、没有保留主副本、正式库前后只读快照相同时为true。这表示脚本覆盖的技术验收通过，不代表教师已确认业务口径差异。正式库不存在时快照为null，并明确记录 `formal_database_exists=false`，不冒充已核验真实正式库各表。

仅排查可设置 `W13_SKIP_PYTEST=1` 或 `W13_SKIP_REGRESSION=1`，结果明确为部分验收。隔离专项失败的副本名称、输出见日志；不能把跳过或失败改写成完整通过。

## 数据映射和可比性

| 场景 | 数据与预期 |
| --- | --- |
| 写等待、隔离、真实抢库存 | 原料P=2、Q=3，重置为10/8，并建匹配批次 |
| 死锁与改进 | 新建无批次演示行：P=90/10，Q=89/8 |
| 死锁反例 | A先90再89，B先89再90；A净变动P−1/Q−4，B为P+5/Q+1 |
| 升序改进 | 两边先89再90，业务净变动不变；两单都提交后P14/Q5 |
| 指定业务抢库存 | 副本专用商品W13-P6，每单只消耗P6；P及批次10→4 |
| 真实写等待 | 副本专用商品W13-P2，订单耗P2；实际已审核补货单入库P5 |

演示行只说明两行资源的锁顺序，不冒充正式商品完成事务。实验商品只存在随机副本，不改既有商品配方。真实订单用无预扣的历史兼容分支；网页继续采用已冻结的“下单预扣＋完成核验”，与教师原文差异见阶段报告。

`00_reset_week13_test.sql` 确实在临时副本创建批次原料索引 `IX_material_batch_material_w13`；正式库不变。选取无批次演示行便于单独展示反向行锁，不把未附探针的页锁/“自锁”推测当作既定原因。

## 手工双会话

先创建专用副本，不能直接在正式库重置：

```powershell
$env:W2_TEST_RESULT_LABEL='manual-week13'
$env:W13_PREPARE_ONLY='1'
$env:W13_KEEP_DB='1'
& 'session 2/week7-9/.venv313/Scripts/python.exe' 'session3/week13/tools/verify_week13.py'
```

工具打印 `[manual] database HeyTeaStoreDB_W2Test_<12hex>`；这是保留副本的初始化操作，完整验收标志为false。后续自动验收前清除这两个环境变量。打开A、B、监控三个窗口连接打印的同一个库，各查 `SELECT @@SPID`。本副本已经初始化原料2/3及演示行89/90。

每轮先在A/B执行 `isolation_cleanup.sql`；由初始化连接依次执行 `cleanup_week13_test.sql`、`00_reset_week13_test.sql`。然后按场景补初始化：

- 死锁/改进：再运行 `prepare_deadlock_week13.sql`。
- 真实订单/补货：再运行 `prepare_business_week13.sql`。

执行顺序：

| 场景 | 分步交错 |
| --- | --- |
| 死锁 | `exp_deadlock_A.sql` A1 → B文件B1 → A2等待 → B2；一方1205、另一方提交 |
| 改进 | fixed A文件A1持有89 → fixed B文件B1等待89 → A2提交 → B1返回后执行B2 |
| 真实写等待提交轮 | lock_wait_biz A文件A1 → B文件B1等待 → A文件第二块A2提交 |
| 真实写等待回滚轮 | 重置后A1 → B1等待 → A文件第三块A3回滚；不要执行A2 |
| 真实抢库存 | stock_race_biz A文件第一块A1 → B文件B1等待 → A文件第二块A2提交；B得到54004 |
| 隔离级别 | 使用[隔离专项交接](隔离级别对照说明与交接.md)和其独立副本，不混用两套重置 |

A1/B1等暂停点事务数刻意为1，结束点才应为0。不要一次执行整份A文件，尤其写等待的提交/回滚块是二选一。

监控窗口可执行下面查询；替换实际A/B会话号：

```sql
SELECT session_id,blocking_session_id,wait_type,wait_time,wait_resource
FROM sys.dm_exec_requests WHERE session_id IN (67,90);
SELECT request_session_id,resource_type,request_mode,request_status,resource_description
FROM sys.dm_tran_locks WHERE resource_database_id=DB_ID()
AND request_session_id IN (67,90);
```

双方结束后用普通读取核对库存，避免在A刚提交、B尚持锁时误把正常读等待称作“自锁”。不使用READPAST证明完整终值。各窗口最后执行 `isolation_cleanup.sql` 恢复RC、锁超时及上下文；初始化连接清理订单并重置。手工副本保留供观察，结束后由创建人核对完整随机库名再删除。

## 证据、边界和历史

`concurrency-evidence.json` 分别保存deadlock、fixed、lock_wait_business、stock_race，各段用独立结果变量；持锁时和阻塞时保存资源类型、模式、GRANT/WAIT及表名，1205后终值依牺牲方推导。隔离专项摘要和完整来源路径保存在同次结果目录，便于追踪。

旧成员脚本和结果保留；新增真实业务写等待用于补强整合覆盖。只声明这一组反向行锁循环被统一顺序消除，普通等待仍存在；不宣称解决所有死锁或隔离异常。

[原始交叉复核及本轮关闭记录](陈建宇交叉复核-王鹏杰-20261207.md)。成员签名由本人填写。
