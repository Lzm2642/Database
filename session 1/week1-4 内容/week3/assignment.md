# 第三周数据库实验分工说明

> ⚠ **已作废（历史草案）**：本文是第三周初期的分工草案，表名（`ProductCategory` / `CustomerOrder` / `DeliveryPlatform` 等 13 张）与文件名切分（`03_create_business_tables.sql`、`04_add_constraints.sql`、`05_insert_business_data.sql`、`06_verify_queries.sql`、`07_full_setup.sql`）均未采用。
> 定版以 `week3/第三周分工方案.md` 和 `week3/README.md` 为准。

## 一、项目简介

本次实验目标：将第二周设计的关系模式落地到 SQL Server 数据库中，实现建库、建表、约束、数据插入和查询验证。

数据库名称建议：`HeyTeaStoreDB`

---

## 二、三人分工

### 组员 A：基础表与基础数据

#### 负责内容
- 创建数据库 `HeyTeaStoreDB`
- 创建基础表：
  - `ProductCategory`
  - `Product`
  - `Material`
  - `Member`
  - `Employee`
  - `DeliveryPlatform`
- 创建主键、唯一约束、默认值和基础 CHECK
- 插入基础数据：分类、商品、原材料、会员、员工和平台

#### 文件命名
- `01_create_base_tables.sql`
- `02_insert_base_data.sql`

#### 关键检查
- 表是否创建成功
- 基础数据是否插入成功
- 商品、会员、员工数据是否可查询

---

### 组员 B：业务表与外键约束

#### 负责内容
- 创建业务表：
  - `ProductOption`
  - `ProductRecipe`
  - `Inventory`
  - `CustomerOrder`
  - `OrderItem`
  - `Replenishment`
  - `InventoryTransaction`
- 添加外键约束
- 添加业务约束
- 处理到店订单和外卖订单逻辑

#### 关键规则
- 到店订单：`order_type = 'STORE'`，`platform_id` 为空
- 外卖订单：`order_type = 'DELIVERY'`，`platform_id` 非空
- 订单明细必须引用存在的订单和商品
- 库存不能小于 0
- 订单金额和数量必须合法

#### 文件命名
- `03_create_business_tables.sql`
- `04_add_constraints.sql`

#### 关键检查
- 外键是否创建成功
- 订单和库存关联是否合理
- 关联字段是否正确

---

### 组员 C：数据插入与业务验证

#### 负责内容
- 插入业务数据：
  - 商品配方
  - 库存
  - 订单
  - 订单明细
  - 补货记录
  - 库存变动记录
- 编写验证查询
- 检查订单、库存和补货逻辑是否成立
- 负责整理实验截图和最终说明

#### 文件命名
- `05_insert_business_data.sql`
- `06_verify_queries.sql`
- `07_full_setup.sql`

#### 关键验证
- 到店订单查询是否正常
- 外卖订单查询是否正常
- 订单明细查询是否正常
- 库存低于安全库存是否能识别
- 插入非法外码是否会失败

---

## 三、建议的整体目录结构

```text
week3/
├── 01_create_base_tables.sql
├── 02_insert_base_data.sql
├── 03_create_business_tables.sql
├── 04_add_constraints.sql
├── 05_insert_business_data.sql
├── 06_verify_queries.sql
├── 07_full_setup.sql
├── README.md
├── report.md
└── screenshots/
```

---

## 四、统一执行顺序

建议按照下面顺序执行：

1. `01_create_base_tables.sql`
2. `02_insert_base_data.sql`
3. `03_create_business_tables.sql`
4. `04_add_constraints.sql`
5. `05_insert_business_data.sql`
6. `06_verify_queries.sql`
7. 最终用 `07_full_setup.sql` 作为完整版本

---

## 五、最终提交要求

每个成员需要保留：

- 自己的 SQL 脚本
- 自己的执行截图
- 自己负责模块的说明
- 最终整合后的完整脚本

最终提交内容包括：

- README
- SQL 脚本
- 实验过程记录
- 查询结果截图
- 小组分工表
- AI 使用记录

---

## 六、说明

本分工方案旨在使三名成员分别负责不同模块，避免多人同时修改同一份脚本，方便最终合并和展示。