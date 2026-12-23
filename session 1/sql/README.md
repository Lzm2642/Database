# sql/ · 第一—四周 SQL 脚本（直接收录）

> 本目录**直接收录**本项目产出的全部 SQL 脚本，按执行顺序排列，可在本目录下直接执行。
> 第一、二周的任务是业务流程与关系模式设计，没有产出 SQL；SQL 从第三周建库开始。
> `week1-4 内容/week3/`、`week1-4 内容/week4/` 是脚本的按周归档位置，与本目录内容一致（提交快照，打包后不再改动）。

---

## 一、文件清单与执行顺序

| 顺序 | 文件 | 作用 | 前置条件 |
| ---: | --- | --- | --- |
| 1 | `01_create_base_tables.sql` | 建库 + 商品与原料主数据 7 张表 | 无 |
| 2 | `02_insert_base_data.sql` | 分类 / 规格 / 选项 / 原料 / 商品 / 定价 / 配方 | 需先执行 `01` |
| 3 | `03_create_order_tables.sql` | 会员 / 员工 / 订单 / 订单明细 4 张表 | 需先执行 `01`（引用商品） |
| 4 | `04_insert_order_data.sql` | 交易域样例数据 | 需先执行 `03` |
| 5 | `05_create_inventory_tables.sql` | 库存 / 批次 / 流水 / 报损 / 补货 6 张表 | 需先执行 `01`、`03` |
| 6 | `06_insert_inventory_data.sql` | 库存域样例数据 | 需先执行 `05` |
| 7 | `07_crud.sql` | 商品 / 订单 / 库存三段 CRUD | 需先执行 `06` |
| 8 | `08_verify_queries.sql` | 数据齐全性、25 条外码孤儿检查、业务查询、自洽校验 | 需先执行 `07` |
| 9 | `09_full_setup.sql` | **`01`—`08` 的按序拼接**，空库一条命令跑完 | 无（演示推荐入口） |
| 10 | `constraint.sql` | 补充 `CK_member_phone` + 六类约束 31 条正反例 | 需先执行 `08`（或 `09`） |
| 11 | `role.sql` | 3 个数据库角色 + 最小权限 + 16 条正常 / 越权用例 | 需先执行建表与数据 |
| — | `query.sql` / `view.sql` | 20 条多表查询 / 4 个统计视图（只读） | `08` 之后任意时点 |
| — | `drop_database.sql` | 重跑前删库（不属于建库链路） | 库已存在时使用 |

执行顺序：`01 → 02 → … → 08 → constraint.sql → role.sql`；
`query.sql` / `view.sql` 是只读脚本，位置任意。演示推荐直接用 `09_full_setup.sql`。

---

## 二、与任务书《建议目录结构》的对应

| 任务书建议文件名 | 本包文件 |
| --- | --- |
| `01_create_database.sql` + `02_create_tables.sql` | `01` / `03` / `05`（按域分三次建表，外码与检查约束内联） |
| `03_sample_data.sql` | `02` / `04` / `06`（按域三批样例数据） |
| `04_crud.sql` | `07_crud.sql` |
| `query.sql` | `query.sql` |
| `view.sql` | `view.sql` |
| `constraint.sql` | `constraint.sql` |
| `role.sql` | `role.sql` |

> 任务书明确「文件名可按已有项目调整，但 README 中的路径、依赖顺序必须与实际文件一致」。
> 本包同时保留 `week1-4 内容/week3/`、`week1-4 内容/week4/` 按周归档（含说明与验证文档），与本目录内容一致。

---

## 三、怎么跑

```bash
# 服务器名按本机实例填写：默认实例用 -S .，命名实例用 -S 主机名\实例名（示例：localhost\SQLEXPRESS）
# -b 遇错即停；-f 65001 保证中文输出不乱码
# 方式一：一条命令（推荐）
sqlcmd -S . -E -C -b -f 65001 -i 09_full_setup.sql
sqlcmd -S . -E -C -b -f 65001 -i constraint.sql
sqlcmd -S . -E -C -b -f 65001 -i role.sql
sqlcmd -S . -E -C -b -f 65001 -i query.sql
sqlcmd -S . -E -C -b -f 65001 -i view.sql

# 方式二：逐份按第一节顺序执行（便于定位问题）

# 重跑前先删库
sqlcmd -S . -E -C -b -i drop_database.sql
```

> 所有 `.sql` 为 UTF-8 with BOM，SSMS 直接打开执行亦可（见根 `README.md` 第四节、第六节）。
