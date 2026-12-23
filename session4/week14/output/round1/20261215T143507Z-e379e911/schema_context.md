# Week14 数据库模式上下文

## 1. 基本信息

- 数据库：`HeyTeaStoreDB`
- 默认模式：`dbo`
- 数据库版本：Microsoft SQL Server 2022 (RTM) 16.0.1000.6，Express Edition (64-bit)
- 业务：模拟喜茶门店经营管理系统
- 用途：为自然语言转 SQL 提供表结构、字段含义、主外键和业务口径
- 安全说明：本文件只保留结构和业务说明，不包含密码、密钥、连接字符串或真实个人数据

> 正式库已安装第 10、11 周对象并执行第 12 周分类迁移。第 12 周订单/补货事务对象、第 13 周并发实验对象只在随机测试库中安装；正式库的 `restock_record` 没有 `batch_id`，`restock_request` 没有 `received_time`。下面按正式库 `HeyTeaStoreDB` 的真实结构记录。

## 2. 表清单

| 表名 | 业务用途 | 关键关系 |
| --- | --- | --- |
| `category` | 商品分类及父子层级 | `parent_id` 自引用 `category_id` |
| `member` | 会员信息 | `orders.member_id` 引用 |
| `product` | 商品主数据 | `category_id` 引用分类 |
| `spec` | 规格类型，如杯型、温度、甜度、加料 | `option.spec_id` 引用 |
| `option` | 规格选项及加价 | `spec_id` 引用规格 |
| `product_spec_price` | 商品与规格选项的专用加价 | 引用 `product`、`option` |
| `recipe` | 商品配方及原料用量 | 引用 `product`、`material` |
| `material` | 原料主数据 | 被库存、批次、配方、补货引用 |
| `inventory` | 原料当前库存和安全库存 | 引用 `material` |
| `material_batch` | 原料批次、剩余量和有效期 | 引用 `material` |
| `supplier` | 供应商主数据 | 被 `material_supplier` 引用 |
| `material_supplier` | 原料—供应商关系、供货价和最小起订量 | 引用 `material`、`supplier` |
| `employee` | 员工及岗位 | 被订单、补货、库存流水等引用 |
| `orders` | 订单主表 | `member_id` 引用会员；被 `order_item`、库存流水引用 |
| `order_item` | 订单明细 | 引用 `orders`、`product` |
| `restock_request` | 补货申请及审核状态 | 引用 `material`、员工 |
| `restock_record` | 补货入库记录 | 引用补货申请、原料、员工、供应商 |
| `inventory_log` | 库存变动流水 | 引用原料、批次、员工、订单 |
| `inventory_audit` | 库存变更审计 | 引用原料、员工；由触发器写入 |
| `loss_record` | 报损记录 | 引用原料、批次、员工 |

## 3. 字段定义

### 3.1 商品与分类

| 表 | 字段 | 类型/约束 | 业务含义 |
| --- | --- | --- | --- |
| `category` | `category_id` | `int`, PK | 分类编号 |
| `category` | `category_name` | `nvarchar(60)`, NOT NULL | 分类名称 |
| `category` | `parent_id` | `int`, NULL, FK→`category.category_id` | 父分类；NULL 表示根分类 |
| `product` | `product_id` | `int`, PK | 商品编号 |
| `product` | `product_code` | `varchar(20)`, NOT NULL | 商品编码，如 `P001` |
| `product` | `product_name` | `nvarchar(100)`, NOT NULL | 商品名称 |
| `product` | `category_id` | `int`, NOT NULL, FK→`category` | 所属分类 |
| `product` | `price` | `decimal(10,2)`, NOT NULL | 基础售价 |
| `product` | `status` | `nvarchar(20)`, NOT NULL | `在售` / `下架` |
| `product` | `description` | `nvarchar(400)`, NULL | 商品描述 |
| `spec` | `spec_id` | `int`, PK | 规格编号 |
| `spec` | `spec_name` | `nvarchar(40)`, NOT NULL | 规格名称，如杯型、温度、甜度、加料 |
| `option` | `option_id` | `int`, PK | 规格选项编号 |
| `option` | `spec_id` | `int`, NOT NULL, FK→`spec` | 所属规格 |
| `option` | `option_name` | `nvarchar(40)`, NOT NULL | 选项名称 |
| `option` | `price_adjust` | `decimal(10,2)`, NOT NULL | 选项默认加价 |
| `product_spec_price` | `price_id` | `int`, PK | 商品规格价格编号 |
| `product_spec_price` | `product_id` | `int`, NOT NULL, FK→`product` | 商品 |
| `product_spec_price` | `option_id` | `int`, NOT NULL, FK→`option` | 规格选项 |
| `product_spec_price` | `price_adjust` | `decimal(10,2)`, NOT NULL | 该商品使用该选项时的加价 |

