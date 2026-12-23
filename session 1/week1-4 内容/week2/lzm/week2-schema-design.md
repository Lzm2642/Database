# 第二周任务：关系模式与数据库结构设计

## 1. 任务目标

根据第一周确定的“模拟喜茶单门店经营管理系统”业务范围，把业务对象转换为关系模式，明确每个关系的属性、域、主码、候选码和外码，并准备后续建表所需的样例数据。

本周只完成逻辑结构设计，不执行 SQL 建库和建表。第三周再将本文件中的设计转换为 SQL Server 的 DDL 和数据修改脚本。

## 2. 设计原则

1. 一个关系表示一种相对独立的业务对象或业务记录。
2. 每张表使用稳定、无业务含义的编号作为主码，避免商品改名或手机号更换造成关联问题。
3. 订单和订单明细分开：订单保存一次交易的总体信息，订单明细保存订单中的每个商品。
4. 库存和库存变动分开：库存保存当前状态，库存变动保存历史记录。
5. 订单明细保存下单时的 `unit_price`，避免商品以后调价导致历史订单金额改变。
6. 外卖平台只保存门店需要的订单同步信息，不设计平台内部用户、骑手和地图数据。
7. 通过外码表达实体之间的联系，通过候选码和检查规则减少重复和非法数据。

## 3. 关系模式总览

| 编号 | 关系名 | 说明 |
|---|---|---|
| R1 | `ProductCategory` | 商品分类 |
| R2 | `Product` | 商品 |
| R3 | `ProductOption` | 商品可选规格或定制项 |
| R4 | `Material` | 原材料 |
| R5 | `ProductRecipe` | 商品与原材料的配方关系 |
| R6 | `Inventory` | 某种原材料的当前库存 |
| R7 | `Member` | 会员 |
| R8 | `Employee` | 员工 |
| R9 | `DeliveryPlatform` | 外卖平台 |
| R10 | `CustomerOrder` | 订单主表 |
| R11 | `OrderItem` | 订单明细 |
| R12 | `Replenishment` | 补货申请与入库记录 |
| R13 | `InventoryTransaction` | 库存变动记录 |

## 4. 关系模式与属性定义

### 4.1 `ProductCategory` 商品分类

关系模式：

```text
ProductCategory(category_id, category_name, description, is_active)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `category_id` | 分类编号 | 正整数 | 主码 |
| `category_name` | 分类名称 | 最多 50 个字符 | 非空，候选码 |
| `description` | 分类说明 | 最多 200 个字符 | 可空 |
| `is_active` | 是否启用 | 0 或 1 | 非空，默认 1 |

候选码：`category_id`、`category_name`。业务上不允许两个分类使用相同名称。

### 4.2 `Product` 商品

关系模式：

```text
Product(product_id, category_id, product_name, description, base_price, sale_status, created_at)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `product_id` | 商品编号 | 正整数 | 主码 |
| `category_id` | 所属分类编号 | 正整数 | 外码，引用 `ProductCategory.category_id` |
| `product_name` | 商品名称 | 最多 100 个字符 | 非空 |
| `description` | 商品描述 | 最多 500 个字符 | 可空 |
| `base_price` | 基础售价 | 精确小数，0.00 至 9999.99 | 非空，不小于 0 |
| `sale_status` | 销售状态 | `ON_SALE`、`OFF_SALE` | 非空 |
| `created_at` | 创建时间 | 日期时间 | 非空 |

候选码：`product_id`、`(product_name, category_id)`。同一分类下商品名称不能重复。

### 4.3 `ProductOption` 商品规格与定制项

关系模式：

```text
ProductOption(option_id, product_id, option_type, option_value, extra_price, is_active)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `option_id` | 选项编号 | 正整数 | 主码 |
| `product_id` | 商品编号 | 正整数 | 外码，引用 `Product.product_id` |
| `option_type` | 选项类型 | `SIZE`、`TEMPERATURE`、`SWEETNESS`、`TOPPING` | 非空 |
| `option_value` | 选项值 | 最多 50 个字符 | 非空 |
| `extra_price` | 加价 | 精确小数 | 非空，不小于 0 |
| `is_active` | 是否启用 | 0 或 1 | 非空，默认 1 |

候选码：`option_id`、`(product_id, option_type, option_value)`。

### 4.4 `Material` 原材料

关系模式：

```text
Material(material_id, material_name, unit, unit_cost, shelf_life_days, is_active)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `material_id` | 原材料编号 | 正整数 | 主码 |
| `material_name` | 原材料名称 | 最多 100 个字符 | 非空，候选码 |
| `unit` | 计量单位 | `ML`、`G`、`PCS` 等 | 非空 |
| `unit_cost` | 单位成本 | 精确小数 | 非空，不小于 0 |
| `shelf_life_days` | 保质期天数 | 正整数 | 非空，大于 0 |
| `is_active` | 是否启用 | 0 或 1 | 非空，默认 1 |

