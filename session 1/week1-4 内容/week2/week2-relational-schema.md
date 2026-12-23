# 第二周：关系模式设计（关系、属性、码、模式）

> 依据第一周 `week1-system-design-final.md` 确定的业务对象，将实体转为关系模式，定义属性、域、主码、候选码和外码，并给出样例元组。
>
> **命名规范（统一风格）**：表名、字段名统一用英文小写蛇形命名；主键用自增整型 `*_id` 作为代理码，业务编号用 `*_code` / `*_no` 作为候选码（UNIQUE）。存储中文的文本字段统一用 `NVARCHAR(n)`，金额用 `DECIMAL(10,2)`，时间用 `DATETIME`。
>
> 本文件只做模式设计，不写 SQL；第三周再据此编写 DDL。
>
> **样例元组读法**：外码列写成 `实际值（名称）`，括号内是为方便阅读的对照名称，数据库里实际存储的是括号外的编号，仅靠编号即可确定一行。
>
> **样例数据来源**：样例中的商品、价格、杯型、甜度/冰量、小料和奶盖配方参考奶茶品牌公开菜单与配方资料整理（价格随门店与季节浮动，此处仅作教学示例）。为方便核对，样例数据保持自洽：订单金额 = 各明细 数量 × 单价 之和，所有外码均能在被引用表中找到对应行。
>
> **篇幅说明**：`inventory_log` 是流水表，样例只列出部分典型流水；`material_batch` 样例则列出对应原料**当前在库的全部批次**，因此这些原料满足 `Σ(remaining_quantity) = inventory.quantity`。实际系统中 `inventory.quantity` 等于该原料全部流水的累计结果。

## 1. 实体 → 表清单

| 序号 | 业务对象（第一周） | 表名 | 说明 |
| --- | --- | --- | --- |
| 1 | 商品分类 | `category` | 商品的分类（芝士茶/水果茶/纯茶/奶茶/抹茶） |
| 2 | 商品 | `product` | 门店售卖的商品 |
| 3 | 商品规格 | `spec` | 定制维度（杯型/温度/甜度/加料） |
| 4 | 商品定制选项 | `option` | 每个规格下的具体选项 |
| 5 | 原材料 | `material` | 制作饮品所需的原料 |
| 6 | 商品配方 | `recipe` | 商品与原料的用量关系 |
| 7 | 库存 | `inventory` | 每种原料的当前库存 |
| 8 | 库存变动记录 | `inventory_log` | 入库/预扣/恢复/报损等流水 |
| 9 | 订单 | `orders` | 到店/外卖订单（含支付、时间线、退款） |
| 10 | 订单明细 | `order_item` | 订单中的商品行 |
| 11 | 会员 | `member` | 会员及其积分 |
| 12 | 员工 | `employee` | 门店员工（店长/店员/库管员） |
| 13 | 补货申请 | `restock_request` | 库存不足时发起的补货申请 |
| 14 | 补货入库记录 | `restock_record` | 补货审核通过后的实际入库 |
| 15 | 商品规格定价（新增） | `product_spec_price` | 某商品在某规格选项上的加价 |
| 16 | 原料批次（新增） | `material_batch` | 原料批次、开封时间与效期 |
| 17 | 损耗报损记录（新增） | `loss_record` | 报损/损耗台账 |

> 课程要求的核心对象（商品、库存、订单、订单明细、会员、员工）均已覆盖。第 15–17 张表是为了让经营流程更完整而补充的，见文末设计说明。

## 2. 各表字段定义、码与样例元组

### 2.1 商品分类 `category`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| category_id | INT | 否 | 自增 | 正整数 | 分类编号 | **PK** |
| category_name | NVARCHAR(30) | 否 | — | 非空字符串 | 分类名称 | UNIQUE（候选码） |

样例元组：

| category_id | category_name |
| --- | --- |
| 1 | 芝士茶 |
| 2 | 水果茶 |
| 3 | 纯茶 |
| 4 | 奶茶 |
| 5 | 抹茶 |

### 2.2 商品 `product`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| product_id | INT | 否 | 自增 | 正整数 | 商品编号（代理码） | **PK** |
| product_code | VARCHAR(20) | 否 | — | 形如 P001 | 商品业务编号 | UNIQUE（候选码） |
| product_name | NVARCHAR(50) | 否 | — | 非空字符串 | 商品名称 | — |
| category_id | INT | 否 | — | 引用 category.category_id | 所属分类 | FK → category(category_id) |
| price | DECIMAL(10,2) | 否 | 0.00 | ≥ 0 | 中杯基准单价（元） | — |
| status | NVARCHAR(10) | 否 | '在售' | {在售, 下架} | 销售状态 | — |
| description | NVARCHAR(200) | 是 | NULL | — | 商品描述 | — |

样例元组：

| product_id | product_code | product_name | category_id | price | status | description |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | P001 | 芝芝莓莓 | 2（水果茶） | 32.00 | 在售 | 草莓果肉+绿妍茶底+芝士奶盖 |
| 2 | P002 | 多肉葡萄 | 2（水果茶） | 29.00 | 在售 | 巨峰葡萄果肉+四季春茶底 |
| 3 | P003 | 多肉芒芒甘露 | 2（水果茶） | 32.00 | 在售 | 芒果果肉+西柚粒+椰浆 |
| 4 | P004 | 多肉桃桃 | 2（水果茶） | 28.00 | 在售 | 水蜜桃果肉+四季春茶底 |
| 5 | P005 | 芝芝绿妍 | 1（芝士茶） | 25.00 | 在售 | 绿妍茶底+芝士奶盖 |
| 6 | P006 | 芝芝金凤茶王 | 1（芝士茶） | 27.00 | 在售 | 金凤乌龙茶底+芝士奶盖 |
| 7 | P007 | 芝芝茉香 | 1（芝士茶） | 25.00 | 在售 | 茉莉花茶底+芝士奶盖 |
| 8 | P008 | 茉莉初雪 | 3（纯茶） | 18.00 | 在售 | 茉莉花茶底纯茶 |
| 9 | P009 | 黑糖波波奶茶 | 4（奶茶） | 22.00 | 在售 | 黑糖珍珠+鲜牛乳 |
| 10 | P010 | 三倍厚抹 | 5（抹茶） | 28.00 | 在售 | 三重抹茶+抹茶奶盖+抹茶冻 |
| 11 | P011 | 芝芝莓莓桃 | 2（水果茶） | 29.00 | 下架 | 草莓+桃汁+绿妍茶底（季节限定，已下架） |