### 3.2 原料、库存与批次

| 表 | 字段 | 类型/约束 | 业务含义 |
| --- | --- | --- | --- |
| `material` | `material_id` | `int`, PK | 原料编号 |
| `material` | `material_code` | `varchar(20)`, NOT NULL | 原料编码，如 `M001` |
| `material` | `material_name` | `nvarchar(100)`, NOT NULL | 原料名称 |
| `material` | `unit` | `nvarchar(20)`, NOT NULL | 计量单位，如克、毫升 |
| `material` | `cost_price` | `decimal(10,2)`, NOT NULL | 单位成本 |
| `material` | `shelf_life_days` | `int`, NULL | 未开封保质期天数 |
| `material` | `opened_shelf_life_hours` | `int`, NULL | 开封后可用小时数 |
| `inventory` | `material_id` | `int`, PK, FK→`material` | 原料编号 |
| `inventory` | `quantity` | `decimal(10,2)`, NOT NULL | 当前账面库存 |
| `inventory` | `safety_stock` | `decimal(10,2)`, NOT NULL | 安全库存阈值 |
| `inventory` | `storage_location` | `nvarchar(60)`, NULL | 存放位置 |
| `material_batch` | `batch_id` | `int`, PK | 批次编号 |
| `material_batch` | `material_id` | `int`, NOT NULL, FK→`material` | 原料 |
| `material_batch` | `batch_no` | `varchar(30)`, NOT NULL | 批次号 |
| `material_batch` | `in_quantity` | `decimal(10,2)`, NOT NULL | 入库数量 |
| `material_batch` | `remaining_quantity` | `decimal(10,2)`, NOT NULL | 当前剩余数量 |
| `material_batch` | `in_time` | `datetime`, NOT NULL | 入库时间 |
| `material_batch` | `opened_time` | `datetime`, NULL | 开封时间 |
| `material_batch` | `expire_time` | `datetime`, NOT NULL | 到期时间 |
| `material_batch` | `status` | `nvarchar(20)`, NOT NULL | `在库` / `已开封` |
| `recipe` | `recipe_id` | `int`, PK | 配方明细编号 |
| `recipe` | `product_id` | `int`, NOT NULL, FK→`product` | 商品 |
| `recipe` | `material_id` | `int`, NOT NULL, FK→`material` | 原料 |
| `recipe` | `quantity` | `decimal(10,3)`, NOT NULL | 单份商品所需原料量 |
| `supplier` | `supplier_id` | `int`, PK | 供应商编号 |
| `supplier` | `supplier_code` | `varchar(20)`, NOT NULL | 供应商编码 |
| `supplier` | `supplier_name` | `nvarchar(200)`, NOT NULL | 供应商名称 |
| `supplier` | `contact_person` | `nvarchar(120)`, NULL | 联系人 |
| `supplier` | `phone` | `varchar(11)`, NULL | 联系电话 |
| `supplier` | `address` | `nvarchar(400)`, NULL | 地址 |
| `material_supplier` | `ms_id` | `int`, PK | 关系编号 |
| `material_supplier` | `material_id` | `int`, NOT NULL, FK→`material` | 原料 |
| `material_supplier` | `supplier_id` | `int`, NOT NULL, FK→`supplier` | 供应商 |
| `material_supplier` | `supply_price` | `decimal(10,2)`, NULL | 供货价 |
| `material_supplier` | `min_order_qty` | `decimal(10,2)`, NULL | 最小起订量 |

