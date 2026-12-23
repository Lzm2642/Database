# ER 图（文字稿 + 图例 + 绘制指引）· v0.2

> **用途**：交付物 ① 的**绘图依据与校对稿**。v0.2可编辑源文件见 `../week6/喜茶门店管理系统ER图-v0.2.drawio`；同目录旧源保留为v0.1快照
> （用 draw.io 桌面版或 https://app.diagrams.net 打开拖拽调整），导出 PNG / PDF 即交付物 ① 的清晰图。
> 实体、属性、标识全部取自 `现有设计整理与实体清单.md`（§五），连线与基数取自
> `业务规则与映射清单.md`（§一）。

---

## 一、图例（统一表示法）

计数口径：19实体、26业务联系对应28条实际外码连线。规格加价与配方两组M:N各用两侧连线表示，
不是“额外两条图例边”。8个可空外码对应8条虚线，另有商品侧0..N可选参与的一条虚线，
故源文件实际9条虚线；该商品—明细外键本身仍为非空。不能把虚线数直接等同于可空外码数。


| 图形 | 含义 | 本文用法 |
| --- | --- | --- |
| 实线矩形（蓝） | **强实体** | `category`、`spec`、`material`、`product`、`member`、`employee`、`orders`、`material_batch`、`restock_request`、`restock_record`、`loss_record`、`inventory_log`、`supplier` |
| 内双框矩形（红） | **弱实体**（标识依赖父实体） | `option`（依赖 `spec`） |
| 橘色矩形 | **关联实体**（M:N 落地的中间实体） | `order_item`、`recipe`、`product_spec_price`、`material_supplier` |
| 绿色矩形 | 扩展 / 1:1 附属实体 | `inventory`（依附 `material`，1:1） |
| 矩形内下画横线 | **主标识** | 各表 `*_id`（`material_id` 兼 `inventory` 标识） |
| 属性（可缩略） | 矩形内列出关键属性 | 见 §二 |
| ——||—— | 1:N（`||` 端为“1”，`|○` 段为“N”） | 分类—商品 等 |
| ——○—— | 1:1 | `material`—`inventory` |
| ◇—◇ | M:N（两侧多对多） | `product`—`option`、`product`—`material` |
| 空心小圆（留白圈） | **可选参与**（0..1 / 0..N） | 见 §三 可空外码 |
| 实心小圆 / 双线 | **总参与**（必须） | order_item 必挂订单、option 必属维度 等 |
| 虚线 | 库中为**可空外码 / 可选参与** | 散客、审核人、自动流水 等 |

> 具体图形的画法以你使用的软件为准（draw.io 的 `ERone`/`ERmany` 箭头、Chen 表示法的双矩形/菱形）；
> **图例必须画在图边**，且与图内容一一对应。

---

## 二、实体框内容（19 个，v0.2 新增 supplier / material_supplier）

| 实体（表） | 类型 | 标识（下画线） | 图中列出的关键属性 |
| --- | --- | --- | --- |
| 商品分类(`category`) | 强 | `category_id` | `category_name` |
| 规格维度(`spec`) | 强 | `spec_id` | `spec_name` |
| 原材料(`material`) | 强 | `material_id` | `material_code`、`material_name`、`unit`、`cost_price` |
| 商品(`product`) | 强 | `product_id` | `product_code`、`product_name`、`price`、`status` |
| 会员(`member`) | 强 | `member_id` | `phone`(候选)、`member_name`、`points` |
| 员工(`employee`) | 强 | `employee_id` | `employee_code`(候选)、`employee_name`、`role` |
| 订单(`orders`) | 强 | `order_id` | `order_no`(候选)、`source`、`status`、`amount` |
| 原料批次(`material_batch`) | 强 | `batch_id` | `batch_no`(候选)、`remaining_quantity`、`expire_time` |
| 库存(`inventory`) | 1:1 附属 | `material_id`（兼） | `quantity`、`safety_stock`、`storage_location` |
| 库存流水(`inventory_log`) | 事件 | `log_id` | `change_type`、`quantity`、`change_time` |
| 损耗报损(`loss_record`) | 事件 | `loss_id` | `loss_type`、`quantity`、`loss_amount` |
| 补货申请(`restock_request`) | 事件 | `request_id` | `status`、`quantity`、`apply_time` |
| 补货入库记录(`restock_record`) | 事件 | `record_id` | `quantity`、`in_time` |
| 供应商(`supplier`) | 强 | `supplier_id` | `supplier_code`(候选)、`supplier_name`、`contact_person`、`phone`、`address` |
| 原料供应关系(`material_supplier`) | **关联实体** | `ms_id`；业务标识 `(material_id, supplier_id)` | `supply_price`、`min_order_qty` |
| 规格选项(`option`) | **弱实体** | `option_id`；业务标识 `(spec_id, option_name)` | `option_name`、`price_adjust` |
| 订单明细(`order_item`) | **关联实体** | `order_item_id` | `quantity`、`unit_price`、`customization` |
| 商品配方(`recipe`) | **关联实体** | `recipe_id`；业务标识 `(product_id, material_id)` | `quantity` |
| 商品规格定价(`product_spec_price`) | **关联实体** | `price_id`；业务标识 `(product_id, option_id)` | `price_adjust` |

---

