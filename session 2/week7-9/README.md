# 第 7–9 周 Web 应用（喜茶门店管理系统）

> 2026-12-07交互语义更新：订单页分别显示交易状态与制作进度。正常下单提交后交易已完成，制作仍排队；未开始制作且符合原队列规则的订单可撤销交易，按原耗料记录恢复库存一次。制作中/制作完成不走库存恢复路径。当前下单扣库策略继续沿用，教师阶段口径仍由小组沟通确认。见[交易、制作与撤销说明](../../session3/week13/交易完成与制作进度及撤销说明.md)。

> 本轮完整回归：**369项通过**（含8项新增状态/撤销用例），第10—12周SQL通过、随机库删除。[结果摘要](../../session3/week12/result/trade-state-20261207/summary.json)。下文346/308等数字是原运行历史，不代表本轮测试数量。

> **版本入口（2026-12-01）**：本目录继续用于第三阶段开发；第二阶段提交使用[独立交付包](../第二阶段阶段作业-v1.0交付物/README.md)，其业务基线为 308 项测试。下文 11 月历史记录保留原时间与结果，不能作为当前开发分支的安装依赖清单。当前开发分支的补货入库还需安装[第 12 周补货迁移及过程](../../session3/week12/README.md)，当前完整验证为 346 项通过。

> 组员与作业附件：[改动交接总结](组员交接与改动总结.md) · [第二棒Agent使用记录](ai_log/第二棒Agent使用记录.md)。两份总结依据原始记录和真实证据编排，覆盖功能迭代、交互思考、验证结果及同步注意事项。

> 2026-11-04 最终回归：当前 HEAD **308 passed in 197.34s**（0 失败/错误/跳过），
> 正式库 19 表指纹未变，临时测试库已删除；证据见 `result/final-r3-check/`。
> 最终交付标签 `w7-9-final-r3`；文档与预览证据同步标签 `w7-9-final-r3.1`（业务代码同 r3）。

> 订单列表现已按每页20条分页，保留状态筛选；最新整体检查见[整体检查记录](整体检查记录-20261102.md)。
> 商品编辑页现已支持店长维护每杯配方：修改用量、添加/移除原料，先预览差异再保存，旧订单耗料记录不变；28项相关测试通过，见[配方维护说明](配方维护说明.md)。
> 新增店长/库管员批次入库、批次记录直接展开、库存流水每页20条分页；原58项专项通过；店长权限更新后122项相关回归通过。该单表INSERT权限已按用户明确授权安装；店长继承店员和库管员全部业务操作，详见[批次入库与流水分页](批次入库与流水分页.md)。
> 演示备料：五种原先零可用量原料已按授权新增新鲜教学批次；原批次保留，复现须显式执行[新鲜教学批次补货说明](新鲜教学批次补货说明.md)中的SQL，不会在启动时自动补货。
> 当前可用库存界面更新（2026-11-02）：列表与详情优先显示真正能用于下单的数量，排除过期、未来及不可用批次；预警和补货缺口也按可用量计算，批次账面记录在详情中直接展开，放在库存流水之前。该显示补丁在教学备料标签r2之后，见[库存可用量说明](库存可用量说明.md)。
> 2026-11-02更新：四种加料教学库存及安全库存已补齐；零库存显示缺货，无批次显示未分批。教学备料归档标签为`w7-9-final-r2`（历史），当前最终标签为`w7-9-final-r3`；本次43项专项通过；下方240项为11月1日完整回归历史。数据初始化步骤与批次含义见[加料教学库存补齐](加料教学库存补齐.md)。

> 状态（2026-11-01）：三棒接力全部完成。四角色权限矩阵、统一异常/错误码、结构化日志、
> CSRF、顾客自助点单与本人订单、数据库受限角色、安全测试与全部文档齐备；
> 第三棒交付时 **212 项测试全绿**，交付版本 tag `w7-9-final`。
> 制作流程补丁阶段为 **227 passed in 47.26s**；
> 正式库指纹未变。最终进一步补齐真实受限执行身份，**240 passed in 229.83s**；交付标签`w7-9-final-r1`，见[最终集成收口记录](最终集成收口记录.md)。
>
> 文档入口：[操作手册](操作手册.md) · [阶段报告](阶段报告.md) · [分工说明](分工说明.md) ·
> [交接记录](交接记录.md) · [最终复查与约束清单](最终复查与约束清单.md) ·
> [大杯与加料补齐说明](大杯与加料补齐说明.md) · [AI 使用记录](ai_log/AI使用记录-week7-9.md)