### 3.3 会员、员工与订单

| 表 | 字段 | 类型/约束 | 业务含义 |
| --- | --- | --- | --- |
| `member` | `member_id` | `int`, PK | 会员编号 |
| `member` | `phone` | `varchar(11)`, NOT NULL | 手机号；查询结果中按需脱敏 |
| `member` | `member_name` | `nvarchar(60)`, NULL | 会员姓名 |
| `member` | `points` | `int`, NOT NULL | 当前积分 |
| `member` | `register_time` | `datetime`, NOT NULL | 注册时间 |
| `employee` | `employee_id` | `int`, PK | 员工编号 |
| `employee` | `employee_code` | `varchar(20)`, NOT NULL | 员工编码，如 `E001` |
| `employee` | `employee_name` | `nvarchar(60)`, NOT NULL | 员工姓名 |
| `employee` | `role` | `nvarchar(20)`, NOT NULL | `店长` / `店员` / `库管员` |
| `employee` | `account_status` | `nvarchar(20)`, NOT NULL | `正常` / `停用` |
| `employee` | `phone` | `varchar(11)`, NULL | 联系电话 |
| `orders` | `order_id` | `int`, PK | 订单内部编号 |
| `orders` | `order_no` | `varchar(20)`, NOT NULL | 订单号 |
| `orders` | `pickup_no` | `varchar(10)`, NULL | 取餐号 |
| `orders` | `member_id` | `int`, NULL, FK→`member` | 会员；NULL 表示非会员 |
| `orders` | `source` | `nvarchar(20)`, NOT NULL | `到店` / `外卖` |
| `orders` | `platform` | `nvarchar(20)`, NULL | 外卖平台 |
| `orders` | `platform_order_no` | `varchar(40)`, NULL | 平台订单号 |
| `orders` | `delivery_status` | `nvarchar(20)`, NULL | 外卖配送状态 |
| `orders` | `amount` | `decimal(10,2)`, NOT NULL | 实收金额 |
| `orders` | `payment_method` | `nvarchar(20)`, NULL | `微信` / `支付宝` / `现金` |
| `orders` | `pay_time` | `datetime`, NULL | 支付时间 |
| `orders` | `status` | `nvarchar(20)`, NOT NULL | `排队中` / `制作中` / `已完成` / `已取消` |
| `orders` | `order_time` | `datetime`, NOT NULL | 下单时间 |
| `orders` | `make_start_time` | `datetime`, NULL | 开始制作时间 |
| `orders` | `finish_time` | `datetime`, NULL | 完成时间 |
| `orders` | `pickup_time` | `datetime`, NULL | 取餐时间 |
| `orders` | `cancel_reason` | `nvarchar(100)`, NULL | 取消原因 |
| `orders` | `cancel_time` | `datetime`, NULL | 取消时间 |
| `orders` | `refund_amount` | `decimal(10,2)`, NULL | 退款金额 |
| `orders` | `remark` | `nvarchar(200)`, NULL | 备注 |
| `orders` | `original_amount` | `decimal(10,2)`, NOT NULL | 优惠前原价 |
| `orders` | `discount_rate` | `decimal(5,4)`, NOT NULL | 折扣率 |
| `orders` | `discount_amount` | `decimal(10,2)`, NOT NULL | 优惠金额 |
| `order_item` | `order_item_id` | `int`, PK | 明细编号 |
| `order_item` | `order_id` | `int`, NOT NULL, FK→`orders` | 订单 |
| `order_item` | `product_id` | `int`, NOT NULL, FK→`product` | 商品 |
| `order_item` | `quantity` | `int`, NOT NULL | 购买数量 |
| `order_item` | `unit_price` | `decimal(10,2)`, NOT NULL | 下单单价 |
| `order_item` | `customization` | `nvarchar(200)`, NULL | 定制说明 |

### 3.4 补货、库存流水、审计与报损

