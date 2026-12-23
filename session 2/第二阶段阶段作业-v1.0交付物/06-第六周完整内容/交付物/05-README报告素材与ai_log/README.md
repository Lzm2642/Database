# 第六周成果 · 阅读入口（README）

> 本周（第二阶段第 2 周，ch7 函数依赖与规范化）：在第五周 ER 分析与问题清单的基础上，
> 完成**函数依赖与更新异常分析、范式判定、规范化/反规范化取舍**，并用 `migration.sql`
> 实施结构修正、用 `regression.sql` 证明语义保持。
>
> **一句话结论**：v0.1 → 目标结构（17 → 19 表、+3 外码、+2 唯一码、+3 触发器）**迁移成功**；
> 三类业务查询与 12 项关键数字**迁移前后完全一致，差异 = 0**；权限边界不变并按最小权限补齐新对象。

- **数据库**：`HeyTeaStoreDB`（迁移后 19 张表）
- **初始状态**：v0.1（`session 1/sql/09_full_setup.sql`）＋ `constraint.sql` ＋ `role.sql`
- **设计基线**：`session 1/`；第五周结构问题见 `session 2/week5/`

---

## 一、交付物对照（任务书五类）

| 任务书本周作业 | 本目录文件 | 责任 | 状态 |
| --- | --- | --- | --- |
| ① 依赖与范式分析 | `依赖与范式分析.md` | 组员一 | ✅ |
| ② 重构方案（目标模式 / ER 更新 / 数据字典） | `重构方案.md`、`喜茶门店管理系统ER图-v0.2.drawio`（+PNG/PDF） | 组员一 | ✅ |
| ③ `migration.sql` ＋ 执行日志 | `migration.sql`、`迁移执行日志.md`、`执行日志/migration_组员三复现.txt` | 组员二 / 组员三复现 | ✅ |
| ④ `regression.sql` ＋ 回归结果 | `regression.sql`、`回归测试结果.md`（定稿）、`迁移前基线结果.md` | 组员二 / 组员三 | ✅ |
| ⑤ README / 报告素材 / ai_log | 本文件、`报告素材.md`、`session 2/ai_log/AI使用记录-week6.md` | 组员三 | ✅ |
| 迁移前备份（任务书硬性要求） | `HeyTeaStoreDB_v0.1_迁移前备份.bak`、`备份数据副本/`、`迁移前备份与复现执行记录.md` | 组员三 | ✅ |
| 权限验证 | `role_w6.sql`、`权限验证结果.md` | 组员三 | ✅ |
| 交叉复核 | `交叉复核记录.md`、`第六周完成情况核对.md` | 组员二 / 组员三 | ✅ |

---

## 二、目录与阅读顺序

```text
第六周任务讲解.docx / 第六周任务分工.md     ← 任务与分工
   ├─ 依赖与范式分析.md                      ← 组员一：FD / 异常 / 1NF–3NF
   ├─ 重构方案.md                            ← 组员一：目标模式与四个决策点定案
   ├─ 迁移前基线结果.md                      ← 组员二：迁移前结构与业务数字
   ├─ migration.sql → 迁移执行日志.md         ← 组员二：迁移脚本与本机执行
   ├─ 迁移前备份与复现执行记录.md             ← 组员三：.bak / CSV / 独立复现
   ├─ HeyTeaStoreDB_v0.1_迁移前备份.bak       ← 组员三：迁移前完整备份
   ├─ 备份数据副本/                          ← 组员三：8 张关键表 CSV
   ├─ regression.sql → 回归测试结果.md（定稿） ← 三类业务查询 + 完整性 + 三列对比
   ├─ role_w6.sql → 权限验证结果.md           ← 组员三：迁移后权限 26/26
   ├─ 交叉复核记录.md                        ← 组员二核对分析文档
   └─ 第六周完成情况核对.md                   ← 组员三：逐条验收
执行日志/                                    ← 原始执行输出（GBK 解码前）
```

---

## 三、迁移做了什么（一页看全）