## 一、功能总览

| 模块 | 店长 manager | 店员 clerk | 库管员 stockkeeper | 顾客 customer |
| --- | :-: | :-: | :-: | :-: |
| 登录 / 首页 / 商品查看 | ✓ | ✓ | ✓ | ✓ |
| 商品新增 / 编辑 / 上下架 / 配方维护 | ✓ | — | — | — |
| 订单查看 / 下单 / 取消 / 备注 / 温度 | ✓ | ✓ | — | — |
| 订单开始制作 / 制作完成 | ✓ | ✓ | — | — |
| 库存查看 | ✓ | ✓ | ✓ | — |
| 库存调整（写流水） | ✓ | — | ✓ | — |
| 新批次入库 | ✓ | — | ✓ | — |
| 自助点单 / 我的订单（仅本人） | — | — | — | ✓ |

- 下单 = 订单头 + 明细 + 库存扣减 + 批次扣减 + 流水，同一事务，失败全回滚；
  有批次原料「批次先写、库存后写」（触发器 50001 契约）。
- 金额与取餐号服务端生成；顾客 `member_id` 强制取自会话；金额 = Σ(数量 × 快照价)。
- 统一错误码：E1001 参数 / E2001 未登录 / E2002 无权限 / E3001 不存在 / E4001 业务冲突 /
  E5001 连接失败 / E5002 约束冲突（2627/547/50001/50003）/ E5003 未预期异常。
- 每个请求一行结构化 JSON 日志（request_id 贯穿，错误页「请求标识」与日志一一对应）。
- 写操作全部 CSRF 校验（表单隐藏域 / JSON 头 `X-CSRF-Token`）；SQL 全参数化；
  前端永不出现 SQL/表名/连接串/堆栈。

## 二、架构

```text
浏览器 ── 页面层 app/routes/*（路由：授权/CSRF/解析/响应）
          业务层 app/services/*（业务规则与事务边界）
          数据层 app/repositories/* + app/db.py（参数化 SQL、transaction()）
          SQL Server HeyTeaStoreDB v1.0（19 表 / 3 触发器 / 4 视图 / role_app·role_customer）
```

```text
week7-9/
├── run.py                    启动入口
├── requirements.txt          依赖（已锁版本）
├── .env.example              连接参数样例（DB_SERVER / DB_NAME / DB_CONNECTION_STRING）
├── app/
│   ├── __init__.py           应用工厂、蓝图注册、日志/错误处理器、会话身份复查
│   ├── config.py             配置（含 LOG_FILE）
│   ├── db.py                 连接、ping、transaction()（XACT_ABORT ON、10 秒锁等待）
│   ├── accounts.py           演示账号与 PBKDF2 口令校验
│   ├── auth.py               登录校验、role_required、session_identity_valid
│   ├── errors.py             统一异常与错误码（第 3 棒）
│   ├── logging_conf.py       结构化请求日志（第 3 棒）
│   ├── repositories/         account/product/order/inventory/transaction
│   ├── services/             auth/product/order/inventory/customization_rules/operation_error
│   ├── routes/               auth/page/product/order/inventory + operation_helpers
│   └── templates/            页面模板（含配方预览、错误页与顾客订单）
├── sql/
│   ├── customization_materials.sql   4 种加料原料档案（幂等）
│   └── role_app.sql          应用/顾客数据库角色 + 8 条权限用例（第 3 棒）
├── tests/                    订单、商品、库存、认证、安全、制作与真实受限执行身份测试
├── tools/verify_second_relay.py      一次性测试库全量回归入口
└── result/                   验证证据（transaction/baton3/order/inventory/…）
```