候选码：`material_id`、`material_name`。

### 4.5 `ProductRecipe` 商品配方

关系模式：

```text
ProductRecipe(product_id, material_id, quantity_required)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `product_id` | 商品编号 | 正整数 | 主码组成部分、外码 |
| `material_id` | 原材料编号 | 正整数 | 主码组成部分、外码 |
| `quantity_required` | 每份商品所需用量 | 正小数 | 非空，大于 0 |

主码：`(product_id, material_id)`。外码分别引用 `Product` 和 `Material`。

### 4.6 `Inventory` 当前库存

关系模式：

```text
Inventory(material_id, current_quantity, safety_quantity, storage_location, updated_at)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `material_id` | 原材料编号 | 正整数 | 主码、外码 |
| `current_quantity` | 当前库存量 | 非负小数 | 非空，不小于 0 |
| `safety_quantity` | 安全库存量 | 非负小数 | 非空，不小于 0 |
| `storage_location` | 存放位置 | 最多 100 个字符 | 可空 |
| `updated_at` | 最近更新时间 | 日期时间 | 非空 |

一项原材料在本系统中只有一条当前库存记录，因此 `material_id` 同时是主码和外码。

### 4.7 `Member` 会员

关系模式：

```text
Member(member_id, member_name, phone, points, registered_at, member_status)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `member_id` | 会员编号 | 正整数 | 主码 |
| `member_name` | 会员姓名 | 最多 50 个字符 | 可空 |
| `phone` | 手机号 | 11 位字符串 | 非空，候选码 |
| `points` | 当前积分 | 非负整数 | 非空，默认 0 |
| `registered_at` | 注册时间 | 日期时间 | 非空 |
| `member_status` | 会员状态 | `ACTIVE`、`INACTIVE` | 非空 |

候选码：`member_id`、`phone`。本项目使用虚构手机号。

### 4.8 `Employee` 员工

关系模式：

```text
Employee(employee_id, employee_name, role_code, phone, account_status, hired_at)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `employee_id` | 员工编号 | 正整数 | 主码 |
| `employee_name` | 员工姓名 | 最多 50 个字符 | 非空 |
| `role_code` | 岗位代码 | `MANAGER`、`CLERK`、`STOCKKEEPER` | 非空 |
| `phone` | 联系电话 | 最多 20 个字符 | 可空 |
| `account_status` | 账号状态 | `ACTIVE`、`DISABLED` | 非空 |
| `hired_at` | 入职时间 | 日期 | 非空 |

候选码：`employee_id`。同名员工可以存在，因此姓名不是候选码。

### 4.9 `DeliveryPlatform` 外卖平台

关系模式：

```text
DeliveryPlatform(platform_id, platform_name, contact_info, platform_status)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `platform_id` | 平台编号 | 正整数 | 主码 |
| `platform_name` | 平台名称 | 最多 50 个字符 | 非空，候选码 |
| `contact_info` | 对接信息说明 | 最多 200 个字符 | 可空 |
| `platform_status` | 平台状态 | `ACTIVE`、`INACTIVE` | 非空 |

候选码：`platform_id`、`platform_name`。

### 4.10 `CustomerOrder` 订单主表

关系模式：

```text
CustomerOrder(order_id, order_no, member_id, employee_id, platform_id, order_type, order_status, payment_status, total_amount, ordered_at, completed_at)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `order_id` | 内部订单编号 | 正整数 | 主码 |
| `order_no` | 对外显示订单号 | 字符串 | 非空，候选码 |
| `member_id` | 会员编号 | 正整数 | 外码，可空，引用 `Member.member_id` |
| `employee_id` | 处理员工编号 | 正整数 | 外码，可空，引用 `Employee.employee_id` |
| `platform_id` | 外卖平台编号 | 正整数 | 外码，可空，引用 `DeliveryPlatform.platform_id` |
| `order_type` | 订单方式 | `STORE`、`DELIVERY` | 非空 |
| `order_status` | 订单状态 | `UNPAID`、`QUEUED`、`PREPARING`、`READY`、`DELIVERING`、`COMPLETED`、`CANCELLED` | 非空 |
| `payment_status` | 付款状态 | `UNPAID`、`PAID`、`REFUNDED` | 非空 |
| `total_amount` | 订单总金额 | 精确小数 | 非空，不小于 0 |
| `ordered_at` | 下单时间 | 日期时间 | 非空 |
| `completed_at` | 完成时间 | 日期时间 | 可空 |