| 编号 | 变更 | 定案 | 结果 |
| --- | --- | --- | --- |
| W5-1 | 新增 `supplier`、`material_supplier`；`restock_record` 加可空 `supplier_id` | 执行 | 新增 2 表、3 外码、2 唯一码；两表 0 行（无源数据） |
| W5-2 | 触发器一 `trg_inv_batch_consistency`（50001） | 执行 | 有批次原料的库存总量 ≠ 批次剩余合计 → 硬错误 |
| W5-5 | 触发器二 `trg_material_new_inventory` | 执行 | 新增原料自动建库存行，消除 D5 的 547 场景 |
| W5-8 | 触发器三 `trg_restore_requires_hold`（50003） | 可选增强，已启用 | 「恢复必有预扣」单向校验 |
| W5-3 / W5-4 / W5-6 / W5-7 | `option` 改名、代理码、积分、每单 ≥1 明细 | **不改** | 保留理由见《重构方案》§六 |
| — | 5 个快照列（`unit_price` / `amount` / `loss_amount` / `expire_time` / `points`） | **保留** | 时点锁定语义 |

**结构指纹**：

| 项 | 迁移前 | 迁移后 |
| --- | --- | --- |
| 表 / PK / FK / UQ | 17 / 17 / 25 / 11 | **19 / 19 / 28 / 13** |
| CK / DF / 筛选唯一索引 | 47 / 24 / 3 | 47 / 24 / 3 |
| 触发器 | 0 | **3** |
| 既有 17 表行数 | 307 行 | **307 行（逐表不变）** |

---

## 四、复现步骤

### 4.1 从当前迁移后状态重跑回归

```bash
cd "session 2/week6"
sqlcmd -S .\SQLEXPRESS -E -C -b -d HeyTeaStoreDB -i regression.sql > 回归结果.txt 2>&1
sqlcmd -S .\SQLEXPRESS -E -C -b -d HeyTeaStoreDB -i role_w6.sql    > 权限结果.txt 2>&1
```

### 4.2 从 v0.1 完整复现（组员三的实际执行链路）

```bash
# 1) 重建 v0.1（空库）
cd "session 1/sql"
sqlcmd -S .\SQLEXPRESS -E -C -b -i 09_full_setup.sql
sqlcmd -S .\SQLEXPRESS -E -C -b -i constraint.sql
sqlcmd -S .\SQLEXPRESS -E -C -b -i role.sql
sqlcmd -S .\SQLEXPRESS -E -C -b -i view.sql       # 创建四个视图，09不包含它

# 2) 迁移前备份（必须先做）
cd "../../session 2/week6"
sqlcmd -S .\SQLEXPRESS -E -C -b -Q "BACKUP DATABASE HeyTeaStoreDB TO DISK=N'...\HeyTeaStoreDB_v0.1_迁移前备份.bak' WITH INIT, CHECKSUM"

# 3) 迁移 + 回归 + 权限
sqlcmd -S .\SQLEXPRESS -E -C -b -d HeyTeaStoreDB -i migration.sql  > 执行日志/migration_复现.txt 2>&1
sqlcmd -S .\SQLEXPRESS -E -C -b -d HeyTeaStoreDB -i regression.sql > 执行日志/regression_复现.txt 2>&1
sqlcmd -S .\SQLEXPRESS -E -C -b -d HeyTeaStoreDB -i role_w6.sql    > 执行日志/role_w6_复现.txt 2>&1
```

> **实例名**：组员二环境是默认实例 `.`，组员三环境是命名实例 `.\SQLEXPRESS`。
> 命令里的 `-S` 按自己的环境改，其余参数一致。
> `migration.sql` 头部声明的初始状态是 v0.1＋`constraint.sql`；`role.sql` 不影响迁移本身，
> 但迁移后跑权限验证需要它先建好角色与测试用户。

### 4.3 回滚到 v0.1

