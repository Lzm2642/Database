# 第三周 · 组员 B 模块说明（业务表与外键约束）

> ⚠ **已废弃（历史留档）**：本文件是 2026-09-30 前提出的**乙版**设计（`order_type` / `platform_id` / `delivery_platform`），最终未采用。
> 定版以 `week2/week2-relational-schema.md`、`week3/第三周分工方案.md`、`week3/README.md` 为准；两版差异见 `week3/两版设计差异说明.md`。
> **请勿按本文件执行或引用。**

> 负责人：组员 B
> 对应文件：`03_create_business_tables.sql`、`04_add_constraints.sql`
> 依赖：先执行组员 A 的 `01_create_base_tables.sql`、`02_insert_base_data.sql`

## 1. 负责内容与分工对应

第三周分工中组员 B 负责“业务表与外键约束”，本模块交付：

| 分工要求 | 本模块实现 |
| --- | --- |
| 创建业务表 | 12 张业务表（见第 2 节） |
| 添加外键约束 | 25 个外键，全部在 `04_add_constraints.sql` |
| 添加业务约束 | 4 条联动 CHECK（到店/外卖规则、取餐号、配送字段、库存变动方向） |
| 到店订单和外卖订单逻辑 | `orders.order_type = 'STORE'` 时 `platform_id` 必须为空；`'DELIVERY'` 时 `platform_id` 必须非空，由 `CHK_orders_order_type_platform` 强制 |

表名按第二周定稿 `week2-relational-schema.md` 的命名规范（英文小写蛇形），与组员 A 的基础表命名一致。分工说明中的表名与本模块实际表名的对应关系：

| 分工说明中的表名 | 本模块实际表 | 说明 |
| --- | --- | --- |
| `ProductOption` | `spec` + `option` | 第二周定稿把“商品规格与定制项”拆成规格维度与具体选项两张表 |
| `ProductRecipe` | `recipe` | 商品与原料的用量关系 |
| `Inventory` | `inventory` | 每种原料的当前库存 |
| `CustomerOrder` | `orders` | 订单主表（`order` 是保留字，第二周定稿用 `orders`） |
| `OrderItem` | `order_item` | 订单明细 |
| `Replenishment` | `restock_request` + `restock_record` | 补货申请与补货入库记录分开记 |
| `InventoryTransaction` | `inventory_log` | 库存变动流水 |

另按第二周定稿补建 3 张经营流程补充表：`product_spec_price`（商品规格定价）、`material_batch`（原料批次）、`loss_record`（损耗报损台账）。

## 2. 业务表清单（12 张）

| 表名 | 说明 | 主键 | 候选码/复合候选码 |
| --- | --- | --- | --- |
| `spec` | 商品规格维度（杯型/温度/甜度/加料） | `spec_id` | `spec_name` |
| `option` | 规格下的具体选项及默认加价 | `option_id` | `(spec_id, option_name)` |
| `product_spec_price` | 商品在某选项上的加价（覆盖默认值） | `price_id` | `(product_id, option_id)` |
| `recipe` | 商品配方（单杯中杯用量） | `recipe_id` | `(product_id, material_id)` |
| `inventory` | 每种原料当前库存 | `material_id` | — |
| `orders` | 订单主表（到店/外卖、支付、时间线、退款） | `order_id` | `order_no` |
| `order_item` | 订单明细（含单价快照与定制信息） | `order_item_id` | — |
| `restock_request` | 补货申请 | `request_id` | — |
| `restock_record` | 补货入库记录 | `record_id` | — |
| `material_batch` | 原料批次与效期 | `batch_id` | `batch_no` |
| `inventory_log` | 库存变动流水 | `log_id` | — |
| `loss_record` | 损耗报损台账 | `loss_id` | — |

字段定义、域、码均按 `week2-relational-schema.md` 第 2 节，不再重复列出。

## 3. 关键规则实现

