# 数据库实验第二周实验报告

## 一、实验名称

模拟喜茶门店经营管理系统的关系模式设计。

## 二、实验目的

本周实验的目标是将第一周确定的门店经营业务转换为关系数据库模式，完成以下工作：

1. 识别系统中的主要业务对象。
2. 将业务对象转换为关系。
3. 为每个关系定义属性和属性域。
4. 确定主码、候选码和外码。
5. 分析实体之间的联系和基数。
6. 准备后续 SQL Server 建库和建表所需的样例数据。
7. 检查设计是否能够支持到店订单、外卖订单、库存和补货业务。

本周只进行逻辑结构设计，不执行 SQL 建库、建表和数据修改。SQL 实现安排在第三周完成。

## 三、实验环境与项目范围

### 3.1 实验环境

- 数据库管理工具：SQL Server Management Studio（SSMS）
- 数据库系统：SQL Server Express
- 设计文件：`week2-schema-design.md`
- 项目场景：单个模拟喜茶门店

### 3.2 项目范围

系统管理以下业务：

- 商品和商品分类
- 商品规格及定制选项
- 原材料和商品配方
- 当前库存和库存变动
- 会员和积分
- 员工及岗位
- 到店订单和外卖订单
- 订单明细
- 补货申请和入库记录
- 外卖平台订单来源

系统暂不管理外卖平台内部用户、骑手定位、支付密码、监控视频和真实喜茶经营数据。

## 四、设计过程

### 4.1 从业务对象提取关系

根据第一周业务流程，提取出 13 个关系：

| 编号 | 关系 | 设计目的 |
|---|---|---|
| R1 | `ProductCategory` | 保存商品分类 |
| R2 | `Product` | 保存商品基本信息和售价 |
| R3 | `ProductOption` | 保存规格、温度、甜度和加料等选项 |
| R4 | `Material` | 保存原材料信息 |
| R5 | `ProductRecipe` | 表示商品和原材料之间的配方关系 |
| R6 | `Inventory` | 保存原材料当前库存 |
| R7 | `Member` | 保存会员和积分 |
| R8 | `Employee` | 保存店长、店员和库管员 |
| R9 | `DeliveryPlatform` | 保存外卖平台基本信息 |
| R10 | `CustomerOrder` | 保存订单总体信息 |
| R11 | `OrderItem` | 保存订单中的商品明细 |
| R12 | `Replenishment` | 保存补货申请、审核和入库状态 |
| R13 | `InventoryTransaction` | 保存库存入库、出库和盘点记录 |

### 4.2 为什么订单要拆成两张表

订单和订单明细承担不同职责：

- `CustomerOrder` 保存订单编号、订单方式、订单状态、付款状态、总金额和时间。
- `OrderItem` 保存订单中的具体商品、数量、下单时单价和定制信息。

例如，一个订单可能同时包含芝芝莓莓和茉莉初雪。如果把多个商品放在订单表的多个字段中，就会产生重复列，也无法方便地表示任意数量的商品。因此将订单拆分为主表和明细表，形成一对多关系。

### 4.3 为什么商品和原材料要增加配方表

一个商品可能使用多种原材料，一种原材料也可能被多个商品使用，这是多对多关系。例如：

- 芝芝莓莓使用茶底、草莓果肉和奶盖。
- 茶底也可能被多种饮品共同使用。

关系数据库中不能直接把多个原材料放在一个字段中，因此增加 `ProductRecipe`，用 `(product_id, material_id)` 作为复合主码，并保存每份商品所需的原材料用量。

### 4.4 为什么当前库存和库存变动要分开

`Inventory` 只保存当前库存状态，便于快速判断库存是否低于安全库存；`InventoryTransaction` 保存每一次入库、出库、盘点或退货，便于追踪库存变化原因。

如果只保存当前数量，就无法解释库存为什么变化；如果每次查询都从历史记录计算当前库存，查询也会比较复杂。因此两者分开设计。

### 4.5 为什么订单明细要保存下单时单价

商品价格可能会调整。如果订单明细只引用商品当前价格，历史订单在商品调价后会显示错误金额。因此 `OrderItem.unit_price` 保存下单时的价格快照，保证历史订单金额稳定。