### 2.3 商品规格 `spec`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| spec_id | INT | 否 | 自增 | 正整数 | 规格编号 | **PK** |
| spec_name | NVARCHAR(20) | 否 | — | {杯型, 温度, 甜度, 加料} | 规格维度名称 | UNIQUE（候选码） |

样例元组：

| spec_id | spec_name |
| --- | --- |
| 1 | 杯型 |
| 2 | 温度 |
| 3 | 甜度 |
| 4 | 加料 |

### 2.4 商品定制选项 `option`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| option_id | INT | 否 | 自增 | 正整数 | 选项编号 | **PK** |
| spec_id | INT | 否 | — | 引用 spec.spec_id | 所属规格 | FK → spec(spec_id) |
| option_name | NVARCHAR(20) | 否 | — | 非空字符串 | 选项名称 | (spec_id, option_name) 复合候选码 |
| price_adjust | DECIMAL(10,2) | 否 | 0.00 | ≥ 0 | 全店默认加价（元），商品级覆盖见 `product_spec_price` | — |

样例元组：

| option_id | spec_id | option_name | price_adjust |
| --- | --- | --- | --- |
| 1 | 1（杯型） | 中杯 | 0.00 |
| 2 | 1（杯型） | 大杯 | 3.00 |
| 3 | 2（温度） | 热 | 0.00 |
| 4 | 2（温度） | 少冰 | 0.00 |
| 5 | 2（温度） | 去冰 | 0.00 |
| 6 | 2（温度） | 正常冰 | 0.00 |
| 7 | 3（甜度） | 无糖 | 0.00 |
| 8 | 3（甜度） | 三分糖 | 0.00 |
| 9 | 3（甜度） | 半糖 | 0.00 |
| 10 | 3（甜度） | 全糖 | 0.00 |
| 11 | 4（加料） | 芝士奶盖 | 5.00 |
| 12 | 4（加料） | 黑波波 | 3.00 |
| 13 | 4（加料） | 芋圆波波 | 3.00 |
| 14 | 4（加料） | 芋头泥 | 4.00 |
| 15 | 4（加料） | 椰椰雪糕 | 6.00 |
| 16 | 4（加料） | 桂花冻 | 3.00 |

> `spec` + `option` 共同构成顾客可选定制的参考数据；订单明细中按顾客实际选择记录定制内容并计入单价快照（见 2.10）。温度/甜度/加料全店统一加价，杯型加价因商品而异，见 2.15。
>
> 真实的加料规则中还有“一份中杯 500ml 饮品加两份及以上小料时，系统自动使用 650ml 大杯且不加价”的升杯约定，本阶段先不建模，只作为业务扩展点记录。

### 2.5 原材料 `material`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| material_id | INT | 否 | 自增 | 正整数 | 原料编号（代理码） | **PK** |
| material_code | VARCHAR(20) | 否 | — | 形如 M001 | 原料业务编号 | UNIQUE（候选码） |
| material_name | NVARCHAR(50) | 否 | — | 非空字符串 | 原料名称 | — |
| unit | NVARCHAR(10) | 否 | — | {克, 毫升, 个, 包} | 计量单位 | — |
| cost_price | DECIMAL(10,2) | 否 | 0.00 | ≥ 0 | 单位成本（元） | — |
| shelf_life_days | INT | 是 | NULL | ≥ 0 | 未开封保质期（天） | — |
| opened_shelf_life_hours | INT | 是 | NULL | ≥ 0 | 开封后可用时长（小时），干货为空 | — |

样例元组：

| material_id | material_code | material_name | unit | cost_price | shelf_life_days | opened_shelf_life_hours |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | M001 | 绿妍茶叶 | 克 | 0.90 | 540 | NULL |
| 2 | M002 | 茉莉花茶 | 克 | 0.80 | 540 | NULL |
| 3 | M003 | 四季春茶叶 | 克 | 0.70 | 540 | NULL |
| 4 | M004 | 金凤乌龙茶 | 克 | 1.10 | 540 | NULL |
| 5 | M005 | 普洱熟茶 | 克 | 1.20 | 720 | NULL |
| 6 | M006 | 千目抹茶粉 | 克 | 3.50 | 180 | 24 |
| 7 | M007 | 芝士奶盖粉 | 克 | 2.00 | 30 | 4 |
| 8 | M008 | 鲜牛乳 | 毫升 | 0.02 | 7 | 4 |
| 9 | M009 | 草莓果肉 | 克 | 1.50 | 3 | 4 |
| 10 | M010 | 葡萄果肉 | 克 | 1.80 | 3 | 4 |
| 11 | M011 | 芒果果肉 | 克 | 1.60 | 3 | 4 |
| 12 | M012 | 水蜜桃果肉 | 克 | 1.70 | 3 | 4 |
| 13 | M013 | 西柚果粒 | 克 | 1.40 | 5 | 24 |
| 14 | M014 | 黑提 | 克 | 2.20 | 3 | 4 |
| 15 | M015 | 果葡糖浆 | 毫升 | 0.20 | 90 | 720 |
| 16 | M016 | 黑糖珍珠 | 克 | 0.90 | 1 | 2 |
| 17 | M017 | 寒天晶球 | 克 | 1.20 | 90 | 24 |
| 18 | M018 | 椰浆 | 毫升 | 0.35 | 180 | 24 |

> `shelf_life_days` 管未开封存放，`opened_shelf_life_hours` 管开封后使用（如鲜牛乳开封 4 小时内、黑糖珍珠 2 小时内用完）。

