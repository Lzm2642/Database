# Week15 数据字典

## 1. 文件说明

| 文件 | 内容 | 行数 |
| --- | --- | --- |
| `data/feature_dataset.csv` | 全量商品每日销量数据集 | 900 |
| `data/train.csv` | 训练集，较早日期 | 750 |
| `data/test.csv` | 测试集，较晚日期 | 150 |
| `data/history_orders.csv` | 合成历史订单 | 由王鹏杰生成脚本决定 |
| `data/history_order_items.csv` | 合成历史订单明细 | 由生成脚本决定 |
| `data/history_product.csv` | 商品主数据 | 10 个在售商品 |
| `data/history_inventory.csv` | 合成历史库存数据 | 由生成脚本决定 |

`feature_dataset.csv` 的列顺序与 `feature_dataset.sql` 输出一致。

## 2. 特征数据集字段

| 字段 | 类型 | 来源 | 含义 | 示例 |
| --- | --- | --- | --- | --- |
| `sale_date` | `date` | 日期递归 CTE | 销售日期，连续自然日 | `2026-09-14` |
| `product_id` | `int` | `product.product_id` | 商品内部编号 | `1` |
| `product_code` | `varchar(20)` | `product.product_code` | 商品编码 | `P001` |
| `product_name` | `nvarchar(100)` | `product.product_name` | 商品名称 | `芝芝莓莓` |
| `category_id` | `int` | `product.category_id` | 所属分类编号 | `2` |
| `price` | `decimal(10,2)` | `product.price` | 商品基础售价 | `32.00` |
| `sales_qty` | `int` | `SUM(order_item.quantity)` | 当日销量；无销售为 0 | `11` |
| `order_count` | `int` | `COUNT(DISTINCT order_id)` 的等价聚合 | 当日包含该商品的已完成订单数 | `9` |
| `sales_amount` | `decimal(12,2)` | `SUM(quantity * unit_price)` | 当日商品明细销售额 | `352.00` |
| `is_weekend` | `bit` | 日期计算 | 是否周六/周日 | `0` |
| `is_holiday` | `bit` | 节假日映射 | 是否登记节假日 | `0` |
| `holiday_name` | `nvarchar(20)` | 节假日映射 | 节假日名称；非节假日为空字符串 | `中秋节` |

说明：

- `sales_qty` 只统计 `orders.status = N'已完成'`；
- `P011` 下架，不进入特征数据集；
- `sales_amount` 用 `order_item.unit_price`，不是 `product.price`；
- 当前 `feature_dataset.sql` 不把当前库存重复填到历史日期；
- `train.csv` / `test.csv` 字段与全量一致，只是日期范围不同。

## 3. 历史合成数据字段

### 3.1 `history_orders.csv`

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `order_id` | `int` | 订单内部编号 |
| `order_no` | `varchar(20)` | 订单号 |
| `member_id` | `int` / 空 | 会员编号，可为空 |
| `source` | `nvarchar(20)` | `到店` / `外卖` |
| `amount` | `decimal(10,2)` | 实收金额 |
| `status` | `nvarchar(20)` | `已完成` / `已取消` 等 |
| `order_time` | `datetime` | 下单时间 |
| `original_amount` | `decimal(10,2)` | 优惠前原价 |
| `discount_rate` | `decimal(5,4)` | 折扣率 |
| `discount_amount` | `decimal(10,2)` | 优惠金额 |

### 3.2 `history_order_items.csv`

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `order_id` | `int` | 订单编号 |
| `product_id` | `int` | 商品编号 |
| `quantity` | `int` | 购买数量 |
| `unit_price` | `decimal(10,2)` | 下单单价 |

### 3.3 `history_product.csv`

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `product_id` | `int` | 商品编号 |
| `product_code` | `varchar(20)` | 商品编码 |
| `product_name` | `nvarchar(100)` | 商品名称 |
| `category_id` | `int` | 分类编号 |
| `price` | `decimal(10,2)` | 基础售价 |
| `status` | `nvarchar(20)` | `在售` / `下架` |

### 3.4 `history_inventory.csv`

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `snapshot_date` | `date` | 库存快照日期（如按日保存） |
| `material_id` | `int` | 原料编号 |
| `quantity` | `decimal(10,2)` | 当日库存 |
| `safety_stock` | `decimal(10,2)` | 安全库存 |

> 如果王鹏杰采用“仅当前库存、不生成每日快照”的方式，则需在数据说明中明确该文件不含历史每日库存，避免把当前状态误当作 90 天历史。

## 4. 数据划分与使用

```text
训练集：2026-09-14 至 2026-11-27，750 行
测试集：2026-11-28 至 2026-12-12，150 行
```

- 训练集用于第16周建立线性回归关系；
- 测试集用于检查对较晚日期的预测；
- 严禁随机打乱日期或把测试日期放入训练集；
- 特征数据集不含目标泄漏字段（如未来日期销量）。