## 五、属性和域设计结果

### 5.1 编号属性

各业务对象使用正整数编号，例如：

- `product_id`：商品编号
- `material_id`：原材料编号
- `order_id`：内部订单编号
- `member_id`：会员编号

编号作为主码，不直接包含商品名称或手机号等业务信息。这样可以避免业务名称修改时影响表之间的联系。

### 5.2 金额属性

价格、成本和订单金额使用精确小数，而不是浮点数：

```text
DECIMAL(10, 2)
```

这样可以避免浮点计算误差。金额域要求不小于 0。

### 5.3 数量属性

库存量、配方用量、补货数量和购买数量不能为负数；购买数量和配方用量必须大于 0。

### 5.4 状态属性

状态字段使用有限取值集合，例如：

- 商品状态：`ON_SALE`、`OFF_SALE`
- 订单方式：`STORE`、`DELIVERY`
- 订单状态：`UNPAID`、`QUEUED`、`PREPARING`、`READY`、`DELIVERING`、`COMPLETED`、`CANCELLED`
- 付款状态：`UNPAID`、`PAID`、`REFUNDED`

第三周建表时将这些域转换为 SQL Server 的 `CHECK` 约束。

## 六、主码和候选码设计结果

### 6.1 主码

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

### 6.2 候选码

候选码是能够唯一标识元组的最小属性组。例如：

- `ProductCategory`：`category_id`、`category_name`
- `Product`：`product_id`、`(product_name, category_id)`
- `ProductOption`：`option_id`、`(product_id, option_type, option_value)`
- `Material`：`material_id`、`material_name`
- `Member`：`member_id`、`phone`
- `DeliveryPlatform`：`platform_id`、`platform_name`
- `CustomerOrder`：`order_id`、`order_no`

第三周需要将非主码候选码转换为 `UNIQUE` 约束。

## 七、外码和实体联系设计结果

### 7.1 外码关系

| 子表字段 | 引用字段 | 说明 |
|---|---|---|
| `Product.category_id` | `ProductCategory.category_id` | 商品属于商品分类 |
| `ProductOption.product_id` | `Product.product_id` | 规格属于商品 |
| `ProductRecipe.product_id` | `Product.product_id` | 配方对应商品 |
| `ProductRecipe.material_id` | `Material.material_id` | 配方使用原材料 |
| `Inventory.material_id` | `Material.material_id` | 当前库存对应原材料 |
| `CustomerOrder.member_id` | `Member.member_id` | 订单可以属于会员 |
| `CustomerOrder.employee_id` | `Employee.employee_id` | 记录处理员工 |
| `CustomerOrder.platform_id` | `DeliveryPlatform.platform_id` | 记录外卖订单来源 |
| `OrderItem.order_id` | `CustomerOrder.order_id` | 明细属于订单 |
| `OrderItem.product_id` | `Product.product_id` | 明细对应商品 |
| `Replenishment.material_id` | `Material.material_id` | 补货对应原材料 |
| `Replenishment.request_employee_id` | `Employee.employee_id` | 记录申请人 |
| `Replenishment.approve_employee_id` | `Employee.employee_id` | 记录审核人 |
| `InventoryTransaction.material_id` | `Material.material_id` | 记录发生变化的原材料 |
| `InventoryTransaction.employee_id` | `Employee.employee_id` | 记录库存操作人 |

### 7.2 主要联系基数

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

## 八、到店和外卖订单的结构处理

订单方式由 `CustomerOrder.order_type` 表示：

```text
STORE       到店订单
DELIVERY    外卖订单
```

对应业务规则：

```text
order_type = STORE 时，platform_id 必须为空
order_type = DELIVERY 时，platform_id 必须非空
```

示例：

| order_id | order_type | platform_id | 解释 |
|---:|---|---:|---|
| 7001 | STORE | NULL | 顾客到店下单，不经过外卖平台 |
| 7002 | DELIVERY | 6001 | 顾客通过外卖平台下单 |

这样不需要把到店订单和外卖订单拆成两张结构重复的表，同时保留了两种业务方式的差异。