### 2.6 商品配方 `recipe`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| recipe_id | INT | 否 | 自增 | 正整数 | 配方编号 | **PK** |
| product_id | INT | 否 | — | 引用 product.product_id | 商品 | FK → product(product_id) |
| material_id | INT | 否 | — | 引用 material.material_id | 原料 | FK → material(material_id) |
| quantity | DECIMAL(10,3) | 否 | — | > 0 | 单杯中杯用量（按 material.unit） | (product_id, material_id) 复合候选码 |

样例元组：

| recipe_id | product_id | material_id | quantity |
| --- | --- | --- | --- |
| 1 | 1（芝芝莓莓） | 1（绿妍茶叶） | 5.000 |
| 2 | 1（芝芝莓莓） | 9（草莓果肉） | 80.000 |
| 3 | 1（芝芝莓莓） | 7（芝士奶盖粉） | 30.000 |
| 4 | 2（多肉葡萄） | 3（四季春茶叶） | 5.000 |
| 5 | 2（多肉葡萄） | 10（葡萄果肉） | 100.000 |
| 6 | 2（多肉葡萄） | 17（寒天晶球） | 30.000 |
| 7 | 3（多肉芒芒甘露） | 11（芒果果肉） | 120.000 |
| 8 | 3（多肉芒芒甘露） | 13（西柚果粒） | 30.000 |
| 9 | 3（多肉芒芒甘露） | 18（椰浆） | 60.000 |
| 10 | 4（多肉桃桃） | 3（四季春茶叶） | 5.000 |
| 11 | 4（多肉桃桃） | 12（水蜜桃果肉） | 100.000 |
| 12 | 5（芝芝绿妍） | 1（绿妍茶叶） | 6.000 |
| 13 | 5（芝芝绿妍） | 7（芝士奶盖粉） | 30.000 |
| 14 | 6（芝芝金凤茶王） | 4（金凤乌龙茶） | 6.000 |
| 15 | 6（芝芝金凤茶王） | 7（芝士奶盖粉） | 30.000 |
| 16 | 7（芝芝茉香） | 2（茉莉花茶） | 6.000 |
| 17 | 7（芝芝茉香） | 7（芝士奶盖粉） | 30.000 |
| 18 | 8（茉莉初雪） | 2（茉莉花茶） | 5.000 |
| 19 | 9（黑糖波波奶茶） | 16（黑糖珍珠） | 60.000 |
| 20 | 9（黑糖波波奶茶） | 8（鲜牛乳） | 150.000 |
| 21 | 9（黑糖波波奶茶） | 15（果葡糖浆） | 15.000 |
| 22 | 10（三倍厚抹） | 6（千目抹茶粉） | 12.000 |
| 23 | 10（三倍厚抹） | 7（芝士奶盖粉） | 20.000 |
| 24 | 10（三倍厚抹） | 8（鲜牛乳） | 120.000 |

> 普洱熟茶（M005）、黑提（M014）为季节限定原料，当前在库但暂无对应在售商品的配方。

### 2.7 库存 `inventory`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| material_id | INT | 否 | — | 引用 material.material_id | 原料（一种原料一行库存） | **PK**，FK → material(material_id) |
| quantity | DECIMAL(10,2) | 否 | 0 | ≥ 0 | 当前库存数量 | — |
| safety_stock | DECIMAL(10,2) | 否 | 0 | ≥ 0 | 安全库存阈值 | — |
| storage_location | NVARCHAR(30) | 是 | NULL | — | 存放位置 | — |

样例元组：

| material_id | quantity | safety_stock | storage_location |
| --- | --- | --- | --- |
| 1（绿妍茶叶） | 4200.00 | 500.00 | 干货架A |
| 2（茉莉花茶） | 3600.00 | 500.00 | 干货架A |
| 3（四季春茶叶） | 5100.00 | 500.00 | 干货架A |
| 4（金凤乌龙茶） | 2400.00 | 400.00 | 干货架A |
| 5（普洱熟茶） | 1800.00 | 300.00 | 干货架B |
| 6（千目抹茶粉） | 900.00 | 300.00 | 冷藏柜B |
| 7（芝士奶盖粉） | 260.00 | 500.00 | 冷藏柜B |
| 8（鲜牛乳） | 12000.00 | 3000.00 | 冷藏柜A |
| 9（草莓果肉） | 4800.00 | 1000.00 | 冷藏柜A |
| 10（葡萄果肉） | 5200.00 | 1000.00 | 冷藏柜A |
| 11（芒果果肉） | 3800.00 | 1000.00 | 冷藏柜A |
| 12（水蜜桃果肉） | 4100.00 | 1000.00 | 冷藏柜A |
| 13（西柚果粒） | 1200.00 | 500.00 | 冷藏柜A |
| 14（黑提） | 2500.00 | 800.00 | 冷藏柜A |
| 15（果葡糖浆） | 6800.00 | 2000.00 | 常温架C |
| 16（黑糖珍珠） | 3200.00 | 800.00 | 冷藏柜C |
| 17（寒天晶球） | 1900.00 | 600.00 | 常温架C |
| 18（椰浆） | 5400.00 | 1500.00 | 常温架C |

> 芝士奶盖粉当前库存 260 低于安全库存 500，对应 2.13 中一张“待审核”的补货申请，可演示库存预警流程。

### 2.8 库存变动记录 `inventory_log`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| log_id | INT | 否 | 自增 | 正整数 | 记录编号 | **PK** |
| material_id | INT | 否 | — | 引用 inventory.material_id | 原料 | FK → inventory(material_id) |
| batch_id | INT | 是 | NULL | 引用 material_batch.batch_id | 涉及批次（未启用批次管理为空） | FK → material_batch(batch_id) |
| change_type | NVARCHAR(10) | 否 | — | {入库, 出库, 预扣, 恢复, 盘点调整, 报损} | 变动类型 | — |
| quantity | DECIMAL(10,2) | 否 | — | ≠ 0（入库/恢复为正，出库/预扣/报损为负） | 变动数量 | — |
| change_time | DATETIME | 否 | GETDATE() | — | 变动时间 | — |
| employee_id | INT | 是 | NULL | 引用 employee.employee_id | 操作人员（系统预扣为空） | FK → employee(employee_id) |
| order_id | INT | 是 | NULL | 引用 orders.order_id | 关联订单（预扣/恢复可追溯） | FK → orders(order_id) |
| remark | NVARCHAR(100) | 是 | NULL | — | 备注 | — |