## 三、运行

```powershell
cd "session 2/week7-9"
python -m pip install -r requirements.txt
python run.py
```

打开 `http://127.0.0.1:5000/login`。演示账号见[操作手册](操作手册.md)（口令统一 `Demo@123`）。

### 连接参数

复制 `.env.example` 为 `.env` 后修改；默认：

- 实例 `.\SQLEXPRESS` · 库 `HeyTeaStoreDB` · 驱动 `ODBC Driver 18 for SQL Server` · Windows 集成认证

> 本机实例名按实际情况修改，请勿照抄。部署前必须在 `.env` 设置随机 `FLASK_SECRET_KEY`。

### 数据库准备（空环境）

当前主分支的库存和下单页面调用第 10 周的 SQL 对象。完成下列 v1.0 初始化后，按第 10 周说明执行 `migration_week10.sql`、`function.sql`、`procedure.sql`，应用回归也使用该周的验证入口。[第 10 周安装与验证](../../session3/week10/README.md)

1. 按顺序执行：`session 1/sql/09_full_setup.sql → constraint.sql → role.sql → view.sql`
   （均以 sqlcmd `-d` 指定目标库）。
2. 迁移 v0.1 → v1.0：`session 2/week6/migration.sql`（**迁移前必须备份**，任务书要求；
   脚本含前置指纹检查，非 v0.1 会拒绝执行）。
3. 先执行`sql/customization_names.sql`统一加料名称（黑糖珍珠、芋圆），保留原ID；再执行`sql/customization_materials.sql`补齐加料原料档案；随后执行`sql/crystal_boba.sql`新增脆啵啵加料（均可重复执行）。
4. 建立应用数据库角色：`sql/role_app.sql`（角色/用户幂等，8 条权限用例自检，
   不合格抛错非零退出）。已有本地v1.0库可在本目录执行
   `python tools/install_runtime_permissions.py --output result/final-integration`，
   安装角色后自动验证实际运行身份及业务表指纹不变。

```powershell
sqlcmd -S .\SQLEXPRESS -E -C -d HeyTeaStoreDB -i "session 2\week6\migration.sql"
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d HeyTeaStoreDB -i "session 2\week7-9\sql\customization_names.sql"
sqlcmd -S .\SQLEXPRESS -E -C -d HeyTeaStoreDB -i "session 2\week7-9\sql\customization_materials.sql"
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d HeyTeaStoreDB -i "session 2\week7-9\sql\crystal_boba.sql"
sqlcmd -S .\SQLEXPRESS -E -C -d HeyTeaStoreDB -i "session 2\week7-9\sql\role_app.sql"
```

下单和调整会真实写入所配置数据库，演示与测试建议使用独立副本。

## 四、测试

```powershell
python tools/verify_second_relay.py
```

需要 SQL Server 建库权限与 ODBC 版 sqlcmd；实例非默认时先设 `W2_TEST_SERVER=.\<实例名>`。
入口自动：创建随机命名一次性 v1.0 库 → 依次执行建库/约束/角色/视图/迁移/原料/应用角色脚本 →
跑全部测试 → 删除测试库 → 只读对比正式库19表指纹（不一致即报错）。
测试夹具使用管理员身份准备和清理数据；`test_restricted_runtime.py` 在真实业务请求期间
使用应用默认受限连接，覆盖四角色业务以及数据库禁止操作，不把夹具权限当作应用权限。

**不要直接对正式库跑 pytest**（conftest 会校验库名并拒绝）。

历史第三棒结果：`212 passed in ~25s`；制作补丁后为227项。最终补齐结果见
[最终集成收口记录](最终集成收口记录.md)，历史结果不覆盖。
覆盖：权限矩阵、CSRF、统一响应、约束冲突映射（2627/547/50001/50003→E5002）、
连接失败（E5001 不外泄）、未捕获异常（E5003）、结构化日志、受限数据库角色、
注入 payload 拒绝、伪造 member_id、跨会员订单隔离、下单事务与回滚、并发抢库存、
取消、大杯与七种加料、快照 v1/v2/v3 兼容。证据见 `result/transaction/`。