| 表 | 字段 | 类型/约束 | 业务含义 |
| --- | --- | --- | --- |
| `restock_request` | `request_id` | `int`, PK | 补货申请编号 |
| `restock_request` | `material_id` | `int`, NOT NULL, FK→`material` | 申请原料 |
| `restock_request` | `quantity` | `decimal(10,2)`, NOT NULL | 申请数量 |
| `restock_request` | `applicant_id` | `int`, NOT NULL, FK→`employee` | 申请人 |
| `restock_request` | `reviewer_id` | `int`, NULL, FK→`employee` | 审核人 |
| `restock_request` | `status` | `nvarchar(20)`, NOT NULL | `待审核` / `已通过` / `已驳回` |
| `restock_request` | `apply_time` | `datetime`, NOT NULL | 申请时间 |
| `restock_request` | `review_time` | `datetime`, NULL | 审核时间 |
| `restock_record` | `record_id` | `int`, PK | 入库记录编号 |
| `restock_record` | `request_id` | `int`, NOT NULL, FK→`restock_request` | 对应补货申请 |
| `restock_record` | `material_id` | `int`, NOT NULL, FK→`material` | 原料 |
| `restock_record` | `quantity` | `decimal(10,2)`, NOT NULL | 实际入库数量 |
| `restock_record` | `operator_id` | `int`, NOT NULL, FK→`employee` | 操作员工 |
| `restock_record` | `in_time` | `datetime`, NOT NULL | 入库时间 |
| `restock_record` | `supplier_id` | `int`, NULL, FK→`supplier` | 供应商 |
| `inventory_log` | `log_id` | `int`, PK | 流水编号 |
| `inventory_log` | `material_id` | `int`, NOT NULL, FK→`inventory`/`material` | 原料 |
| `inventory_log` | `batch_id` | `int`, NULL, FK→`material_batch` | 批次；无批次变动可为空 |
| `inventory_log` | `change_type` | `nvarchar(20)`, NOT NULL | `预扣` / `入库` / `出库` / `报损` / `盘点调整` / `恢复` |
| `inventory_log` | `quantity` | `decimal(10,2)`, NOT NULL | 带符号变动量；增加为正，减少为负 |
| `inventory_log` | `change_time` | `datetime`, NOT NULL | 变动时间 |
| `inventory_log` | `employee_id` | `int`, NULL, FK→`employee` | 操作员工 |
| `inventory_log` | `order_id` | `int`, NULL, FK→`orders` | 关联订单 |
| `inventory_log` | `remark` | `nvarchar(200)`, NULL | 说明 |
| `inventory_audit` | `audit_id` | `bigint`, PK | 审计编号 |
| `inventory_audit` | `material_id` | `int`, NOT NULL, FK→`material` | 原料 |
| `inventory_audit` | `material_code` | `varchar(20)`, NOT NULL | 原料编码快照 |
| `inventory_audit` | `quantity_before` | `decimal(10,2)`, NOT NULL | 变更前库存 |
| `inventory_audit` | `quantity_after` | `decimal(10,2)`, NOT NULL | 变更后库存 |
| `inventory_audit` | `delta` | `decimal(10,2)`, NOT NULL | 变动差额 |
| `inventory_audit` | `change_type` | `nvarchar(40)`, NOT NULL | 变动类型 |
| `inventory_audit` | `changed_at` | `datetime2`, NOT NULL | 变更时间 |
| `inventory_audit` | `employee_id` | `int`, NULL, FK→`employee` | 操作员工 |
| `inventory_audit` | `source` | `nvarchar(100)`, NOT NULL | 来源，如过程名 |
| `loss_record` | `loss_id` | `int`, PK | 报损编号 |
| `loss_record` | `material_id` | `int`, NOT NULL, FK→`material` | 原料 |
| `loss_record` | `batch_id` | `int`, NULL, FK→`material_batch` | 批次 |
| `loss_record` | `quantity` | `decimal(10,2)`, NOT NULL | 报损数量 |
| `loss_record` | `loss_type` | `nvarchar(20)`, NOT NULL | `过期` / `破损` / `盘点差异` / `制作损耗` |
| `loss_record` | `reason` | `nvarchar(200)`, NULL | 报损原因 |
| `loss_record` | `loss_amount` | `decimal(10,2)`, NOT NULL | 报损金额 |
| `loss_record` | `handler_id` | `int`, NOT NULL, FK→`employee` | 经办人 |
| `loss_record` | `approver_id` | `int`, NULL, FK→`employee` | 审批人 |
| `loss_record` | `loss_time` | `datetime`, NOT NULL | 报损时间 |