## 九、样例元组和验证结果

### 9.1 商品与分类

样例数据包括：

- `ProductCategory`：鲜果茶、纯茶。
- `Product`：芝芝莓莓、多肉葡萄、茉莉初雪。

验证结果：每个商品都有有效的 `category_id`，商品分类引用关系成立。

### 9.2 原材料、配方和库存

样例数据包括：

- 原材料：茶底、草莓果肉、葡萄果肉、奶盖。
- 配方：商品与原材料的对应关系及每份用量。
- 库存：茶底、草莓果肉、葡萄果肉的当前库存和安全库存。

验证结果：配方中的商品和原材料均能在对应主表中找到，库存中的原材料也有对应的 `Material` 记录。

### 9.3 会员、员工和外卖平台

样例数据包括：

- 会员：张三、李四。
- 员工：王店长、赵店员、孙库管。
- 外卖平台：外卖平台A、外卖平台B。

验证结果：员工岗位代码能够区分店长、店员和库管员，会员手机号和平台名称可作为唯一标识。

### 9.4 订单和订单明细

示例订单：

- `7001`：到店订单，会员张三购买芝芝莓莓。
- `7002`：外卖订单，来自外卖平台A，包含芝芝莓莓和茉莉初雪。

验证结果：

- 到店订单的 `platform_id` 为 `NULL`，符合规则。
- 外卖订单的 `platform_id` 为 `6001`，符合规则。
- 一个订单可以对应多条订单明细。
- 订单明细能够通过外码关联到商品和订单。
- `unit_price` 保存下单时价格，能够避免商品调价影响历史订单。

## 十、规范化检查

### 10.1 第一范式

各字段保存单一值，没有把多个商品、多个原材料或多个电话放在同一个字段中。订单中的多个商品通过多条 `OrderItem` 记录表示。

### 10.2 第二范式

对于使用复合主码的关系：

- `ProductRecipe` 的 `quantity_required` 同时依赖商品和原材料的组合。
- `OrderItem` 的数量、单价和定制信息依赖 `(order_id, line_no)`。

不存在只依赖复合主码一部分的非主属性。

### 10.3 第三范式

商品名称和分类名称分别保存在各自的表中；原材料信息和库存信息分开保存；订单主信息和订单明细分开保存。因此非主属性不应通过其他非主属性间接决定。

## 十一、第二周实验结果

本周最终完成了：

- [x] 识别 13 个业务关系
- [x] 设计每个关系的属性和域
- [x] 确定所有关系的主码
- [x] 确定候选码和唯一性要求
- [x] 确定表之间的外码关系
- [x] 分析实体联系和基数
- [x] 处理到店与外卖两种订单类型
- [x] 准备商品、库存、会员、员工和订单样例元组
- [x] 完成第一至第三范式的初步检查
- [x] 明确第三周 SQL Server 实现顺序

## 十二、实验结论

本周将第一周的业务分析转换成了较完整的关系模式。设计中将商品、订单、库存、会员、员工和补货等业务对象分表保存，并使用主码和外码建立联系。

订单和订单明细的拆分解决了一个订单包含多个商品的问题；商品配方表解决了商品和原材料的多对多关系；库存与库存变动分离后，可以同时支持当前库存查询和历史追踪；到店订单和外卖订单通过 `order_type` 与 `platform_id` 区分，避免重复设计两套订单表。

下一周将根据本报告和 `week2-schema-design.md` 在 SSMS 中创建数据库、数据表、主码、外码、唯一性约束、检查约束和默认值，并插入样例数据进行验证。

## 十三、第三周执行清单

1. 创建数据库 `HeyTeaStoreDB`。
2. 按依赖顺序创建 13 张表。
3. 添加主码、外码、唯一性、检查和默认约束。
4. 插入分类、商品、原材料、员工、会员和平台数据。
5. 插入配方、库存、订单和订单明细数据。
6. 测试到店订单和外卖订单。
7. 测试无效外码、负数金额、负库存和错误平台关联是否被拒绝。
8. 将 SQL 脚本保存并提交到 GitHub。