## 三、连线表（26 条联系，v0.2 新增 3 条）

| 连线 | 基数 | 参与 | 库中落地 | 图例画法 |
| --- | --- | --- | --- | --- |
| 分类 — 商品 | 1:N | 商品总参与 | `FK_product_category` | 实线，`||` 在分类侧 |
| 维度 — 选项 | 1:N | 选项总参与（弱实体） | `FK_option_spec` | 双线到弱实体框 |
| 商品 — 规格加价 | M:N | 双侧 0..N | 关联 `product_spec_price` | ◇—◇，关联实体入图 |
| 商品 — 原材料（配方） | M:N | 双侧 0..N | 关联 `recipe` | ◇—◇，关联实体入图 |
| 订单 — 订单明细 | 1:N | **1..N（业务要求，DB 未强制）** | `FK_order_item_order` | 实线 + 注记「≥1 业务」 |
| 商品 — 订单明细 | 1:N | 商品 0..N | `FK_order_item_product` | 实线 |
| 会员 — 订单 | 1:N | 订单 0..1（散客可空） | `FK_orders_member`（可空） | **虚线**，订单侧空圈 |
| 员工 — 补货申请（申请人） | 1:N | 申请总参与 | `FK_..._applicant` | 实线 |
| 员工 — 补货申请（审核人） | 1:N | 0..1（待审核） | `FK_..._reviewer`（可空） | **虚线** |
| 员工 — 补货入库记录 | 1:N | 记录总参与 | `FK_..._operator` | 实线 |
| 员工 — 损耗（经办） | 1:N | 报损总参与 | `FK_..._handler` | 实线 |
| 员工 — 损耗（审批） | 1:N | 0..1 且≠经办 | `FK_..._approver`（可空） | **虚线** |
| 员工 — 库存流水 | 1:N | 0..1（自动流水） | `FK_..._employee`（可空） | **虚线** |
| 原材料 — 库存 | **1:1** | 目标全参与（DB 未强制） | `FK_inventory_material`（外码兼主码） | 双圆线 1:1 |
| 原材料 — 原料批次 | 1:N | 批次总参与 | `FK_material_batch_material` | 实线 |
| 原材料 — 补货申请 | 1:N | 申请总参与 | `FK_restock_request_material` | 实线 |
| 原材料 — 补货入库记录 | 1:N | 记录总参与 | `FK_restock_record_material` | 实线 |
| 原材料 — 原料供应关系 | 1:N | 关系总参与 | `FK_ms_material` | 实线，`||` 在原材料侧 |
| 供应商 — 原料供应关系 | 1:N | 关系总参与 | `FK_ms_supplier` | 实线，`||` 在供应商侧 |
| 供应商 — 补货入库记录 | 1:N | 记录 0..1（历史行可空） | `FK_restock_record_supplier`（可空） | **虚线** |
| 原材料 — 损耗报损 | 1:N | 报损总参与 | `FK_loss_record_material` | 实线 |
| 库存 — 库存流水 | 1:N | 流水总参与 | `FK_inventory_log_inventory` | 实线 |
| 批次 — 库存流水 | 1:N | 0..1（不挂批次的调整） | `FK_inventory_log_batch`（可空） | **虚线** |
| 批次 — 损耗报损 | 1:N | 0..1 | `FK_loss_record_batch`（可空） | **虚线** |
| 订单 — 库存流水 | 1:N | 0..1（预扣/恢复必挂单） | `FK_inventory_log_order`（可空）+ CHECK | **虚线** |
| 补货申请 — 补货入库记录 | 1:N | 记录总参与 | `FK_restock_record_request` | 实线 |

**画线注意**（对应「提示与常见问题」）：
1. **4 张表不是「一个实体」**：`option`(弱)、`order_item`/`recipe`/`product_spec_price`(关联实体)。M:N 一律画**关联实体**进图，不要画成纯菱形「多对多」连线。
2. `inventory` 与 `material` 是 **1:1**，别画成 1:N。
3. **每条虚线都源自一个可空外码**，共 8 条（散客 / 审核 / 审批 / 两个 batch / 自动流水 / 非预扣流水 / 采购来源），图上一一对应。
4. `orders—order_item` 的 **1..N** 是业务规则，在连线上加一行注解「≥1 明细（业务要求，DB 未强制）」，体现「区分数据库约束与业务要求」。

---

## 四、绘制与导出步骤

1. 打开 `喜茶门店管理系统ER图.drawio`（`app.diagrams.net` → File → Open 或拖入编辑器）。
2. 检查三大色块（蓝=强实体、红=弱实体、橘=关联实体、绿=1:1）与图例一致；拖拽摆位让连线最短。
3. 逐条核对 §三 连线表：基数箭头、是否虚线、注记「≥1 明细」。
4. 加标题与图例块，导出：`File → Export → PNG`（建议缩放 200% / 300%，透明底或白底）与 PDF，命名
   `ER图-v0.2.png` / `ER图-v0.2.pdf`，随本目录交付。
5. 交叉复核人：**王鹏杰**核对实体 / 属性 / 标识，**黎子木**核对基数 / 参与 / 外码映射（`第五周任务分工.md` §三）。

---

*本文 + `喜茶门店管理系统ER图.drawio` 构成交付物 ①（可编辑源 + 文字稿），导出图作为提交附件。*