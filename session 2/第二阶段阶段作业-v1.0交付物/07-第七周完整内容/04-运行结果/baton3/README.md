# 第 3 棒 本机证据目录（result/baton3）

| 文件/目录 | 内容 |
| --- | --- |
| `HeyTeaStoreDB_v0.1_本地迁移前备份.bak` | 本机迁移前的 v0.1 完整备份（任务书「迁移前必须备份」；.bak 不提交仓库） |
| `migration_local.txt` | 本机 week6/migration.sql 执行输出：前置检查通过、19 表行数与基线一致、指纹 19 PK/28 FK/13 UQ/47 CK/24 DF/3 UX/3 触发器 |
| `regression_local.txt` | 本机迁移回归：15/15 写正反例、12/12 业务指标、19 表行数与 18 种库存基线一致 |
| `customization_materials_local.txt` | 本机补 4 种加料原料档案（幂等）输出 |
| `role_app_local.txt` | 本机 role_app.sql 输出：权限用例 8/8 符合、角色数 2、残留订单 0、残留表 NULL |
| `rehearsal_db_name.txt` | 空环境彩排用一次性库名（彩排结束后已删除） |
| `rehearsal_build.txt` | 彩排库构建日志：首次尝试被 09_full_setup 自带保护中断（该脚本按设计拒绝在非重建状态下执行，正式库经复核 19/3/4/42/11/22 指纹未变）；随后按 README 顺序 + 库名替换完整重建成功，7 步全 0 |
| `rehearsal_server.txt` / `rehearsal_app.log` | 彩排 Flask 服务输出与结构化请求日志（request_id 与各证据文件一致） |
| `rehearsal/` | 四角色演示链真实 HTTP 证据（01–09），可复现脚本 `demo_chain.sh`；见[验收清单](验收清单.md)「空环境彩排记录」 |
| `验收清单.md` | 《分工》第九节 13 项逐项核对与证据指引 |

> 说明：本机以真实 HTTP 响应（状态码 + 页面/JSON 片段 + request_id）存档代替浏览器截图；
> 前两棒的浏览器截图证据见 `result/final-audit/ui-preview-results/` 等历史目录。