样例元组：

| log_id | material_id | batch_id | change_type | quantity | change_time | employee_id | order_id | remark |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 1（绿妍茶叶） | NULL | 入库 | 4200.00 | 2026-09-01 09:00 | 3（周库管） | NULL | 初始入库 |
| 2 | 9（草莓果肉） | NULL | 入库 | 5000.00 | 2026-09-01 09:00 | 3（周库管） | NULL | 初始入库 |
| 3 | 10（葡萄果肉） | NULL | 入库 | 5500.00 | 2026-09-01 09:00 | 3（周库管） | NULL | 初始入库 |
| 4 | 18（椰浆） | NULL | 入库 | 6000.00 | 2026-09-01 09:00 | 3（周库管） | NULL | 初始入库 |
| 5 | 15（果葡糖浆） | NULL | 入库 | 5000.00 | 2026-09-10 10:30 | 3（周库管） | NULL | 补货入库（申请1） |
| 6 | 1（绿妍茶叶） | NULL | 入库 | 1500.00 | 2026-09-11 09:45 | 3（周库管） | NULL | 补货入库（申请4） |
| 7 | 16（黑糖珍珠） | NULL | 报损 | -20.00 | 2026-09-19 21:00 | 3（周库管） | NULL | 盘点差异报损 |
| 8 | 17（寒天晶球） | NULL | 盘点调整 | 15.00 | 2026-09-19 21:05 | 3（周库管） | NULL | 盘点盘盈调整 |
| 9 | 13（西柚果粒） | NULL | 报损 | -50.00 | 2026-09-20 18:00 | 2（林店员） | NULL | 临近保质期报损 |
| 10 | 9（草莓果肉） | 2 | 预扣 | -80.00 | 2026-09-21 10:28 | NULL | 1（20260921001） | 下单预扣 |
| 11 | 10（葡萄果肉） | NULL | 预扣 | -100.00 | 2026-09-21 10:45 | NULL | 2（20260921002） | 下单预扣 |
| 12 | 18（椰浆） | NULL | 预扣 | -60.00 | 2026-09-21 10:45 | NULL | 2（20260921002） | 下单预扣 |
| 13 | 6（千目抹茶粉） | NULL | 预扣 | -12.00 | 2026-09-21 11:35 | NULL | 4（20260921004） | 下单预扣 |
| 14 | 7（芝士奶盖粉） | 1 | 预扣 | -20.00 | 2026-09-21 11:35 | NULL | 4（20260921004） | 下单预扣 |
| 15 | 6（千目抹茶粉） | NULL | 恢复 | 12.00 | 2026-09-21 11:50 | NULL | 4（20260921004） | 取消订单恢复 |
| 16 | 7（芝士奶盖粉） | 1 | 恢复 | 20.00 | 2026-09-21 11:50 | NULL | 4（20260921004） | 取消订单恢复 |
| 17 | 1（绿妍茶叶） | NULL | 预扣 | -6.00 | 2026-09-21 12:30 | NULL | 8（20260921008） | 下单预扣 |
| 18 | 1（绿妍茶叶） | NULL | 恢复 | 6.00 | 2026-09-21 12:31 | NULL | 8（20260921008） | 付款失败取消恢复 |
| 19 | 9（草莓果肉） | 2 | 报损 | -120.00 | 2026-09-21 12:40 | 4（吴店员） | NULL | 开封超时未用完报损 |

### 2.9 订单 `orders`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| order_id | INT | 否 | 自增 | 正整数 | 订单编号（代理码） | **PK** |
| order_no | VARCHAR(20) | 否 | — | 形如 20260921001 | 订单业务编号 | UNIQUE（候选码） |
| pickup_no | VARCHAR(10) | 是 | NULL | 形如 A012 | 取餐号（到店，外卖为空） | UNIQUE（候选码，可空） |
| member_id | INT | 是 | NULL | 引用 member.member_id | 会员（非会员为空） | FK → member(member_id) |
| source | NVARCHAR(10) | 否 | '到店' | {到店, 外卖}（原三值，2026-09-30 收敛，见本文末尾补记） | 订单来源 | — |
| platform | NVARCHAR(10) | 是 | NULL | {美团, 饿了么} | 外卖平台（仅外卖） | — |
| platform_order_no | VARCHAR(40) | 是 | NULL | 外卖平台订单号 | 平台订单号（仅外卖） | UNIQUE（候选码，可空） |
| delivery_status | NVARCHAR(10) | 是 | NULL | {待配送, 配送中, 已送达} | 配送状态（仅外卖） | — |
| amount | DECIMAL(10,2) | 否 | 0.00 | ≥ 0 | 订单总金额（元） | — |
| payment_method | NVARCHAR(10) | 是 | NULL | {微信, 支付宝, 现金} | 支付方式（付款失败为空） | — |
| pay_time | DATETIME | 是 | NULL | — | 支付时间 | — |
| status | NVARCHAR(10) | 否 | '排队中' | {排队中, 制作中, 已完成, 已取消} | 订单状态 | — |
| order_time | DATETIME | 否 | GETDATE() | — | 下单时间 | — |
| make_start_time | DATETIME | 是 | NULL | — | 开始制作时间 | — |
| finish_time | DATETIME | 是 | NULL | — | 制作完成时间 | — |
| pickup_time | DATETIME | 是 | NULL | — | 取餐时间 | — |
| cancel_reason | NVARCHAR(50) | 是 | NULL | — | 取消原因 | — |
| cancel_time | DATETIME | 是 | NULL | — | 取消时间 | — |
| refund_amount | DECIMAL(10,2) | 是 | NULL | ≥ 0 | 退款金额（元，未退款为空） | — |
| remark | NVARCHAR(100) | 是 | NULL | — | 备注 | — |

样例元组（主信息）：