## 4. 主要外键关系

```text
category.parent_id → category.category_id
product.category_id → category.category_id
option.spec_id → spec.spec_id
product_spec_price.product_id → product.product_id
product_spec_price.option_id → option.option_id
recipe.product_id → product.product_id
recipe.material_id → material.material_id
inventory.material_id → material.material_id
material_batch.material_id → material.material_id
material_supplier.material_id → material.material_id
material_supplier.supplier_id → supplier.supplier_id
orders.member_id → member.member_id
order_item.order_id → orders.order_id
order_item.product_id → product.product_id
restock_request.material_id → material.material_id
restock_request.applicant_id / reviewer_id → employee.employee_id
restock_record.request_id → restock_request.request_id
restock_record.material_id → material.material_id
restock_record.operator_id → employee.employee_id
restock_record.supplier_id → supplier.supplier_id
inventory_log.material_id → inventory.material_id
inventory_log.batch_id → material_batch.batch_id
inventory_log.employee_id → employee.employee_id
inventory_log.order_id → orders.order_id
inventory_audit.material_id → material.material_id
inventory_audit.employee_id → employee.employee_id
loss_record.material_id → material.material_id
loss_record.batch_id → material_batch.batch_id
loss_record.handler_id / approver_id → employee.employee_id
```

## 5. 业务口径

1. **有效销售**：按订单状态排除 `已取消`，只统计 `已完成` 订单；如需按下单时间统计，使用 `orders.order_time`。
2. **日期范围**：建议使用 `>= 开始日期 AND < 结束日期 + 1 天`，避免 `datetime` 时间部分漏掉结束日。
3. **会员**：`orders.member_id` 可为空，非会员订单用 `LEFT JOIN`。
4. **商品状态**：`product.status` 为 `在售` / `下架`；历史订单明细仍保留已下架商品。
5. **库存**：`inventory.quantity` 是账面库存；启用批次时应与 `material_batch.remaining_quantity` 合计一致。
6. **库存流水**：`inventory_log.quantity` 是带符号数量，`预扣`/`出库`/`报损`通常为负，`入库`/`恢复`通常为正。
7. **补货**：`restock_request` 记录申请和审核；`restock_record` 记录实际入库。正式库没有第 12 周的 `batch_id`/`received_time` 扩展，测试库中由迁移添加。
8. **分类层级**：`category.parent_id` 为 NULL 表示根分类；查询子树可使用递归 CTE。
9. **审计**：`inventory_audit` 由第 11 周触发器写入，记录库存变更前后值和来源；正式库当前可能没有历史审计数据。
10. **敏感字段**：`member.phone`、`supplier.phone`、`employee.phone` 属于个人信息，生成查询和截图时按需脱敏。

## 6. 枚举值

| 表.字段 | 实际值 |
| --- | --- |
| `orders.status` | `排队中`、`制作中`、`已完成`、`已取消` |
| `orders.source` | `到店`、`外卖` |
| `orders.payment_method` | `微信`、`支付宝`、`现金` |
| `employee.role` | `店长`、`店员`、`库管员` |
| `employee.account_status` | `正常`、`停用` |
| `product.status` | `在售`、`下架` |
| `material_batch.status` | `在库`、`已开封` |
| `restock_request.status` | `待审核`、`已通过`、`已驳回` |
| `inventory_log.change_type` | `预扣`、`入库`、`出库`、`报损`、`盘点调整`、`恢复` |
| `loss_record.loss_type` | `过期`、`破损`、`盘点差异`、`制作损耗` |