候选码：`order_id`、`order_no`。

业务约束：

- `order_type = STORE` 时，`platform_id` 必须为空。
- `order_type = DELIVERY` 时，`platform_id` 必须非空。
- 订单完成时 `payment_status` 必须为 `PAID`。
- `completed_at` 只在订单完成时填写。

### 4.11 `OrderItem` 订单明细

关系模式：

```text
OrderItem(order_id, line_no, product_id, quantity, unit_price, option_note)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `order_id` | 订单编号 | 正整数 | 主码组成部分、外码 |
| `line_no` | 明细行号 | 正整数 | 主码组成部分 |
| `product_id` | 商品编号 | 正整数 | 外码，引用 `Product.product_id` |
| `quantity` | 购买数量 | 正整数 | 非空，大于 0 |
| `unit_price` | 下单时商品单价 | 精确小数 | 非空，不小于 0 |
| `option_note` | 定制内容快照 | 最多 500 个字符 | 可空 |

主码：`(order_id, line_no)`。外码：`order_id` 引用 `CustomerOrder.order_id`，`product_id` 引用 `Product.product_id`。

### 4.12 `Replenishment` 补货申请与入库记录

关系模式：

```text
Replenishment(replenishment_id, material_id, requested_quantity, approved_quantity, request_employee_id, approve_employee_id, replenishment_status, requested_at, received_at)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `replenishment_id` | 补货编号 | 正整数 | 主码 |
| `material_id` | 原材料编号 | 正整数 | 外码，引用 `Material.material_id` |
| `requested_quantity` | 申请数量 | 正小数 | 非空，大于 0 |
| `approved_quantity` | 审核数量 | 非负小数 | 可空，不小于 0 |
| `request_employee_id` | 申请员工 | 正整数 | 外码，引用 `Employee.employee_id` |
| `approve_employee_id` | 审核员工 | 正整数 | 外码，可空，引用 `Employee.employee_id` |
| `replenishment_status` | 补货状态 | `REQUESTED`、`APPROVED`、`RECEIVED`、`REJECTED` | 非空 |
| `requested_at` | 申请时间 | 日期时间 | 非空 |
| `received_at` | 入库时间 | 日期时间 | 可空 |

候选码：`replenishment_id`。业务规则是审核员工应为店长，实际权限在后续角色设计中实现。

### 4.13 `InventoryTransaction` 库存变动记录

关系模式：

```text
InventoryTransaction(transaction_id, material_id, employee_id, transaction_type, quantity_change, source_type, source_id, occurred_at, remark)
```

| 属性 | 含义 | 域 | 约束 |
|---|---|---|---|
| `transaction_id` | 变动编号 | 正整数 | 主码 |
| `material_id` | 原材料编号 | 正整数 | 外码，引用 `Material.material_id` |
| `employee_id` | 操作员工 | 正整数 | 外码，引用 `Employee.employee_id` |
| `transaction_type` | 变动类型 | `IN`、`OUT`、`ADJUST`、`RETURN` | 非空 |
| `quantity_change` | 变动数量 | 正小数 | 非空，大于 0 |
| `source_type` | 业务来源 | `ORDER`、`REPLENISHMENT`、`STOCKTAKE` | 非空 |
| `source_id` | 来源记录编号 | 正整数 | 非空 |
| `occurred_at` | 发生时间 | 日期时间 | 非空 |
| `remark` | 备注 | 最多 200 个字符 | 可空 |

候选码：`transaction_id`。一条库存变动记录使用独立编号，避免同一业务来源产生多条记录时发生冲突。

## 5. 主码、候选码和外码汇总

### 5.1 主码汇总