| order_id | order_no | pickup_no | member_id | source | platform | platform_order_no | delivery_status | amount | status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 20260921001 | A012 | 1（张三） | 到店 | NULL | NULL | NULL | 32.00 | 已完成 |
| 2 | 20260921002 | NULL | 2（李四） | 外卖 | 美团 | MT20260921002 | 已送达 | 64.00 | 已完成 |
| 3 | 20260921003 | A013 | 3（王五） | 到店 | NULL | NULL | NULL | 56.00 | 已完成 |
| 4 | 20260921004 | A014 | NULL | 到店 | NULL | NULL | NULL | 28.00 | 已取消 |
| 5 | 20260921005 | A015 | 2（李四） | 到店 | NULL | NULL | NULL | 50.00 | 制作中 |
| 6 | 20260921006 | NULL | 4（赵六） | 外卖 | 饿了么 | ELE20260921006 | 待配送 | 22.00 | 排队中 |
| 7 | 20260921007 | A016 | 3（王五） | 到店 | NULL | NULL | NULL | 18.00 | 排队中 |
| 8 | 20260921008 | A017 | NULL | 到店 | NULL | NULL | NULL | 25.00 | 已取消 |

样例元组（支付与时间线）：

| order_id | payment_method | pay_time | order_time | make_start_time | finish_time | pickup_time | cancel_reason | cancel_time | refund_amount |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 微信 | 2026-09-21 10:28 | 2026-09-21 10:27 | 2026-09-21 10:30 | 2026-09-21 10:33 | 2026-09-21 10:36 | NULL | NULL | NULL |
| 2 | 微信 | 2026-09-21 10:45 | 2026-09-21 10:44 | 2026-09-21 10:47 | 2026-09-21 10:52 | NULL | NULL | NULL | NULL |
| 3 | 支付宝 | 2026-09-21 11:10 | 2026-09-21 11:09 | 2026-09-21 11:12 | 2026-09-21 11:18 | 2026-09-21 11:22 | NULL | NULL | NULL |
| 4 | 微信 | 2026-09-21 11:35 | 2026-09-21 11:34 | NULL | NULL | NULL | 顾客等待过久取消 | 2026-09-21 11:50 | 28.00 |
| 5 | 现金 | 2026-09-21 12:02 | 2026-09-21 12:01 | 2026-09-21 12:05 | NULL | NULL | NULL | NULL | NULL |
| 6 | 微信 | 2026-09-21 12:15 | 2026-09-21 12:15 | NULL | NULL | NULL | NULL | NULL | NULL |
| 7 | 微信 | 2026-09-21 12:20 | 2026-09-21 12:20 | NULL | NULL | NULL | NULL | NULL | NULL |
| 8 | NULL | NULL | 2026-09-21 12:30 | NULL | NULL | NULL | 付款失败 | 2026-09-21 12:30 | NULL |

> 订单 8 演示 5.3 付款失败：未收款（`payment_method`/`pay_time` 为空）即置为“已取消”，无退款金额，并恢复已预扣库存（见 `inventory_log` 第 17、18 行）。

### 2.10 订单明细 `order_item`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| order_item_id | INT | 否 | 自增 | 正整数 | 明细编号 | **PK** |
| order_id | INT | 否 | — | 引用 orders.order_id | 所属订单 | FK → orders(order_id) |
| product_id | INT | 否 | — | 引用 product.product_id | 商品 | FK → product(product_id) |
| quantity | INT | 否 | 1 | > 0 | 数量 | — |
| unit_price | DECIMAL(10,2) | 否 | — | ≥ 0 | 下单时单价快照（含规格/加料加价） | — |
| customization | NVARCHAR(100) | 是 | NULL | 杯型/温度/甜度的组合 | 定制信息（如“中杯·少冰·半糖”） | — |

样例元组：

| order_item_id | order_id | product_id | quantity | unit_price | customization |
| --- | --- | --- | --- | --- | --- |
| 1 | 1（20260921001） | 1（芝芝莓莓） | 1 | 32.00 | 中杯·少冰·半糖 |
| 2 | 2（20260921002） | 2（多肉葡萄） | 1 | 32.00 | 大杯·少冰·全糖 |
| 3 | 2（20260921002） | 3（多肉芒芒甘露） | 1 | 32.00 | 中杯·去冰·半糖 |
| 4 | 3（20260921003） | 4（多肉桃桃） | 2 | 28.00 | 中杯·正常冰·三分糖 |
| 5 | 4（20260921004） | 10（三倍厚抹） | 1 | 28.00 | 中杯·热·无糖 |
| 6 | 5（20260921005） | 5（芝芝绿妍） | 1 | 25.00 | 中杯·少冰·半糖 |
| 7 | 5（20260921005） | 9（黑糖波波奶茶） | 1 | 25.00 | 大杯·热·全糖 |
| 8 | 6（20260921006） | 9（黑糖波波奶茶） | 1 | 22.00 | 中杯·少冰·全糖 |
| 9 | 7（20260921007） | 8（茉莉初雪） | 1 | 18.00 | 中杯·去冰·半糖 |
| 10 | 8（20260921008） | 5（芝芝绿妍） | 1 | 25.00 | 中杯·少冰·全糖 |

> 校验：订单金额 = 各明细之和。如订单 2 = 32.00 + 32.00 = 64.00；订单 5 = 25.00 + 25.00 = 50.00；订单 3 = 2×28.00 = 56.00。

### 2.11 会员 `member`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| member_id | INT | 否 | 自增 | 正整数 | 会员编号 | **PK** |
| phone | VARCHAR(11) | 否 | — | 11 位手机号 | 手机号 | UNIQUE（候选码） |
| member_name | NVARCHAR(30) | 是 | NULL | — | 会员姓名 | — |
| points | INT | 否 | 0 | ≥ 0 | 累计积分（消费 1 元累计 1 分） | — |
| register_time | DATETIME | 否 | GETDATE() | — | 注册时间 | — |

样例元组：

| member_id | phone | member_name | points | register_time |
| --- | --- | --- | --- | --- |
| 1 | 13800000001 | 张三 | 320 | 2026-09-01 10:00 |
| 2 | 13800000002 | 李四 | 580 | 2026-09-05 14:30 |
| 3 | 13800000003 | 王五 | 56 | 2026-09-10 09:00 |
| 4 | 13800000004 | 赵六 | 0 | 2026-09-18 16:20 |