## 五、数据库权限设计（三层一致）

1. **页面层**：`role_required` + 菜单按角色渲染；
2. **服务层**：每次操作二次核对员工角色与「正常」状态、会员存在性；会话身份复查在
   每个入口（含只读页）生效——员工被停用/会员被删立即失效；
3. **数据库层**：`sql/role_app.sql`与`app/db.py`——
   `role_customer` 只读商品域 6 表；`role_app` 14 表 SELECT + 订单/明细/流水 INSERT +
   订单/明细/库存/批次 UPDATE、批次INSERT、配方INSERT/UPDATE/DELETE，并授权商品INSERT/UPDATE以支持店长维护；**DENY DELETE 订单与明细**（取消=状态改「已取消」）、
   无 DDL、无员工表写权限。每次建立Windows认证连接后立即以固定`app_user`执行
   `EXECUTE AS USER ... WITH NO REVERT`，核验权限后才向仓储返回连接；失败关闭连接，
   不回退到管理员身份。连接池已关闭，连接销毁结束受限会话。
   Windows认证是建立连接的身份，`app_user`是实际执行所有业务SQL的身份；
   当前没有声称已创建独立低权限Windows服务账户或SQL密码登录。
   该实现及部署边界见[最终集成收口记录](最终集成收口记录.md)。

## 六、已知限制（详见[最终复查与约束清单](最终复查与约束清单.md)）

- 商品删除为软删除（`status=下架`），不物理删除
- 取消仅限前方超过三杯且未制作的排队订单；历史预扣不完整须人工核查
- 甜度目前不改变糖浆耗料；每杯每种加料限一份；不做多加料自动免费升杯
- 付款流程、管理员用户管理页未实现（按分工可砍项）；库存流水和员工订单列表已分页，商品列表及顾客订单历史暂未分页。下单尚无请求幂等键，批次入库支持相同批次重复提交去重。
- 应用以Windows认证建立连接，再限制到`app_user`执行。`DB_EXECUTION_USER=app_user`为默认；
  空值仅供迁移/测试夹具，不用于正常Web部署；受限SQL执行不是可砍项
- 演示口令 `Demo@123` 仅供课程演示；默认 `SECRET_KEY` 仅供开发

## 七、第 5–6 周成果（随本提交一并交付）

- `session 1/`：第 1–4 周建库/约束/角色/视图脚本与证据
- `session 2/week5/`：ER 图 v0.2（drawio/png/pdf）、实体清单、业务规则与映射清单
- `session 2/week6/`：migration.sql、regression.sql、role_w6.sql、demo_anomalies.sql、
  v0.1 迁移前备份 `.bak`、迁移前后基线结果、依赖与范式分析、交叉复核记录
- 根目录：v0.1 数据库完整备份压缩包 `HeyTeaStoreDB_v0.1-黎子木、王鹏杰、陈建宇.zip`


脆啵啵加料：原料复用M017寒天晶球，每杯额外30克，默认加价3元（课程演示规则）。完成加料原料初始化后执行 `sql/crystal_boba.sql`，可重复执行，不改原料、库存或已有价格。饮品原配方若含晶球，额外加料与原配方耗料合并预扣；取消按原预扣记录退回。支持七种加料及NVARCHAR(100)内的紧凑快照。


### 芋圆、桂花冻现存库存分批演示（2026-11-02）

M019芋圆、M022桂花冻原有各900克已补批次，库位为冷藏柜C，教学截止时间2026-11-09 17:11:51（以SQL Server记录为准）。这是登记后7天的教学假设，不代表真实产品保质期，原料通用效期字段不据此改写。

复现时先按《加料教学库存补齐》执行原教学备料，再显式执行 `sql/addon_batch_registration.sql`。脚本仅将仍未分批的各900克登记到批次，不增加库存或伪造第二次入库流水，保留原流水与旧批次。重复执行不补货、不续期；若数量已变、存在其他批次或尚可取消订单的未分批预扣，则拒绝操作并要求核对。该脚本不放入启动或默认建库流程，避免自动补货或把空库当作已有900克。