| 关系 | 主码 |
|---|---|
| `ProductCategory` | `category_id` |
| `Product` | `product_id` |
| `ProductOption` | `option_id` |
| `Material` | `material_id` |
| `ProductRecipe` | `(product_id, material_id)` |
| `Inventory` | `material_id` |
| `Member` | `member_id` |
| `Employee` | `employee_id` |
| `DeliveryPlatform` | `platform_id` |
| `CustomerOrder` | `order_id` |
| `OrderItem` | `(order_id, line_no)` |
| `Replenishment` | `replenishment_id` |
| `InventoryTransaction` | `transaction_id` |

### 5.2 外码关系汇总

| 子表字段 | 被引用表字段 | 业务含义 |
|---|---|---|
| `Product.category_id` | `ProductCategory.category_id` | 商品属于一个分类 |
| `ProductOption.product_id` | `Product.product_id` | 定制项属于一个商品 |
| `ProductRecipe.product_id` | `Product.product_id` | 配方对应商品 |
| `ProductRecipe.material_id` | `Material.material_id` | 配方使用原材料 |
| `Inventory.material_id` | `Material.material_id` | 库存对应原材料 |
| `CustomerOrder.member_id` | `Member.member_id` | 订单可属于会员 |
| `CustomerOrder.employee_id` | `Employee.employee_id` | 记录处理员工 |
| `CustomerOrder.platform_id` | `DeliveryPlatform.platform_id` | 外卖订单来源 |
| `OrderItem.order_id` | `CustomerOrder.order_id` | 明细属于订单 |
| `OrderItem.product_id` | `Product.product_id` | 明细对应商品 |
| `Replenishment.material_id` | `Material.material_id` | 补货对象 |
| `Replenishment.request_employee_id` | `Employee.employee_id` | 补货申请人 |
| `Replenishment.approve_employee_id` | `Employee.employee_id` | 补货审核人 |
| `InventoryTransaction.material_id` | `Material.material_id` | 发生变动的原材料 |
| `InventoryTransaction.employee_id` | `Employee.employee_id` | 库存操作人 |

## 6. 关系之间的联系与基数

```text
ProductCategory 1 ─── N Product
Product 1 ─── N ProductOption
Product N ─── N Material（通过 ProductRecipe）
Material 1 ─── 1 Inventory
Member 1 ─── N CustomerOrder
DeliveryPlatform 1 ─── N CustomerOrder
CustomerOrder 1 ─── N OrderItem
Product 1 ─── N OrderItem
Material 1 ─── N Replenishment
Material 1 ─── N InventoryTransaction
Employee 1 ─── N CustomerOrder
Employee 1 ─── N Replenishment
Employee 1 ─── N InventoryTransaction
```

说明：

- 一个订单至少有一条订单明细，因此 `CustomerOrder` 与 `OrderItem` 是 1 对多关系。
- 一个商品可以使用多种原材料，一种原材料也可用于多种商品，因此商品与原材料是多对多关系，需要 `ProductRecipe` 拆解。
- 一个门店原材料只有一条当前库存记录，但可以有多条历史库存变动记录。

## 7. 样例元组

以下数据为教学虚构数据，仅用于说明每个关系中的元组格式。

### 7.1 商品与分类

| `ProductCategory` | `category_name` | `description` | `is_active` |
|---:|---|---|---:|
| 1 | 鲜果茶 | 含水果和茶底的饮品 | 1 |
| 2 | 纯茶 | 以茶底为主的饮品 | 1 |

| `product_id` | `category_id` | `product_name` | `base_price` | `sale_status` |
|---:|---:|---|---:|---|
| 101 | 1 | 芝芝莓莓 | 19.00 | ON_SALE |
| 102 | 1 | 多肉葡萄 | 21.00 | ON_SALE |
| 201 | 2 | 茉莉初雪 | 12.00 | ON_SALE |

### 7.2 原材料、配方和库存

| `material_id` | `material_name` | `unit` | `unit_cost` | `shelf_life_days` |
|---:|---|---|---:|---:|
| 301 | 茶底 | ML | 0.02 | 1 |
| 302 | 草莓果肉 | G | 0.08 | 3 |
| 303 | 葡萄果肉 | G | 0.07 | 3 |
| 304 | 奶盖 | G | 0.05 | 2 |

| `product_id` | `material_id` | `quantity_required` |
|---:|---:|---:|
| 101 | 301 | 300.00 |
| 101 | 302 | 80.00 |
| 101 | 304 | 50.00 |
| 102 | 301 | 300.00 |
| 102 | 303 | 100.00 |