> 订单需“已完成”后才按金额累计积分；赵六的订单 6 仍在排队，故积分为 0。

### 2.12 员工 `employee`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| employee_id | INT | 否 | 自增 | 正整数 | 员工编号（代理码） | **PK** |
| employee_code | VARCHAR(20) | 否 | — | 形如 E001 | 员工业务编号 | UNIQUE（候选码） |
| employee_name | NVARCHAR(30) | 否 | — | 非空字符串 | 员工姓名 | — |
| role | NVARCHAR(10) | 否 | — | {店长, 店员, 库管员} | 岗位角色 | — |
| account_status | NVARCHAR(10) | 否 | '正常' | {正常, 停用} | 账号状态 | — |
| phone | VARCHAR(11) | 是 | NULL | 11 位手机号 | 联系电话 | UNIQUE（候选码，可空） |

样例元组：

| employee_id | employee_code | employee_name | role | account_status | phone |
| --- | --- | --- | --- | --- | --- |
| 1 | E001 | 陈店长 | 店长 | 正常 | 13900000001 |
| 2 | E002 | 林店员 | 店员 | 正常 | 13900000002 |
| 3 | E003 | 周库管 | 库管员 | 正常 | 13900000003 |
| 4 | E004 | 吴店员 | 店员 | 正常 | 13900000004 |
| 5 | E005 | 郑库管 | 库管员 | 停用 | 13900000005 |

### 2.13 补货申请 `restock_request`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| request_id | INT | 否 | 自增 | 正整数 | 申请编号 | **PK** |
| material_id | INT | 否 | — | 引用 material.material_id | 补货原料 | FK → material(material_id) |
| quantity | DECIMAL(10,2) | 否 | — | > 0 | 申请补货数量 | — |
| applicant_id | INT | 否 | — | 引用 employee.employee_id | 申请人（库管员） | FK → employee(employee_id) |
| reviewer_id | INT | 是 | NULL | 引用 employee.employee_id | 审核人（店长） | FK → employee(employee_id) |
| status | NVARCHAR(10) | 否 | '待审核' | {待审核, 已通过, 已驳回} | 审核状态 | — |
| apply_time | DATETIME | 否 | GETDATE() | — | 申请时间 | — |
| review_time | DATETIME | 是 | NULL | — | 审核时间 | — |

样例元组：

| request_id | material_id | quantity | applicant_id | reviewer_id | status | apply_time | review_time |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 15（果葡糖浆） | 5000.00 | 3（周库管） | 1（陈店长） | 已通过 | 2026-09-10 09:30 | 2026-09-10 10:00 |
| 2 | 7（芝士奶盖粉） | 2000.00 | 3（周库管） | NULL | 待审核 | 2026-09-20 14:00 | NULL |
| 3 | 9（草莓果肉） | 3000.00 | 3（周库管） | 1（陈店长） | 已驳回 | 2026-09-18 11:00 | 2026-09-18 15:30 |
| 4 | 1（绿妍茶叶） | 1500.00 | 3（周库管） | 1（陈店长） | 已通过 | 2026-09-11 09:00 | 2026-09-11 09:30 |

### 2.14 补货入库记录 `restock_record`

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| record_id | INT | 否 | 自增 | 正整数 | 记录编号 | **PK** |
| request_id | INT | 否 | — | 引用 restock_request.request_id | 对应补货申请 | FK → restock_request(request_id) |
| material_id | INT | 否 | — | 引用 material.material_id | 入库原料 | FK → material(material_id) |
| quantity | DECIMAL(10,2) | 否 | — | > 0 | 实际入库数量 | — |
| operator_id | INT | 否 | — | 引用 employee.employee_id | 入库操作员（库管员） | FK → employee(employee_id) |
| in_time | DATETIME | 否 | GETDATE() | — | 入库时间 | — |

样例元组：

| record_id | request_id | material_id | quantity | operator_id | in_time |
| --- | --- | --- | --- | --- | --- |
| 1 | 1（申请1） | 15（果葡糖浆） | 5000.00 | 3（周库管） | 2026-09-10 10:30 |
| 2 | 4（申请4） | 1（绿妍茶叶） | 1500.00 | 3（周库管） | 2026-09-11 09:45 |

> 只有“已通过”的补货申请才会产生入库记录；申请 2 待审核、申请 3 已驳回，故无对应入库记录。

### 2.15 商品规格定价 `product_spec_price`（新增）

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| price_id | INT | 否 | 自增 | 正整数 | 定价编号 | **PK** |
| product_id | INT | 否 | — | 引用 product.product_id | 商品 | FK → product(product_id) |
| option_id | INT | 否 | — | 引用 option.option_id | 规格选项 | FK → option(option_id) |
| price_adjust | DECIMAL(10,2) | 否 | 0.00 | ≥ 0 | 该商品在该选项上的加价（元） | (product_id, option_id) 复合候选码 |

样例元组：

| price_id | product_id | option_id | price_adjust |
| --- | --- | --- | --- |
| 1 | 1（芝芝莓莓） | 2（大杯） | 4.00 |
| 2 | 5（芝芝绿妍） | 2（大杯） | 2.00 |
| 3 | 8（茉莉初雪） | 2（大杯） | 2.00 |
| 4 | 9（黑糖波波奶茶） | 2（大杯） | 3.00 |

> 真实门店的大杯加价按商品不同（果茶 +4、纯茶 +2）。本表只存“与默认值不同”的商品级覆盖：某商品某选项若在本表中有行，则采用本表的 `price_adjust`，否则回落到 `option.price_adjust` 默认值（大杯默认 +3）。样例中商品 6、7 的芝芝系列未列出，按默认 +3 处理。