### 3.1 到店/外卖订单联动规则（分工关键规则）

```sql
ALTER TABLE dbo.orders ADD CONSTRAINT CHK_orders_order_type_platform CHECK
    ((order_type = N'STORE' AND platform_id IS NULL)
      OR (order_type = N'DELIVERY' AND platform_id IS NOT NULL));
```

- 到店订单：`order_type = 'STORE'`，`platform_id` 必须为空；
- 外卖订单：`order_type = 'DELIVERY'`，`platform_id` 必须非空（引用 `delivery_platform`）。

### 3.2 其他业务约束

| 约束 | 规则 |
| --- | --- |
| `CHK_orders_pickup_no_store_only` | 取餐号只用于到店订单 |
| `CHK_orders_delivery_fields_delivery_only` | 平台订单号、配送状态只用于外卖订单 |
| `CHK_inventory_log_type_quantity_direction` | 入库/恢复为正、出库/预扣/报损为负、盘点调整可正可负 |
| `CHK_inventory_quantity_nonneg` 等（在 03 中） | 库存不能小于 0、订单金额 ≥ 0、数量 > 0、单价 ≥ 0 |

### 3.3 可空候选码用过滤唯一索引

SQL Server 的 `UNIQUE` 约束最多只允许一行 `NULL`，而外卖订单的 `pickup_no`、到店订单的 `platform_order_no` 都是“多行为空”，因此用 `WHERE ... IS NOT NULL` 的过滤唯一索引实现“非空值唯一”。

## 4. 外键清单（25 个，全部在 04 脚本中）

| 外键 | 子表.字段 | 引用 |
| --- | --- | --- |
| FK_option_spec | option.spec_id | spec(spec_id) |
| FK_product_spec_price_product / _option | product_spec_price.product_id / option_id | product / option |
| FK_recipe_product / _material | recipe.product_id / material_id | product / material |
| FK_inventory_material | inventory.material_id | material(material_id) |
| FK_material_batch_material | material_batch.material_id | material(material_id) |
| FK_inventory_log_inventory / _batch / _employee / _orders | inventory_log.material_id / batch_id / employee_id / order_id | inventory / material_batch / employee / orders |
| FK_loss_record_material / _batch / _handler / _approver | loss_record 四个外码 | material / material_batch / employee / employee |
| FK_orders_member / _platform | orders.member_id / platform_id | member / delivery_platform |
| FK_order_item_orders / _product | order_item.order_id / product_id | orders / product |
| FK_restock_request_material / _applicant / _reviewer | restock_request 三个外码 | material / employee / employee |
| FK_restock_record_request / _material / _operator | restock_record 三个外码 | restock_request / material / employee |

## 5. 与组员 C 的接口约定（请 C 照此填数据）

1. **订单来源映射**：第二周样例中的“到店/自提”一律填 `order_type = 'STORE'`，“外卖”填 `'DELIVERY'`；原 `platform` 文本字段改为 `platform_id`：美团外卖 = 1，饿了么 = 2（组员 A 的 02 脚本插入顺序，用名称查 `delivery_platform` 更稳）。
2. **会员数据缺口**：组员 A 只插了张三（1）、李四（2）；第二周样例订单还用到了王五、赵六，需要 C 在 `05_insert_business_data.sql` 里补插这两名会员（`member` 表归 A 维护，补充行不算冲突）。
3. **订单明细金额**：`order_item.unit_price` 填含加价的快照价，订单 `amount` = 各明细 `quantity × unit_price` 之和（第二周样例已按此自洽）。
4. **库存流水**：`inventory_log.quantity` 符号必须符合 `CHK_inventory_log_type_quantity_direction`（入库/恢复正、出库/预扣/报损负）；`material_id` 引用 `inventory`，请先插 `inventory` 再插 `inventory_log`。
5. **取消订单**：付款失败直接取消的订单 `payment_method`/`pay_time` 留空；付款后取消的填 `cancel_reason`/`cancel_time`/`refund_amount`。
6. **执行环境注意**：SSMS 中执行无任何限制（`QUOTED_IDENTIFIER` 默认开启）。若用 sqlcmd 执行 04 或任何向 `orders` 插入数据的脚本，需要在脚本开头加 `SET QUOTED_IDENTIFIER ON;`（`orders` 上有过滤唯一索引，SSMS 之外的客户端默认选项可能不满足要求）。