```sql
ALTER DATABASE [HeyTeaStoreDB] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
RESTORE DATABASE [HeyTeaStoreDB] FROM DISK = N'...\HeyTeaStoreDB_v0.1_迁移前备份.bak' WITH REPLACE;
ALTER DATABASE [HeyTeaStoreDB] SET MULTI_USER;
```

---

## 五、应用层写库存约定（迁移后必须遵守）

触发器一把「库存总量 = 批次剩余合计」从静默不一致变成了硬错误（50001）。**涉及批次原料的
入库、扣减、盘点必须遵守**：

> **批次侧先写 → 库存侧后写 → 同一事务。**

示例（`regression.sql` §2.3 正例已实测）：

```sql
BEGIN TRANSACTION;
UPDATE dbo.material_batch SET remaining_quantity = remaining_quantity + @delta WHERE batch_id = @b;
UPDATE dbo.inventory      SET quantity          = quantity          + @delta WHERE material_id = @m;
COMMIT;
```

- 未启用批次管理的 11 种原料不受触发器一约束（它们的 `inventory.quantity` 是唯一权威记录）。
- 恢复预扣必须已有同单同原料的预扣流水，否则触发器三报 50003（`regression.sql` §2.4）。
- 供应商域归库管员维护、店长只读；店员无权限（`权限验证结果.md`）。

---

## 六、验收状态

对照《第六周任务分工》§五 验收清单，逐条状态见 `第六周完成情况核对.md`：**原8项交付已具备，原4项收尾已关闭；2026-10-28进一步完善见新增记录**。

原组员一的 4 项收尾已于 2026-10-20 全部闭环并复核：

| # | 原事项 | 结果 |
| --- | --- | --- |
| 1 | ER 图未更新 | ✅ `喜茶门店管理系统ER图-v0.2.drawio`：19实体 / 26业务联系 / 28实际连线，8个可空外码，已导出 PNG / PDF |
| 2 | `demo_anomalies.sql` 未入库 | ✅ 已入库；`执行日志/demo_anomalies.txt` 收尾 17/17、307 行、0 触发器 |
| 3 | 《重构方案》笔误 | ✅ §3.3 改为 5 行；§八改为 50001 / 50003；§3.4 / §3.6 改为 `THROW` |
| 4 | §2.3 配对措辞 | ✅ 已改写 |

提交用打包见 `交付物/`（按《第六周任务讲解》当周产出组织），清单见 `交付物/交付物清单.md`。

---

*本周结构可以变，语义必须保持：迁移前后业务数字差异 = 0 是全组验收底线。*

## 七、2026-10-28进一步完善与独立验证

详见[完善与验证记录](2026-10-28完善与验证记录.md)。范式分析不再将1NF例外勾为2NF/3NF，
补货原料冗余与批次事件条件性依赖如实保留；供应报价不冒充历史采购价快照。

migration.sql、regression.sql和role_w6.sql按`-d`或SSMS当前库运行，不再内部切回正式库。
迁移只逐步提交，失败只撤销当前步骤，完整回退需已保存的备份；指纹不符应停止，不自动覆盖。
regression新增严格错误号、结构、行数及库存断言；失败配合`-b`非零退出。权限验证要求26项通过且越权号为229。

异常演示只允许独立`HeyTeaStoreDB_demo*`或`HeyTeaStoreDB_Audit*`的v0.1基线，示例：

```powershell
sqlcmd -S . -E -C -b -f 65001 -d HeyTeaStoreDB_demo -i demo_anomalies.sql
```

已有备份还原时须先查询逻辑文件名，并为临时库指定独立物理文件路径；旧脚本含固定USE，
不能只改-d就重建副本。可用以下标准库工具自动构造随机独立库、运行正反例并删除自己创建的库：

```powershell
$env:PYTHONIOENCODING='utf-8'
python 验证工具/verify_week6.py --server .
```

工具需有建库权限；所有业务写入均在随机Audit库中。日志默认归档到执行日志/2026-10-28完善验证，
再次运行可用--output指定新的目录，避免覆盖历史记录。该验证不代表第7至9周Web功能已经完成。