| `material_id` | `current_quantity` | `safety_quantity` | `storage_location` |
|---:|---:|---:|---|
| 301 | 12000.00 | 3000.00 | 冷藏一区 |
| 302 | 2400.00 | 500.00 | 冷藏二区 |
| 303 | 1800.00 | 500.00 | 冷藏二区 |

### 7.3 会员、员工与平台

| `member_id` | `member_name` | `phone` | `points` | `member_status` |
|---:|---|---|---:|---|
| 4001 | 张三 | 13800000001 | 120 | ACTIVE |
| 4002 | 李四 | 13800000002 | 40 | ACTIVE |

| `employee_id` | `employee_name` | `role_code` | `account_status` |
|---:|---|---|---|
| 5001 | 王店长 | MANAGER | ACTIVE |
| 5002 | 赵店员 | CLERK | ACTIVE |
| 5003 | 孙库管 | STOCKKEEPER | ACTIVE |

| `platform_id` | `platform_name` | `platform_status` |
|---:|---|---|
| 6001 | 外卖平台A | ACTIVE |
| 6002 | 外卖平台B | ACTIVE |

### 7.4 订单和订单明细

| `order_id` | `order_no` | `member_id` | `employee_id` | `platform_id` | `order_type` | `order_status` | `payment_status` | `total_amount` |
|---:|---|---:|---:|---:|---|---|---|---:|
| 7001 | HT202609210001 | 4001 | 5002 | NULL | STORE | COMPLETED | PAID | 19.00 |
| 7002 | HT202609210002 | NULL | 5002 | 6001 | DELIVERY | DELIVERING | PAID | 33.00 |

| `order_id` | `line_no` | `product_id` | `quantity` | `unit_price` | `option_note` |
|---:|---:|---:|---:|---:|---|
| 7001 | 1 | 101 | 1 | 19.00 | 大杯；少冰；三分糖 |
| 7002 | 1 | 101 | 1 | 19.00 | 大杯；正常冰；五分糖 |
| 7002 | 2 | 201 | 1 | 12.00 | 中杯；少冰；无糖 |

## 8. 设计检查结果

### 8.1 主码检查

- 每张表均有主码。
- `ProductRecipe` 和 `OrderItem` 使用复合主码，能够区分同一商品的不同配方材料和同一订单的多条明细。
- `Inventory` 使用 `material_id` 作为主码，保证一种原材料只有一条当前库存记录。

### 8.2 外码检查

- 商品分类、商品、原材料、订单、员工和外卖平台之间的引用关系已明确。
- 订单明细不能引用不存在的订单或商品。
- 库存、配方、补货和库存变动不能引用不存在的原材料。

### 8.3 域和业务规则检查

- 金额和数量不能为负数。
- 购买数量和配方用量必须大于 0。
- 商品、分类、原材料、会员手机号和平台名称具有唯一性要求。
- 到店订单不关联外卖平台，外卖订单必须关联外卖平台。
- 订单完成必须已付款。

### 8.4 第一范式与重复数据检查

- 每个字段保存一个不可再分的值；商品定制内容在第一阶段以订单明细快照保存。
- 订单中的多个商品不放在同一行，而是拆分为多条 `OrderItem`。
- 商品信息不重复存储在订单主表中，订单明细只保存商品编号和下单时价格。
- 商品与原材料的多对多关系通过 `ProductRecipe` 拆分。

## 9. 第二周完成结果

本周完成了以下成果：

- [x] 根据第一周业务对象建立关系清单
- [x] 定义各关系的属性和数据域
- [x] 标注每张表的主码
- [x] 标注候选码和唯一性要求
- [x] 标注表之间的外码关系
- [x] 说明实体联系和基数
- [x] 编写虚构样例元组
- [x] 检查订单、库存和外卖分支的数据一致性
- [ ] 第三周再编写 SQL Server 建库建表脚本

## 10. 后续第三周实施顺序

1. 创建数据库 `HeyTeaStoreDB`。
2. 按外码依赖顺序创建表：分类、商品、原材料、会员、员工、平台、规格、配方、库存、订单、订单明细、补货和库存变动。
3. 添加 `PRIMARY KEY`、`FOREIGN KEY`、`UNIQUE`、`CHECK` 和 `DEFAULT` 约束。
4. 按主表到从表的顺序插入样例数据。
5. 验证到店订单和外卖订单都能正确保存。
6. 验证不存在的商品、负库存、错误订单平台和无效外码会被拒绝。