## 6. 验证步骤与截图清单（组员 B 自留）

在 SSMS 22 中连接 `.\SQLEXPRESS`（Windows 身份验证，勾选“信任服务器证书”），按顺序执行 `01 → 02 → 03 → 04`，然后依次截图：

| # | 截图内容 | 执行语句（要点） |
| --- | --- | --- |
| 1 | 03 执行成功、12 张业务表存在 | `SELECT name FROM sys.tables WHERE schema_id = SCHEMA_ID('dbo') ORDER BY name;` |
| 2 | 04 执行成功、25 个外键已创建 | `SELECT fk.name AS 外键名, tp.name AS 子表, ref.name AS 被引用表 FROM sys.foreign_keys fk JOIN sys.tables tp ON tp.object_id = fk.parent_object_id JOIN sys.tables ref ON ref.object_id = fk.referenced_object_id WHERE tp.schema_id = SCHEMA_ID('dbo') ORDER BY tp.name;` |
| 3 | 业务 CHECK 约束已创建 | `SELECT cc.name AS 约束名, t.name AS 表名, cc.definition AS 定义 FROM sys.check_constraints cc JOIN sys.tables t ON t.object_id = cc.parent_object_id WHERE t.schema_id = SCHEMA_ID('dbo') ORDER BY t.name, cc.name;` |
| 4 | 到店订单带 platform_id 被拒绝（演示会失败，属预期） | `INSERT INTO dbo.orders (order_no, order_type, platform_id, amount) VALUES ('TEST001', N'STORE', 1, 10.00);` |
| 5 | 外卖订单无 platform_id 被拒绝（演示会失败，属预期） | `INSERT INTO dbo.orders (order_no, order_type, platform_id, amount) VALUES ('TEST002', N'DELIVERY', NULL, 10.00);` |
| 6 | 明细引用不存在的订单被外键拒绝（演示会失败，属预期） | `INSERT INTO dbo.order_item (order_id, product_id, quantity, unit_price) VALUES (9999, 1, 1, 32.00);` |
| 7 | 库存插负数被 CHECK 拒绝（演示会失败，属预期） | `INSERT INTO dbo.inventory (material_id, quantity, safety_stock) VALUES (1, -1.00, 0.00);` |
| 8 | 合法组合可插入（事务内演示后回滚，不留数据） | `BEGIN TRANSACTION; INSERT INTO dbo.orders (order_no, order_type, platform_id, amount) VALUES ('TEST003', N'DELIVERY', 1, 10.00); SELECT * FROM dbo.orders WHERE order_no = 'TEST003'; ROLLBACK TRANSACTION;` |

> 演示语句 4–7 都会报错，属预期行为，正好作为“约束生效”的截图证据；演示 8 用事务回滚，不会污染数据。

## 7. AI 使用记录（提交用）

| 环节 | AI 工具 | 用途 |
| --- | --- | --- |
| 建表/约束脚本初稿 | Claude Code | 根据第二周关系模式生成 03/04 脚本初稿 |
| 本地联调验证 | Claude Code + sqlcmd | 在 SQLEXPRESS 上执行 01–04 全链路，核对表、外键、CHECK 与约束演示 |
| 模块说明整理 | Claude Code | 整理分工对应、接口约定与截图清单 |
| 脚本人工复核 | — | 本人逐条核对字段、域与约束命名 |

（以上为模板，按实际情况修改后随最终提交一并上交。）