### 2.16 原料批次 `material_batch`（新增）

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| batch_id | INT | 否 | 自增 | 正整数 | 批次编号 | **PK** |
| material_id | INT | 否 | — | 引用 material.material_id | 原料 | FK → material(material_id) |
| batch_no | VARCHAR(30) | 否 | — | 形如 B20260921009 | 批次号 | UNIQUE（候选码） |
| in_quantity | DECIMAL(10,2) | 否 | — | > 0 | 入库数量 | — |
| remaining_quantity | DECIMAL(10,2) | 否 | 0 | ≥ 0 | 剩余数量 | — |
| in_time | DATETIME | 否 | GETDATE() | — | 入库时间 | — |
| opened_time | DATETIME | 是 | NULL | — | 开封时间（未开封为空） | — |
| expire_time | DATETIME | 否 | — | — | 可用截止时间（未开封按保质期，开封后按开封效期收窄） | — |
| status | NVARCHAR(10) | 否 | '在库' | {在库, 已开封, 已用完, 已报损} | 批次状态 | — |

样例元组：

| batch_id | material_id | batch_no | in_quantity | remaining_quantity | in_time | opened_time | expire_time | status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 7（芝士奶盖粉） | B20260910007 | 260.00 | 260.00 | 2026-09-10 09:00 | 2026-09-21 08:00 | 2026-09-21 12:00 | 已开封 |
| 2 | 9（草莓果肉） | B20260919009 | 4000.00 | 1800.00 | 2026-09-19 08:00 | 2026-09-21 08:30 | 2026-09-21 12:30 | 已开封 |
| 3 | 9（草莓果肉） | B20260921009 | 3000.00 | 3000.00 | 2026-09-21 07:30 | NULL | 2026-09-24 07:30 | 在库 |
| 4 | 16（黑糖珍珠） | B20260921016A | 3080.00 | 3080.00 | 2026-09-21 07:00 | NULL | 2026-09-22 07:00 | 在库 |
| 5 | 16（黑糖珍珠） | B20260921016B | 600.00 | 120.00 | 2026-09-21 07:00 | 2026-09-21 09:00 | 2026-09-21 11:00 | 已开封 |
| 6 | 8（鲜牛乳） | B20260921008 | 15000.00 | 12000.00 | 2026-09-21 07:00 | 2026-09-21 07:30 | 2026-09-21 11:30 | 已开封 |

> 样例列出 4 种原料当前在库的全部批次，可核对 `Σ(remaining_quantity) = inventory.quantity`：芝士奶盖粉 260 = 260；草莓果肉 1800+3000 = 4800；黑糖珍珠 3080+120 = 3200；鲜牛乳 12000 = 12000。
>
> 批次 2（草莓果肉）开封后 4 小时的效期在 12:30 到点，而 12:40 才做报损，因此记为超时报损（`loss_record` 第 3 条）。

### 2.17 损耗报损记录 `loss_record`（新增）

| 字段 | 类型 | 空 | 默认 | 域 | 含义 | 键 |
| --- | --- | --- | --- | --- | --- | --- |
| loss_id | INT | 否 | 自增 | 正整数 | 报损编号 | **PK** |
| material_id | INT | 否 | — | 引用 material.material_id | 原料 | FK → material(material_id) |
| batch_id | INT | 是 | NULL | 引用 material_batch.batch_id | 批次（未启用批次管理为空） | FK → material_batch(batch_id) |
| quantity | DECIMAL(10,2) | 否 | — | > 0 | 报损数量 | — |
| loss_type | NVARCHAR(10) | 否 | — | {过期, 破损, 制作损耗, 盘点差异, 操作失误} | 损耗类型 | — |
| reason | NVARCHAR(100) | 是 | NULL | — | 报损说明 | — |
| loss_amount | DECIMAL(10,2) | 否 | 0.00 | ≥ 0 | 报损金额（元） | — |
| handler_id | INT | 否 | — | 引用 employee.employee_id | 经办人 | FK → employee(employee_id) |
| approver_id | INT | 是 | NULL | 引用 employee.employee_id | 复核人（待复核为空） | FK → employee(employee_id) |
| loss_time | DATETIME | 否 | GETDATE() | — | 报损时间 | — |

样例元组：

| loss_id | material_id | batch_id | quantity | loss_type | reason | loss_amount | handler_id | approver_id | loss_time |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 13（西柚果粒） | NULL | 50.00 | 过期 | 临近保质期未售完，报损处理 | 70.00 | 2（林店员） | 3（周库管） | 2026-09-20 18:00 |
| 2 | 16（黑糖珍珠） | NULL | 20.00 | 盘点差异 | 盘点实际少于账面，按差异报损 | 18.00 | 3（周库管） | 1（陈店长） | 2026-09-19 21:00 |
| 3 | 9（草莓果肉） | 2 | 120.00 | 过期 | 开封超过 4 小时未用完 | 180.00 | 4（吴店员） | NULL | 2026-09-21 12:40 |

> `loss_amount` = 报损数量 × `material.cost_price`：50×1.40 = 70.00；20×0.90 = 18.00；120×1.50 = 180.00。台账用于计算损耗率（某类原料报损量/领用量）。

## 3. 表间关系与外码汇总

| 子表 | 外码字段 | 引用 | 关系 |
| --- | --- | --- | --- |
| product | category_id | category(category_id) | 分类 1—N 商品 |
| option | spec_id | spec(spec_id) | 规格 1—N 选项 |
| product_spec_price | product_id | product(product_id) | 商品 1—N 规格定价 |
| product_spec_price | option_id | option(option_id) | 选项 1—N 规格定价 |
| recipe | product_id | product(product_id) | 商品 1—N 配方 |
| recipe | material_id | material(material_id) | 原料 1—N 配方 |
| inventory | material_id | material(material_id) | 原料 1—1 库存 |
| material_batch | material_id | material(material_id) | 原料 1—N 批次 |
| inventory_log | material_id | inventory(material_id) | 库存 1—N 变动 |
| inventory_log | batch_id | material_batch(batch_id) | 批次 1—N 变动（可空） |
| inventory_log | employee_id | employee(employee_id) | 员工 1—N 变动（可空） |
| inventory_log | order_id | orders(order_id) | 订单 1—N 变动（可空） |
| loss_record | material_id | material(material_id) | 原料 1—N 报损 |
| loss_record | batch_id | material_batch(batch_id) | 批次 1—N 报损（可空） |
| loss_record | handler_id | employee(employee_id) | 员工 1—N 报损经办 |
| loss_record | approver_id | employee(employee_id) | 员工 1—N 报损复核（可空） |
| orders | member_id | member(member_id) | 会员 1—N 订单（可空） |
| order_item | order_id | orders(order_id) | 订单 1—N 明细 |
| order_item | product_id | product(product_id) | 商品 1—N 明细 |
| restock_request | material_id | material(material_id) | 原料 1—N 补货申请 |
| restock_request | applicant_id | employee(employee_id) | 员工 1—N 申请 |
| restock_request | reviewer_id | employee(employee_id) | 员工 1—N 审核（可空） |
| restock_record | request_id | restock_request(request_id) | 补货申请 1—N 入库记录 |
| restock_record | material_id | material(material_id) | 原料 1—N 入库记录 |
| restock_record | operator_id | employee(employee_id) | 员工 1—N 入库 |

