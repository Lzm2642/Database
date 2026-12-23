# 第 10 周 · 存储过程与函数（session3/week10）

> 数据库：HeyTeaStoreDB v1.0（19 表 / 3 触发器 / 4 视图）+ `migration_week10.sql` 折扣字段
> 成员：黎子木（任务 1/4）、王鹏杰（任务 2/3）、陈建宇（任务 5/6）
> 目录约定见《第10周任务分工.md》，金额对账与待确认事项见[第 10 周整合对齐](第10周整合对齐.md)。

## 一、目录结构

```text
session3/week10/
├── 第10周任务分工.md          # D1 冻结口径（对象/参数/错误码/折扣规则）
├── 交接记录.md                # 决策登记、教学点、验收对照
├── migration_week10.sql       # C：orders 折扣三列 + 历史回填 + 约束 + 自检
├── function.sql               # 销售汇总、补货量、折扣
├── procedure.sql              # 销售统计、库存调整、折扣报价
├── test_inventory.sql         # B：可用库存、补货边界、盘点及事务回滚
├── test_week10.sql            # 销售、折扣、库存的统一 SQL 验收入口
├── 库存页面调用与验证.md       # B：接口、页面接入和验证结果入口
├── test_discount.sql          # C：折扣对象测试（21 用例，可独立运行）
├── 页面调用替换说明.md         # C：订单创建链路如何调用数据库对象
├── tools/verify_week10.py     # C：一次性测试库全链路验证驱动
└── result/                    # 结果记录（verify_week10.py 输出落在这里）
```

## 二、执行顺序（正式库）

```text
09_full_setup.sql → constraint.sql → role.sql → view.sql
→ week6/migration.sql → customization_names.sql → customization_materials.sql
→ crystal_boba.sql → role_app.sql
→ migration_week10.sql → function.sql → procedure.sql
```

所有脚本不带 `USE`，用 `sqlcmd -d <库名>` 指定目标库；均为 `CREATE OR ALTER` / 幂等写法，可重复执行。
测试脚本在一次性测试库运行，见下一节。

## 三、验证方式

**推荐：一次性测试库全链路（不动正式库）**

```bat
set W2_TEST_SERVER=.\SQLEXPRESS
set W2_TEST_RESULT_LABEL=week10-run
python tools/verify_week10.py
```

驱动会自动创建一次性测试库、执行完整构建链及 `test_week10.sql`、运行应用 pytest、清理测试库，并校验正式库指纹。统一 SQL 入口同时运行销售、折扣和库存脚本。应用测试包含销售两种对象的结果对拍及订单完成流程。可设置 `W2_TEST_RESULT_LABEL` 指定结果子目录，避免覆盖既有结果。

**手动执行（在测试库）**

```bat
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d HeyTeaStoreDB_W2Test_xxxxxxxxxxxx ^
  -i migration_week10.sql -i function.sql -i procedure.sql -i test_week10.sql
```

`test_discount.sql` 末尾自带汇总：符合 = 总数即通过，否则抛 50050（配合 `-b` 非零退出）。
统一入口使用 sqlcmd 的相对路径指令，从 `session3/week10` 运行。销售脚本继承 `-d` 指定的测试库，并在错误码与预期不符时终止。销售的正常、无数据和单日金额由应用测试中的 `test_week10_sales.py` 断言。

## 四、折扣规则（D1 冻结）

| 输入 | 折扣率 |
| --- | --- |
| 非会员 | 1.00 |
| 会员且订单原价 < 100.00 | 0.95 |
| 会员且订单原价 >= 100.00 | 0.90 |

- 订单级折扣：`orders.original_amount` / `discount_rate` / `discount_amount` 三列快照，`amount` 为成交金额。
- 分类折扣暂不启用：`@category_id` 只做存在性校验（NULL 跳过），不影响折扣率。
- 规则只存在于数据库（`fn_discount_rate`）；页面/应用不重复计算，只调用 `sp_discount_quote` 取结果。
- 金额取整沿用现行实现：先将优惠金额四舍五入到分，成交金额用原价减优惠。例如原价 18.10 元打九五折，优惠 0.91 元，实收 17.19 元。
- 错误码：51001 金额为空 / 51002 会员或分类不存在 / 51003 金额为负 / 51004 折扣结果自检失败；函数对非法输入返回 NULL（标量函数禁止 THROW，见《交接记录.md》）。
- 销售报表口径（2026-11-18 定案，见《交接记录.md》§九）：`sp_sales_statistics` 结果集 1 = 订单数 / 销售数量 / 销售金额（折前） / 优惠金额 / 实收金额；商品明细与 `fn_sales_summary` 为折前口径并逐行对拍；`order_item.unit_price` 为折前单价快照。

## 五、库存调整与补货

安装 `function.sql` 和 `procedure.sql` 后即可使用现有库存页面。页面的补货缺口由 `fn_replenishment_qty` 返回，盘点表单通过 `sp_inventory_adjust` 写入。参数、批次规则及本次验证见[库存页面调用与验证](库存页面调用与验证.md)。