## 4. 设计说明

- **主码 / 候选码**：主码统一用自增整型代理码 `*_id`；有业务唯一含义的字段（商品编号 `product_code`、订单号 `order_no`、手机号 `phone` 等）标注为候选码（UNIQUE），保证非空且唯一。`recipe`、`option`、`product_spec_price` 用复合候选码表达“一个商品对一种原料只有一条配方”“同一规格下选项名不重复”“一个商品在一个选项上只有一条定价”。
- **外码**：把表与表联系起来，均引用被引用表的主码；业务上可空的外码（如非会员订单的 `member_id`、系统预扣的 `employee_id`）允许 NULL。
- **库存语义**：下单时“预扣”库存（`inventory_log.change_type='预扣'`，数量为负），取消订单时“恢复”（数量为正），与第一周业务规则 7 一致。`inventory_log` 通过可空的 `order_id` 把库存变动和具体订单关联起来，可追溯到“哪一单扣了哪些原料”。
- **规格与加料**：`spec` + `option` 是参考数据，温度/甜度/加料全店统一加价，杯型加价因商品而异，用 `product_spec_price` 覆盖 `option.price_adjust` 的默认值。顾客实际选择记录在 `order_item.customization`，并把加价计入 `order_item.unit_price` 快照，保证历史订单金额不随菜单改价而变。
- **取餐号与排队**：`orders.pickup_no` 是当日到店的取餐序号，叫号屏据此播报；“前面还有 x 杯”= 比该订单更早下单且尚未完成的订单数，直接查询 `orders` 即可得到，无需额外字段。
- **支付与时间线**：`payment_method` / `pay_time` 记录收款方式与时间；`make_start_time` / `finish_time` / `pickup_time` 支撑制作时长、排队等待时长统计。系统不保留“未付款”状态，付款失败时订单直接置为“已取消”（`payment_method`、`pay_time` 为空），并恢复已预扣库存。
- **取消与退款**：`cancel_reason`、`cancel_time`、`refund_amount` 记录取消原因、时间与退款金额，区分“付款后取消并退款”（订单 4）和“付款失败直接取消”（订单 8）两种情况。
- **外卖订单**：不单独建外卖平台表，`orders` 上用 `source` 区分到店/外卖，用 `platform` 记录美团/饿了么，并记录 `platform_order_no`、`delivery_status`；系统不管理外卖平台内部配送与结算流程。外卖单不占用 `pickup_no`。
  > 平台在此**只作取值**、不作实体：本系统只需回答"这单从哪个平台来"，不记录平台自身的属性（对接人、合作状态、佣金结算等），平台也不随门店业务增删，因此用枚举列 `{美团, 饿了么}` 比单建一张平台表更贴合范围（见第一周 §2.2、§7.2 与规则 11）。若日后要维护平台档案，再抽成独立表并用外码引用即可。
- **批次与效期**：`material` 用“未开封保质期（天）”和“开封后可用时长（小时）”两个维度描述效期；`material_batch` 记录每个在库批次的入库时间、开封时间和实际可用截止时间 `expire_time`，支持先进先出（FIFO）/先失效先出（FEFO），并在临近效期时优先出库或促销。
- **损耗台账**：`loss_record` 记录报损/损耗的业务明细（类型、原因、经办与复核人、金额），`inventory_log` 只负责库存数量的增减；两者通过 `material_id` / `batch_id` 对应，既不重复记账，又能算出损耗率用于考核。
- **统计类数据**：第一周提到的“营业额（每日销售总额、每个商品的订单总额、原材料消耗）”属于统计结果，不单独建表，第四周用视图和查询从订单、订单明细、库存流水中汇总产出，避免与流水数据重复存储造成不一致。
- **积分**：会员积分在订单变为“已完成”后按消费金额累计（样例按 1 元 = 1 分简化），排队中/已取消的订单不计分。

---

## 5. 补记：`orders.source` 于 2026-09-30 收敛为两值

本文档第二周定案时 `orders.source` 取三值 `{到店, 自提, 外卖}`（§2.9 的 `source` 行）。第三周实现时收敛为两值 `{到店, 外卖}`，本文已按新值同步：§1 表清单第 9 行、§2.9 的 `source` 域与样例元组第 7 行、§4 设计说明的「取餐号与排队」「外卖订单」两条。

收敛不丢信息，理由：在本库里「到店」与「自提」由约束定义得**完全同构** —— 第三周原先那条 `CK_orders_channel` 就把两者写在同一个分支里，到店单与自提单的四个渠道字段取值要求逐字相同（`platform`、`platform_order_no`、`delivery_status` 全为 NULL，`pickup_no` 非空）。多出来的那个取值不承载任何额外信息，却要在枚举、约束、样例数据、验证查询里各维护一遍。完整理由见 `week3/数据库说明.md` 第六节第 7 条。

**这是对第二周定案的一处修改，不是笔误，也不是实现走样。** `week2-两版对照与合并建议.md` 第六节曾把「乙版缺自提」列为 B 版待修项，该条已随之作废，那份文档内也已就地标注。第三周样例数据中原本标「自提」的 9 单并入「到店」，按来源分组的计数为 **到店 32 / 外卖 10**。
