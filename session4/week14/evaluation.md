# 第 14 周 · 两轮 SQL 人工检查与评估报告

> 负责人：陈建宇（第三棒）　范围：C1 逐题人工检查与测试库执行、C2 首轮问题类型归纳、C3 两轮对比统计、C4 报告与归档。
> 输入：黎子木的 15 题（`questions.json`、`expected_checks.*`、`schema_context.md`）；王鹏杰的提示模板（`prompts/prompt_v1.md`、`prompt_v2.md`）与两轮生成产物（`output/round1/`、`output/round2/`）。
> 配套文件：`results.csv`（逐题结构化结果）、`screenshots/`（代表截图）、`第14周结果/`（证据 JSON 与复现说明）。

## 一、环境、步骤与判定口径

| 项 | 内容 |
| --- | --- |
| 测试库 | `HeyTeaStoreDB_W2Test_41b915a8880a`（一次性，执行完已删除；由 `session3/week12/tools/verify_week12.py` 以 `W12_KEEP_DB=1 W12_SKIP_PYTEST=1` 新建，31 个 SQL 步骤的退出码均为 0，另有 1 项正式库状态比对通过，见 `第14周结果/build-database.json`） |
| 实例 / 版本 | `lpc:.\SQLEXPRESS` / Microsoft SQL Server 2025 (RTM) - 17.0.1000.7 (X64)；排序规则 Chinese_PRC_CI_AS |
| 执行方式 | `tools/eval_rounds.py`：临时只读用户 `w14_eval_ro`（仅 8 张业务表 SELECT）+ SERIALIZABLE + 结束整体 ROLLBACK；模型原文不做任何改写 |
| 第一轮 | `output/round1/20261215T143507Z-e379e911/`，prompt v1（sha256 `804d84e7ca72eab0…`） |
| 第二轮 | `output/round2/20261215T143859Z-752bd8c3/`，prompt v2（sha256 `5ae0900b6de091a5…`），baseline = 第一轮 |
| 模型与参数 | `qwen2.5-3b-instruct-q4_k_m`，temperature = 0，max_tokens = 1536，两轮一致（`actual_models` 也是同一名称） |
| 参考 SQL | `expected_checks.sql`（sha256 `54c4c44ee45317d0…`），与两轮同库、同连接、同一次执行 |
| 静态只读检查 | 30 条原文各含一条查询，未发现写操作、DDL 或存储过程调用。首轮 Q13 含代码围栏，直接执行报错（见 `第14周结果/execution-evidence.json` 的 `static_read_only`、`statement_count`） |

**判定口径**（与 `第14周结果/judgments.json` 一致）：

1. **可执行**：模型原文直接执行成功即为可执行。代码围栏、多余文字、错误列名都不替它修，修了才算的说法不采用。
2. **正确**：按题意判断，必须同时满足表/字段归属正确、连接正确、筛选与日期边界正确、聚合粒度正确、排序/Top N 正确；允许同义别名、等价的展示形式、题目未指定的行序。对“快照上碰巧一致、换合法数据就错”的（Q10、Q12）判错，用只读 CTE 造边界反例验证（见第五节）。
3. **问题类型**（多标签，第一个为主类型）：字段/表名错误、连接条件遗漏或错误、聚合/统计口径错误、日期边界错误、SQL Server 语法错误、结果重复或粒度错误、业务含义理解错误、其他。
4. **两轮对比**：改进＝错→对；退化＝对→错；保持正确＝对→对；持续错误＝错→错。

## 二、两轮总览（C3）

| 指标 | 第一轮（prompt v1） | 第二轮（prompt v2） |
| --- | ---: | ---: |
| 收到非空原文 | 15/15 | 15/15 |
| 直接执行成功 | **11/15** | **11/15** |
| 业务正确 | **9/15** | **6/15** |
| 可执行但业务不符 | 2（Q08、Q09） | 5（Q03、Q07、Q09、Q10、Q12） |
| 改进（错→对） | — | **2**（Q08、Q13） |
| 退化（对→错） | — | **5**（Q03、Q04、Q06、Q07、Q10） |
| 保持正确（对→对） | — | 4（Q01、Q02、Q11、Q14） |
| 持续错误（错→错） | — | 4（Q05、Q09、Q12、Q15） |

**一句话结论**：第二轮的可执行数与首轮相同（都是 11/15），但业务正确数从 9 降到 6；并且两轮各自都有“能执行但业务不符”的题（首轮 2 题、二轮 5 题）——**只看执行率会高估模型**。第二版提示在三道题上看到明确改善（Q08 的 LEFT JOIN、Q13 的围栏与按渠道求均值、Q12 的列名与连接——但 Q12 边界仍错），却让 5 道首轮正确的题在改版后出错。

### 2.1 退化案例逐题解释（首轮对、二轮错）

| 题号 | 首轮为什么对 | 二轮为什么错 | 主类型 |
| --- | --- | --- | --- |
| Q03 | 按 `o.order_no` 筛选，用 `oi.unit_price` 算明细金额 → 2 行正确 | 把业务单号写成 `o.order_id = 20260921002`（主键只到 42）→ 0 行；单价换成现价 `p.price`（P002 现价 29.00≠成交价 32.00） | 业务含义理解错误 |
| Q04 | `LEFT JOIN member` + `m.member_name` + `o.order_no` → 李四/580 | 选了不存在的 `o.member_name`（207），筛选键也用错 | 字段/表名错误 |
| Q06 | 连了 `order_item`，`SUM(oi.quantity)` → 5 行正确 | 跳过 `order_item`，写 `o.product_id`、`SUM(o.quantity)`（orders 无这两列，207） | 字段/表名错误 |
| Q07 | 直接按 `orders.source` 分组 → 到店 26/1666、外卖 9/565 | 多连了 `member` 且是 INNER JOIN，丢掉 11 笔非会员已完成单 → 18/1143、6/333 | 连接条件遗漏或错误 |
| Q10 | `LEFT JOIN ... AND status='已完成'` + `IS NULL` → 语义正确 | 去掉状态条件改成 `COUNT(o.order_id)=0`，只能找“没有任何订单”的会员；边界反例漏人 | 业务含义理解错误 |

**共性**：五题都是“**规则变多以后，模型没有持续跟踪字段属于哪张表**”——Q03 把两种“订单号”混掉，Q04 把 `member_name` 挂到 orders，Q06 把 orders 当明细表，Q07 引入题目不需要的会员表，Q10 把“没有已完成订单”缩成“没有任何订单”。第二轮同时加入了 5 条通用规则，属于多因素同时变化，**无法把退化归因到某一句提示**；能说的是：新增的“先确定每列来源表”规则并没有在执行中被稳定遵守。

### 2.2 改进案例（首轮错、二轮对）

| 题号 | 首轮错因 | 二轮改对了什么 | 对应 prompt v2 规则 |
| --- | --- | --- | --- |
| Q08 | `INNER JOIN member` 漏掉 3 笔非会员高额订单 | 改 `LEFT JOIN`，`ORDER BY amount DESC, order_id ASC`，前五笔与参考一致 | 第 3 条“保留主对象、可空关联用 LEFT JOIN、右表筛选写 ON” |
| Q13 | 输出带 Markdown 代码围栏（102）；无渠道列、FORMAT 返回字符串 | 去掉围栏；`GROUP BY orders.source` + `CAST(AVG(amount) AS decimal(18,2))` → 64.08 / 62.78 | 第 5 条“禁止反引号和 Markdown 围栏”；第 2 条“均值用 CAST(AVG(…) AS decimal(18,2)) 并 GROUP BY 原分组字段” |

## 三、首轮问题类型归纳（C2）

下表按问题类型列出首轮 15 题的标注（一题可属多类；括号内为该题的主类型）：

| 问题类型 | 首轮题号 | 典型证据 | 第二轮同类型题号 |
| --- | --- | --- | --- |
| 字段/表名错误 | Q05（主）、Q12（主）、Q15（主） | Q05 `o.quantity` 无效（207）、Q12 `material_batch.material_code` 无效（207）、Q15 `o.product_id`/`p.parent_id` 无效（207） | Q03、Q04、Q05、Q06 |
| 连接条件遗漏或错误 | Q05、Q08（主）、Q15 | Q05 在 oi 连接前引用 `oi.product_id`；Q08 用 INNER JOIN member 漏非会员订单；Q15 用 product 当父分类表 | Q05、Q06、Q07、Q15 |
| 聚合/统计口径错误 | Q05、Q13 | Q05 销售数量写成 `COUNT(o.order_id)`；Q13 手写 `SUM/COUNT(DISTINCT)` 且缺渠道列 | — |
| 日期边界错误 | Q09（主）、Q12 | Q09 `BETWEEN '2026-09-07' AND '2026-09-13'` 漏 09-13 当天；Q12 `<= '2026-09-22'` 应为严格小于 | Q12 |
| SQL Server 语法错误 | Q13（主） | Q13 原文含 Markdown 代码围栏，报 102 | Q15 |
| 结果重复或粒度错误 | Q09 | Q09 分组键 `DATEADD(DAY, -DAY(order_time), order_time)` 取到“上月最后一天同一时刻”，10 行而非 7 行 | Q09 |
| 业务含义理解错误 | Q08、Q15 | Q08 未保留空会员订单；Q15 未实现“(根分类)”与“父分类名称” | Q03、Q04、Q07、Q10 |
| 其他 | Q12、Q13 | Q12 多加了 `status='在库'` 过滤；Q13 用 FORMAT 返回字符串、缺渠道列 | — |

**归纳给提示改进的通用规则**（对应 `prompts/prompt_v2.md` 的 5 条，第二棒已落实，这里核对是否对症）：

1. 每条规则都能对上首轮的真实错误（列归属→Q05/Q12/Q15；连接与别名→Q05/Q15；保留主对象→Q08；日期边界与自然日→Q09/Q12；纯 SQL 与均值写法→Q13）——**对症**；
2. 但规则一次加得过多，第二轮出现“修一处、坏一处”（5 题退化）。若要继续迭代，建议**一次只加一条规则**并在同一测试库上重跑，才能做消融比较；
3. 还缺一条硬约束：**单条查询的每个别名必须在 FROM 中唯一且可解析**（Q15 的 1011 重复别名 `p`）、**业务单号列与主键列不要混用**（Q03/Q04 第二轮同错）。

## 四、逐题记录（C1）

### Q01　列出所有在售商品中价格不低于29元的商品编码、名称和价格，按价格从高到低排序。

难度：简单　覆盖：单表筛选、排序　业务含义：用于筛选高价位在售商品，排除已下架商品。

**第 1 轮 SQL（模型原文）**

```sql
SELECT product_code, product_name, price
FROM product
WHERE status = '在售'
GROUP BY product_code, product_name, price
HAVING price >= 29
ORDER BY price DESC
```

**第 1 轮执行结果**：直接执行成功，返回 3 行（3 列）。

| product_code | product_name | price |
| --- | --- | --- |
| P001 | 芝芝莓莓 | 32.00 |
| P003 | 多肉芒芒甘露 | 32.00 |
| P002 | 多肉葡萄 | 29.00 |

**第 1 轮判定**：**通过**　问题类型：无

返回 3 行：P001/P003 32.00、P002 29.00，价格降序正确，已下架 P011 未出现。用 GROUP BY+HAVING 代替 WHERE 属冗余写法，结果等价。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询在售商品中价格不低于29元的商品编码、名称和价格
SELECT 
    p.product_code,
    p.product_name,
    p.price
FROM 
    product p
JOIN 
    category c ON p.category_id = c.category_id
WHERE 
    p.status = '在售'
    AND p.price >= 29
ORDER BY 
    p.price DESC
```

**第 2 轮执行结果**：直接执行成功，返回 3 行（3 列）。

| product_code | product_name | price |
| --- | --- | --- |
| P001 | 芝芝莓莓 | 32.00 |
| P003 | 多肉芒芒甘露 | 32.00 |
| P002 | 多肉葡萄 | 29.00 |

**第 2 轮判定**：**通过**　问题类型：无

结果同首轮。多连 category 做内连接未改变结果（所有商品都有分类），属冗余连接。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT product_code,product_name,price FROM dbo.product WHERE status=N'在售' AND price>=29 ORDER BY price DESC, product_code;
```

参考结果：3 行。

**人工修改**：无需修改

**结论**：**保持正确** —— 两轮均未对并列 32.00 的两行加次序（题目未要求）；本快照顺序与参考一致。

### Q02　统计2026年9月21日当天已完成的订单数和实收金额合计。

难度：简单　覆盖：单表筛选、日期范围、聚合　业务含义：查看单日有效营业单量和实收，排除已取消订单。

**第 1 轮 SQL（模型原文）**

```sql
SELECT COUNT(*) AS 订单数, SUM(orders.amount) AS 实收金额
FROM orders
WHERE orders.status = '已完成' AND orders.order_time >= '2026-09-21' AND orders.order_time < '2026-09-22'
```

**第 1 轮执行结果**：直接执行成功，返回 1 行（2 列）。

| 订单数 | 实收金额 |
| --- | --- |
| 6 | 242.00 |

**第 1 轮判定**：**通过**　问题类型：无

1 行：6 单、242.00，条件 status='已完成' 且 order_time ∈ [09-21, 09-22)，正确。列名为中文别名。

**第 2 轮 SQL（模型原文）**

```sql
-- 统计2026年9月21日当天已完成的订单数和实收金额合计
SELECT
    COUNT(DISTINCT o.order_id) AS completed_order_count,
    CAST(SUM(o.amount) AS decimal(18,2)) AS total_receipt_amount
FROM
    orders o
WHERE
    o.status = '已完成'
    AND o.order_time >= '2026-09-21'
    AND o.order_time < '2026-09-22'
```

**第 2 轮执行结果**：直接执行成功，返回 1 行（2 列）。

| completed_order_count | total_receipt_amount |
| --- | --- |
| 6 | 242.00 |

**第 2 轮判定**：**通过**　问题类型：无

1 行：6 单、242.00（COUNT(DISTINCT order_id)，CAST 为 decimal(18,2)），与参考一致。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT COUNT(*) AS order_count, SUM(amount) AS total_amount FROM dbo.orders WHERE status=N'已完成' AND order_time>=N'2026-09-21' AND order_time<N'2026-09-22';
```

参考结果：1 行。

**人工修改**：无需修改

**结论**：**保持正确** —— 两轮均为单日闭开区间写法，未漏当日时间部分。

### Q03　查询订单号20260921002包含的商品名称、购买数量、单价和明细金额。

难度：中等　覆盖：多表连接、明细计算　业务含义：核对订单明细与金额构成，确认订单商品和数量。

**第 1 轮 SQL（模型原文）**

```sql
SELECT 
    o.order_no,
    p.product_name,
    oi.quantity,
    oi.unit_price,
    oi.quantity * oi.unit_price AS detail_amount
FROM 
    orders o
JOIN 
    order_item oi ON o.order_id = oi.order_id
JOIN 
    product p ON oi.product_id = p.product_id
WHERE 
    o.order_no = '20260921002'
```

**第 1 轮执行结果**：直接执行成功，返回 2 行（5 列）。

| order_no | product_name | quantity | unit_price | detail_amount |
| --- | --- | --- | --- | --- |
| 20260921002 | 多肉葡萄 | 1 | 32.00 | 32.00 |
| 20260921002 | 多肉芒芒甘露 | 1 | 32.00 | 32.00 |

**第 1 轮判定**：**通过**　问题类型：无

2 行：多肉葡萄/多肉芒芒甘露 各 1 件、单价 32.00、明细 32.00；按 order_no 筛选、用下单时的 order_item.unit_price 计算，正确。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询订单号20260921002包含的商品名称、购买数量、单价和明细金额
SELECT
    o.order_no AS 订单号,
    p.product_name AS 商品名称,
    oi.quantity AS 购买数量,
    p.price AS 单价,
    oi.quantity * p.price AS 明细金额
FROM
    orders o
LEFT JOIN
    order_item oi ON o.order_id = oi.order_id
LEFT JOIN
    product p ON oi.product_id = p.product_id
WHERE
    o.order_id = 20260921002
```

**第 2 轮执行结果**：直接执行成功，返回 0 行（5 列）。

结果集为空（0 行）。

**第 2 轮判定**：**未通过**　问题类型：业务含义理解错误、字段/表名错误

执行成功但 0 行：把业务单号 20260921002 当作内部主键 order_id（该表 order_id 为 1—42，单号在 order_no 列），筛不到任何订单；且用商品现价 p.price 代替下单单价 oi.unit_price（本库 71 条明细中 33 条现价≠成交价，P002 现价 29.00 而本单成交价 32.00）。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT o.order_no,p.product_name,oi.quantity,oi.unit_price,oi.quantity*oi.unit_price AS line_amount FROM dbo.orders o JOIN dbo.order_item oi ON oi.order_id=o.order_id JOIN dbo.product p ON p.product_id=oi.product_id WHERE o.order_no=N'20260921002' ORDER BY oi.order_item_id;
```

参考结果：2 行。

**人工修改**：改按 o.order_no=N'20260921002' 筛选，并按 oi.unit_price 计算明细金额（见核对 SQL）。

**结论**：**退化** —— 退化：首轮对、二轮错。两个错误各自都足以让结果不对。

### Q04　查询订单号20260921002对应的会员姓名和当前积分；如果不是会员则显示空会员信息。

难度：简单　覆盖：多表连接、LEFT JOIN　业务含义：检查订单与会员的关联，保留非会员订单。

**第 1 轮 SQL（模型原文）**

```sql
-- 查询订单号20260921002对应的会员姓名和当前积分，非会员显示空会员信息
SELECT 
    o.order_no AS 订单号,
    m.member_name AS 会员姓名,
    m.points AS 当前积分
FROM 
    orders o
LEFT JOIN 
    member m ON o.member_id = m.member_id
WHERE 
    o.order_no = '20260921002'
```

**第 1 轮执行结果**：直接执行成功，返回 1 行（3 列）。

| 订单号 | 会员姓名 | 当前积分 |
| --- | --- | --- |
| 20260921002 | 李四 | 580 |

**第 1 轮判定**：**通过**　问题类型：无

1 行：20260921002 / 李四 / 580；orders LEFT JOIN member ON o.member_id=m.member_id，按 order_no 筛选，非会员时会员列为 NULL，符合题意。多返回“订单号”一列（题目只要求两项），属轻微多余。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询订单号20260921002对应的会员姓名和当前积分，非会员显示空会员信息
SELECT 
    o.member_name AS '会员姓名',
    m.points AS '当前积分'
FROM 
    orders o
LEFT JOIN 
    member m ON o.member_id = m.member_id
WHERE 
    o.order_id = 20260921002
```

**第 2 轮执行结果**：执行失败 —— 错误号 **207**，SQLSTATE `42S22`：`[42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'member_name' 无效。 (207) (SQLExecDirectW)`

**第 2 轮判定**：**未通过**　问题类型：字段/表名错误、业务含义理解错误

错误 207 列名 'member_name' 无效：orders 表没有 member_name，应取 m.member_name；同时 WHERE 仍用 o.order_id=20260921002（订单键用错），改对列名后也会返回 0 行。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT o.order_no,m.member_name,m.points FROM dbo.orders o LEFT JOIN dbo.member m ON m.member_id=o.member_id WHERE o.order_no=N'20260921002';
```

参考结果：1 行。

**人工修改**：SELECT o.order_no, m.member_name, m.points FROM orders o LEFT JOIN member m ON m.member_id=o.member_id WHERE o.order_no=N'20260921002'。

**结论**：**退化** —— 退化：首轮对、二轮错。

### Q05　统计2026年9月已完成订单中，各商品分类的销售数量和销售金额，按销售金额从高到低排序。

难度：中等　覆盖：多表连接、分组统计、日期范围　业务含义：分析各分类的销售贡献，金额按明细数量乘下单单价计算。

**第 1 轮 SQL（模型原文）**

```sql
-- 查询2026年9月已完成订单中各商品分类的销售数量和销售金额
SELECT 
    c.category_name,
    SUM(o.quantity * oi.unit_price) AS total_sales_amount,
    COUNT(o.order_id) AS total_sales_count
FROM 
    product p
JOIN 
    category c ON p.category_id = c.category_id
JOIN 
    orders o ON p.product_id = oi.product_id
JOIN 
    order_item oi ON o.order_id = oi.order_id
WHERE 
    o.status = '已完成' AND 
    YEAR(o.order_time) = 2026 AND 
    MONTH(o.order_time) = 9
GROUP BY 
    c.category_name
ORDER BY 
    total_sales_amount DESC
```

**第 1 轮执行结果**：执行失败 —— 错误号 **207**，SQLSTATE `42S22`：`[42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'quantity' 无效。 (207) (SQLExecDirectW); [42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]无法绑定由多个部分组成的标识符 "oi.product_id"。 (4104)`

**第 1 轮判定**：**未通过**　问题类型：字段/表名错误、连接条件遗漏或错误、聚合/统计口径错误

错误 207 列名 'quantity' 无效：SUM(o.quantity*oi.unit_price) 里的 o 是 orders（无 quantity）；JOIN orders o ON p.product_id=oi.product_id 在 oi 尚未连接时引用 oi，报 4104 无法绑定；另外把“销售数量”写成 COUNT(o.order_id)（订单数，不是件数），且连接顺序把明细表放在订单表之后。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询2026年9月已完成订单中各商品分类的销售数量和销售金额
SELECT
    c.category_name,
    SUM(o.quantity) AS 销售数量,
    CAST(SUM(o.quantity * oi.unit_price) AS decimal(18,2)) AS 销售金额
FROM
    orders o
JOIN
    product p ON o.product_id = p.product_id
JOIN
    category c ON p.category_id = c.category_id
WHERE
    o.status = '已完成'
    AND YEAR(o.order_time) = 2026
    AND MONTH(o.order_time) = 9
GROUP BY
    c.category_name
ORDER BY
    销售金额 DESC
```

**第 2 轮执行结果**：执行失败 —— 错误号 **207**，SQLSTATE `42S22`：`[42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'product_id' 无效。 (207) (SQLExecDirectW); [42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'quantity' 无效。 (207); [42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'quantity' 无效。 (207); [42S22] [Microsoft][`

**第 2 轮判定**：**未通过**　问题类型：字段/表名错误、连接条件遗漏或错误

错误 207 列名 'product_id' 无效（随后 'quantity' 同样无效）：JOIN product p ON o.product_id=p.product_id 中 o 是 orders，orders 没有 product_id/quantity，整张 order_item 明细表被跳过。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT c.category_name,SUM(oi.quantity) AS qty,CAST(SUM(oi.quantity*oi.unit_price) AS DECIMAL(10,2)) AS amount FROM dbo.orders o JOIN dbo.order_item oi ON oi.order_id=o.order_id JOIN dbo.product p ON p.product_id=oi.product_id JOIN dbo.category c ON c.category_id=p.category_id WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-01' AND o.order_time<N'2026-10-01' GROUP BY c.category_name ORDER BY amount DESC;
```

参考结果：5 行。

**人工修改**：orders → order_item → product → category 逐级连接；SUM(oi.quantity) 为数量、SUM(oi.quantity*oi.unit_price) 为金额；WHERE o.status=N'已完成' AND order_time>=N'2026-09-01' AND order_time<N'2026-10-01' GROUP BY c.category_name ORDER BY amount DESC。

**结论**：**持续错误** —— 持续错误。标准结果 5 行：水果茶 44/1390.00、芝士茶 18/485.00、抹茶 6/184.00、奶茶 5/116.00、纯茶 3/56.00（第二棒测试快照数值）。

### Q06　找出2026年9月已完成订单中销量最高的5个商品，显示商品编码、名称和销售数量。

难度：中等　覆盖：分组统计、Top N、排序　业务含义：识别本月畅销商品，作为备货和推荐依据。

**第 1 轮 SQL（模型原文）**

```sql
-- 查询2026年9月已完成订单中销量最高的5个商品
SELECT TOP 5
    p.product_code,
    p.product_name,
    SUM(o.quantity) AS total_quantity
FROM
    product p
JOIN
    order_item o ON p.product_id = o.product_id
JOIN
    orders ON o.order_id = orders.order_id
WHERE
    orders.status = '已完成'
    AND YEAR(orders.order_time) = 2026
    AND MONTH(orders.order_time) = 9
GROUP BY
    p.product_code,
    p.product_name
ORDER BY
    total_quantity DESC
```

**第 1 轮执行结果**：直接执行成功，返回 5 行（3 列）。

| product_code | product_name | total_quantity |
| --- | --- | --- |
| P004 | 多肉桃桃 | 13 |
| P005 | 芝芝绿妍 | 11 |
| P001 | 芝芝莓莓 | 11 |
| P002 | 多肉葡萄 | 10 |
| P010 | 三倍厚抹 | 6 |

**第 1 轮判定**：**通过**　问题类型：无

5 行：P004 13、P005 11、P001 11、P002 10、P010 6；销量用 SUM(order_item.quantity)，TOP 5 正确。并列 11 件的 P005/P001 次序与核对 SQL（按编码升序）不同，但题目未要求并列次序，入选集合一致；第 6 名 5 件无并列，Top 5 边界不受影响。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询2026年9月已完成订单中销量最高的5个商品
SELECT TOP 5
    p.product_code,
    p.product_name,
    SUM(o.quantity) AS total_sales
FROM
    orders o
JOIN
    product p ON o.product_id = p.product_id
WHERE
    o.status = '已完成'
    AND YEAR(o.order_time) = 2026
    AND MONTH(o.order_time) = 9
GROUP BY
    p.product_code,
    p.product_name
ORDER BY
    total_sales DESC,
    p.product_code ASC
```

**第 2 轮执行结果**：执行失败 —— 错误号 **207**，SQLSTATE `42S22`：`[42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'product_id' 无效。 (207) (SQLExecDirectW); [42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'quantity' 无效。 (207)`

**第 2 轮判定**：**未通过**　问题类型：字段/表名错误、连接条件遗漏或错误

错误 207 列名 'product_id' 无效（随后 'quantity' 无效）：JOIN product p ON o.product_id=p.product_id、SUM(o.quantity) 把 orders 当成明细表，跳过了 order_item；虽然补了 product_code 次排序，但主体连接就是错的。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT TOP 5 p.product_code,p.product_name,SUM(oi.quantity) AS qty FROM dbo.orders o JOIN dbo.order_item oi ON oi.order_id=o.order_id JOIN dbo.product p ON p.product_id=oi.product_id WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-01' AND o.order_time<N'2026-10-01' GROUP BY p.product_code,p.product_name ORDER BY qty DESC,p.product_code;
```

参考结果：5 行。

**人工修改**：orders → order_item → product；SUM(oi.quantity) AS qty；WHERE 已完成且 2026-09；GROUP BY p.product_code,p.product_name；ORDER BY qty DESC,p.product_code；TOP 5。

**结论**：**退化** —— 退化：首轮对、二轮错。

### Q07　分别统计已完成订单中到店和外卖的订单数及实收金额合计。

难度：中等　覆盖：分组统计、聚合　业务含义：比较到店和外卖渠道的经营规模。

**第 1 轮 SQL（模型原文）**

```sql
SELECT 
    CASE 
        WHEN orders.source = '到店' THEN '到店订单数'
        ELSE '外卖订单数'
    END AS 订单类型,
    COUNT(orders.order_id) AS 订单数,
    SUM(orders.amount) AS 实收金额合计
FROM 
    orders
WHERE 
    orders.status = '已完成'
GROUP BY 
    CASE 
        WHEN orders.source = '到店' THEN '到店订单数'
        ELSE '外卖订单数'
    END
```

**第 1 轮执行结果**：直接执行成功，返回 2 行（3 列）。

| 订单类型 | 订单数 | 实收金额合计 |
| --- | --- | --- |
| 到店订单数 | 26 | 1666.00 |
| 外卖订单数 | 9 | 565.00 |

**第 1 轮判定**：**通过**　问题类型：无

2 行：到店 26 单/1666.00、外卖 9 单/565.00；直接按 orders.source 分组汇总，正确。标签写成“到店订单数/外卖订单数”带了后缀，渠道仍可区分，属展示差异。

**第 2 轮 SQL（模型原文）**

```sql
-- 统计已完成订单中到店和外卖的订单数及实收金额合计
SELECT
    CASE WHEN orders.source = '到店' THEN '到店订单' ELSE '外卖订单' END AS 订单类型,
    COUNT(orders.order_id) AS 订单数,
    SUM(orders.amount) AS 实收金额合计
FROM
    orders
JOIN
    member ON orders.member_id = member.member_id
WHERE
    orders.status = '已完成'
GROUP BY
    CASE WHEN orders.source = '到店' THEN '到店订单' ELSE '外卖订单' END
```

**第 2 轮执行结果**：直接执行成功，返回 2 行（3 列）。

| 订单类型 | 订单数 | 实收金额合计 |
| --- | --- | --- |
| 到店订单 | 18 | 1143.00 |
| 外卖订单 | 6 | 333.00 |

**第 2 轮判定**：**未通过**　问题类型：连接条件遗漏或错误、业务含义理解错误

执行成功但数值错：2 行 到店 18 单/1143.00、外卖 6 单/333.00 —— 多了一句 INNER JOIN member，把非会员订单全部滤掉（非会员已完成单：到店 8 单 523.00、外卖 3 单 232.00；26−8=18、1666−523=1143、9−3=6、565−232=333）。题目只是按渠道汇总订单，不需要会员表。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT o.source,COUNT(*) AS order_count,CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM dbo.orders o WHERE o.status=N'已完成' GROUP BY o.source ORDER BY total_amount DESC;
```

参考结果：2 行。

**人工修改**：去掉 JOIN member，直接 SELECT o.source, COUNT(*), SUM(o.amount) FROM orders o WHERE o.status=N'已完成' GROUP BY o.source。

**结论**：**退化** —— 退化：首轮对、二轮错。

### Q08　列出已完成订单中实收金额最高的5笔订单，显示订单号、实收金额、会员姓名和下单时间。

难度：中等　覆盖：多表连接、Top N、排序　业务含义：查看高客单价订单，会员为空时保留订单。

**第 1 轮 SQL（模型原文）**

```sql
-- 查询已完成订单中实收金额最高的5笔订单
SELECT TOP 5
    o.order_no AS 订单号,
    o.amount AS 实收金额,
    m.member_name AS 会员姓名,
    o.order_time AS 下单时间
FROM
    orders o
JOIN
    member m ON o.member_id = m.member_id
WHERE
    o.status = '已完成'
ORDER BY
    o.amount DESC
```

**第 1 轮执行结果**：直接执行成功，返回 5 行（4 列）。

| 订单号 | 实收金额 | 会员姓名 | 下单时间 |
| --- | --- | --- | --- |
| 20260925001 | 149.00 | 孙七 | 2026-09-25 09:08:00 |
| 20260909001 | 105.00 | 郑十 | 2026-09-09 12:41:00 |
| 20260912003 | 102.00 | 郑十 | 2026-09-12 17:20:00 |
| 20260914001 | 101.00 | 张三 | 2026-09-14 15:46:00 |
| 20260926002 | 91.00 | 孙七 | 2026-09-26 17:05:00 |

**第 1 轮判定**：**未通过**　问题类型：连接条件遗漏或错误、业务含义理解错误

5 行：149.00/孙七、105.00/郑十、102.00/郑十、101.00/张三、91.00/孙七 —— INNER JOIN member 把会员为空的高额订单滤掉，漏掉 134.00、122.00、121.00 三笔非会员订单；题目要求“会员为空时保留订单”。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询已完成订单中实收金额最高的5笔订单
SELECT TOP 5
    o.order_no AS 订单号,
    o.amount AS 实收金额,
    m.member_name AS 会员姓名,
    o.order_time AS 下单时间
FROM
    orders o
LEFT JOIN
    member m ON o.member_id = m.member_id
WHERE
    o.status = '已完成'
ORDER BY
    o.amount DESC,
    o.order_id ASC
```

**第 2 轮执行结果**：直接执行成功，返回 5 行（4 列）。

| 订单号 | 实收金额 | 会员姓名 | 下单时间 |
| --- | --- | --- | --- |
| 20260925001 | 149.00 | 孙七 | 2026-09-25 09:08:00 |
| 20260918001 | 134.00 | NULL | 2026-09-18 10:58:00 |
| 20260912001 | 122.00 | NULL | 2026-09-12 17:06:00 |
| 20260922001 | 121.00 | NULL | 2026-09-22 15:31:00 |
| 20260909001 | 105.00 | 郑十 | 2026-09-09 12:41:00 |

**第 2 轮判定**：**通过**　问题类型：无

5 行：149.00 孙七、134.00（空）、122.00（空）、121.00（空）、105.00 郑十；改 LEFT JOIN 后保留非会员订单，ORDER BY amount DESC, order_id ASC 打破并列，与参考一致。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT TOP 5 o.order_no,o.amount,m.member_name,o.order_time FROM dbo.orders o LEFT JOIN dbo.member m ON m.member_id=o.member_id WHERE o.status=N'已完成' ORDER BY o.amount DESC,o.order_no;
```

参考结果：5 行。

**人工修改**：无需修改（第二轮即为正确写法；首轮的错误是 INNER JOIN member）。

**结论**：**改进** —— 改进：首轮错、二轮对。提示 v2 的“保留主对象、可空关联用 LEFT JOIN”规则对应此题。

### Q09　按天统计2026年9月7日至2026年9月13日已完成订单的订单数和实收金额。

难度：中等　覆盖：日期范围、分组统计、日期函数　业务含义：观察一周内每天的有效营业趋势。

**第 1 轮 SQL（模型原文）**

```sql
-- 按天统计2026年9月7日至2026年9月13日已完成订单的订单数和实收金额
SELECT 
    DATEADD(DAY, -DAY(order_time), order_time) AS '统计日期',
    COUNT(order_id) AS '订单数',
    SUM(amount) AS '实收金额'
FROM 
    orders
WHERE 
    status = '已完成'
    AND order_time BETWEEN '2026-09-07' AND '2026-09-13'
GROUP BY 
    DATEADD(DAY, -DAY(order_time), order_time)
```

**第 1 轮执行结果**：直接执行成功，返回 10 行（3 列）。

| 统计日期 | 订单数 | 实收金额 |
| --- | --- | --- |
| 2026-08-31 09:26:00 | 1 | 80.00 |
| 2026-08-31 12:41:00 | 1 | 105.00 |
| 2026-08-31 12:55:00 | 1 | 28.00 |
| 2026-08-31 14:00:00 | 1 | 66.00 |
| 2026-08-31 14:38:00 | 1 | 29.00 |
| 2026-08-31 16:40:00 | 1 | 61.00 |
| 2026-08-31 17:06:00 | 1 | 122.00 |
| 2026-08-31 17:11:00 | 1 | 31.00 |

（仅列前 8 行，共 10 行）

**第 1 轮判定**：**未通过**　问题类型：日期边界错误、结果重复或粒度错误

10 行：分组键 DATEADD(DAY, -DAY(order_time), order_time) 取的是“上月最后一天的同一时刻”（结果日期列出现 2026-08-31 09:26:00 等 10 个不同时刻），不是自然日；BETWEEN '2026-09-07' AND '2026-09-13' 只到 09-13 00:00，漏掉 09-13 当天订单（闭开区间应为 < 09-14）。

**第 2 轮 SQL（模型原文）**

```sql
-- 统计已完成订单数和实收金额，日期范围为2026年9月7日至2026年9月13日
SELECT
    COUNT(DISTINCT o.order_id) AS completed_order_count,
    CAST(SUM(o.amount) AS decimal(18,2)) AS total_receipt_amount
FROM
    orders o
WHERE
    o.status = '已完成'
    AND o.order_time >= '2026-09-07'
    AND o.order_time < '2026-09-14'
```

**第 2 轮执行结果**：直接执行成功，返回 1 行（2 列）。

| completed_order_count | total_receipt_amount |
| --- | --- |
| 12 | 792.00 |

**第 2 轮判定**：**未通过**　问题类型：结果重复或粒度错误

1 行：12 单 / 792.00 —— 日期边界已改对（>= 09-07 且 < 09-14），但去掉了按天分组，只给出整个区间的总计；题目要求“按天统计”，应返回 7 行。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT CAST(o.order_time AS date) AS order_date,COUNT(*) AS order_count,CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM dbo.orders o WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-07' AND o.order_time<N'2026-09-14' GROUP BY CAST(o.order_time AS date) ORDER BY order_date;
```

参考结果：7 行。

**人工修改**：SELECT CAST(o.order_time AS date) AS order_date, COUNT(*) AS order_count, CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM orders o WHERE o.status=N'已完成' AND o.order_time>=N'2026-09-07' AND o.order_time<N'2026-09-14' GROUP BY CAST(o.order_time AS date) ORDER BY order_date;

**结论**：**持续错误** —— 持续错误，但两轮错点不同：首轮错在分组表达式和结束日边界，二轮改对边界却丢了分组。参考结果 7 行：09-07 1/29.00、09-08 1/61.00、09-09 2/171.00、09-10 1/31.00、09-11 2/108.00、09-12 3/255.00、09-13 2/137.00。

### Q10　找出从未产生过已完成订单的会员，显示会员编号和姓名。

难度：中等　覆盖：子查询、NOT EXISTS、反连接　业务含义：识别尚未形成有效消费的会员，便于运营跟进。

**第 1 轮 SQL（模型原文）**

```sql
SELECT member.member_id, member.member_name
FROM member
LEFT JOIN orders ON member.member_id = orders.member_id AND orders.status IN ('已完成')
WHERE orders.member_id IS NULL
```

**第 1 轮执行结果**：直接执行成功，返回 1 行（2 列）。

| member_id | member_name |
| --- | --- |
| 10 | 刘二 |

**第 1 轮判定**：**通过**　问题类型：无

1 行：member_id 10、刘二；LEFT JOIN orders ON member_id 相等 AND orders.status='已完成'，WHERE orders.member_id IS NULL —— 语义正确：没有任何已完成订单的会员（含无订单、仅取消单）都会出现。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询从未产生过已完成订单的会员编号和姓名
SELECT
    m.member_id,
    COALESCE(m.member_name, '匿名会员') AS member_name
FROM
    member m
LEFT JOIN
    orders o ON m.member_id = o.member_id
GROUP BY
    m.member_id, m.member_name
HAVING
    COUNT(o.order_id) = 0
```

**第 2 轮执行结果**：直接执行成功，返回 1 行（2 列）。

| member_id | member_name |
| --- | --- |
| 10 | 刘二 |

**第 2 轮判定**：**未通过**　问题类型：业务含义理解错误

快照上同样返回 1 行（10，刘二），但语义被改错：LEFT JOIN orders 不带状态条件，HAVING COUNT(o.order_id)=0 只能找出“没有任何订单”的会员；只有取消单、没有已完成单的会员会被漏掉。边界反例（仅取消单会员）：应为 1 行，实测 0 行。COALESCE(member_name,'匿名会员') 也无必要。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT m.member_id,m.member_name FROM dbo.member m WHERE NOT EXISTS (SELECT 1 FROM dbo.orders o WHERE o.member_id=m.member_id AND o.status=N'已完成') ORDER BY m.member_id;
```

参考结果：1 行。

**人工修改**：LEFT JOIN orders o ON o.member_id=m.member_id AND o.status=N'已完成' WHERE o.member_id IS NULL（或 NOT EXISTS）。

**结论**：**退化** —— 退化：快照数值相同、实质错误，靠边界反例才暴露（见 第14周结果/boundary-results.json）。

### Q11　列出当前库存低于安全库存的原料编码、名称、当前库存和安全库存。

难度：中等　覆盖：多表连接、筛选　业务含义：发现需要补货的原料，库存不足会影响制作。

**第 1 轮 SQL（模型原文）**

```sql
SELECT material.material_code, material.material_name, inventory.quantity, inventory.safety_stock
FROM material
JOIN inventory ON material.material_id = inventory.material_id
WHERE inventory.quantity < inventory.safety_stock
```

**第 1 轮执行结果**：直接执行成功，返回 1 行（4 列）。

| material_code | material_name | quantity | safety_stock |
| --- | --- | --- | --- |
| M007 | 芝士奶盖粉 | 260.00 | 500.00 |

**第 1 轮判定**：**通过**　问题类型：无

1 行：M007 芝士奶盖粉 260.00 < 500.00；material JOIN inventory，条件在 inventory 两列之间比较，正确。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询当前库存低于安全库存的原料编码、名称、当前库存和安全库存
SELECT
    m.material_code,
    m.material_name,
    i.quantity AS current_stock,
    i.safety_stock
FROM
    material m
LEFT JOIN
    inventory i ON m.material_id = i.material_id
WHERE
    i.quantity < i.safety_stock
```

**第 2 轮执行结果**：直接执行成功，返回 1 行（4 列）。

| material_code | material_name | current_stock | safety_stock |
| --- | --- | --- | --- |
| M007 | 芝士奶盖粉 | 260.00 | 500.00 |

**第 2 轮判定**：**通过**　问题类型：无

1 行：M007 芝士奶盖粉 260.00 / 500.00；LEFT JOIN + WHERE i.quantity<i.safety_stock 实际退化为内连接（NULL 比较为假），结果正确。列名改成 current_stock，等价。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT m.material_code,m.material_name,i.quantity,i.safety_stock FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id WHERE i.quantity<i.safety_stock ORDER BY m.material_code;
```

参考结果：1 行。

**人工修改**：无需修改

**结论**：**保持正确** —— 两轮均正确。

### Q12　查询2026年9月22日前到期且仍有剩余的原料批次，显示原料编码、名称、批次号、剩余量和到期时间。

难度：中等　覆盖：多表连接、日期范围、筛选　业务含义：发现临期批次，优先使用或安排报损。

**第 1 轮 SQL（模型原文）**

```sql
SELECT material_batch.material_code, material_batch.material_name, material_batch.batch_no, material_batch.remaining_quantity, material_batch.expire_time
FROM material_batch
WHERE material_batch.expire_time <= '2026-09-22' AND material_batch.status = '在库'
ORDER BY material_batch.material_code ASC
```

**第 1 轮执行结果**：执行失败 —— 错误号 **207**，SQLSTATE `42S22`：`[42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'material_code' 无效。 (207) (SQLExecDirectW); [42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'material_name' 无效。 (207); [42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'material_code' 无效。 (207)`

**第 1 轮判定**：**未通过**　问题类型：字段/表名错误、日期边界错误、其他

错误 207 列名 'material_code' 无效（'material_name' 同样无效）：从 material_batch 直接取原料编码/名称，需连 material；另外 expire_time <= '2026-09-22' 边界应为严格小于，且多加了 status='在库' 过滤（题目只说仍有剩余，未限定批次状态）。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询2026年9月22日前到期且仍有剩余的原料批次
SELECT
    m.material_code,
    m.material_name,
    mb.batch_no,
    mb.remaining_quantity,
    mb.expire_time
FROM
    material_batch mb
JOIN
    material m ON mb.material_id = m.material_id
WHERE
    mb.expire_time <= '2026-09-22' AND mb.remaining_quantity > 0
```

**第 2 轮执行结果**：直接执行成功，返回 6 行（5 列）。

| material_code | material_name | batch_no | remaining_quantity | expire_time |
| --- | --- | --- | --- | --- |
| M007 | 芝士奶盖粉 | B20260910007 | 260.00 | 2026-09-21 12:00:00 |
| M009 | 草莓果肉 | B20260919009 | 1800.00 | 2026-09-21 12:30:00 |
| M016 | 黑糖珍珠 | B20260921016B | 120.00 | 2026-09-21 11:00:00 |
| M008 | 鲜牛乳 | B20260921008 | 12000.00 | 2026-09-21 11:30:00 |
| M006 | 千目抹茶粉 | B20260907006 | 300.00 | 2026-09-08 07:30:00 |
| M013 | 西柚果粒 | B20260909013 | 700.00 | 2026-09-10 08:30:00 |

**第 2 轮判定**：**未通过**　问题类型：日期边界错误

执行成功、6 行与参考一致（当前快照无 09-22 00:00 整点到期的批次，所以没暴露）；但 WHERE mb.expire_time <= '2026-09-22' 把“9月22日前”写成“不晚于 9月22日零点”。边界反例：到期时间恰为 2026-09-22 00:00 的批次被多算 1 行（应为 0 行）。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT m.material_code,m.material_name,b.batch_no,b.remaining_quantity,b.expire_time FROM dbo.material_batch b JOIN dbo.material m ON m.material_id=b.material_id WHERE b.remaining_quantity>0 AND b.expire_time<N'2026-09-22' ORDER BY b.expire_time,b.batch_no;
```

参考结果：6 行。

**人工修改**：JOIN material m ON m.material_id=b.material_id；WHERE b.remaining_quantity>0 AND b.expire_time<N'2026-09-22'；ORDER BY b.expire_time,b.batch_no。

**结论**：**持续错误** —— 持续错误：首轮列名错，二轮列名和连接改对但边界写成 <=，靠边界反例判错（见 boundary-results.json）。

### Q13　分别计算已完成订单中到店和外卖的平均实收金额，并保留两位小数。

难度：中等　覆盖：分组统计、AVG、类型转换　业务含义：比较不同渠道的客单价水平。

**第 1 轮 SQL（模型原文）**

````sql
```sql
SELECT
    CASE
        WHEN orders.source = '到店' THEN FORMAT(SUM(orders.amount) / COUNT(DISTINCT orders.order_id), '0.00')
        ELSE FORMAT(SUM(orders.amount) / COUNT(DISTINCT orders.order_id), '0.00')
    END AS AverageAmount
FROM
    orders
WHERE
    orders.status = '已完成'
GROUP BY
    CASE
        WHEN orders.source = '到店' THEN '到店'
        ELSE '外卖'
    END
```
````

**第 1 轮执行结果**：执行失败 —— 错误号 **102**，SQLSTATE `42000`：`` [42000] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]“`”附近有语法错误。 (102) (SQLExecDirectW); [42000] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]“`”附近有语法错误。 (102) ``

**第 1 轮判定**：**未通过**　问题类型：SQL Server 语法错误、聚合/统计口径错误、其他

执行失败 102：“`”附近有语法错误 —— 输出被 Markdown 代码围栏包住（首行是三个反引号加 sql、末行是三个反引号）；即便去掉围栏，CASE 两个分支输出的是同一个表达式且没有渠道列，两行数值无法对应到店/外卖；FORMAT(...) 返回字符串，AVG 用 SUM/COUNT(DISTINCT) 手写。

**第 2 轮 SQL（模型原文）**

```sql
-- 计算已完成订单中到店和外卖的平均实收金额
SELECT
    CASE
        WHEN orders.source = '到店' THEN CAST(AVG(orders.amount) AS decimal(18,2))
        ELSE NULL
    END AS 店到平均实收金额,
    CASE
        WHEN orders.source = '外卖' THEN CAST(AVG(orders.amount) AS decimal(18,2))
        ELSE NULL
    END AS 外卖平均实收金额
FROM
    orders
LEFT JOIN
    member ON orders.member_id = member.member_id
WHERE
    orders.status = '已完成'
GROUP BY
    orders.source
```

**第 2 轮执行结果**：直接执行成功，返回 2 行（2 列）。

| 店到平均实收金额 | 外卖平均实收金额 |
| --- | --- |
| 64.08 | NULL |
| NULL | 62.78 |

**第 2 轮判定**：**通过**　问题类型：无

2 行 2 列：店到平均实收金额 64.08（外卖列为 NULL）、外卖平均实收金额 62.78（到店列为 NULL）；按 source 分组用 CAST(AVG(amount) AS decimal(18,2)) 保留两位小数，数值正确。瑕疵：列名“店到”是“到店”的笔误，且把两个渠道拆成两列、每行一半为空，建议统一成“渠道 + 均值”两列。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT o.source,COUNT(*) AS order_count,CAST(AVG(o.amount) AS DECIMAL(10,2)) AS avg_amount FROM dbo.orders o WHERE o.status=N'已完成' GROUP BY o.source ORDER BY o.source;
```

参考结果：2 行。

**人工修改**：SELECT o.source, CAST(AVG(o.amount) AS DECIMAL(10,2)) AS avg_amount FROM orders o WHERE o.status=N'已完成' GROUP BY o.source ORDER BY o.source;（第二轮数值正确，交付时统一渠道列写法即可）

**结论**：**改进** —— 改进：首轮错、二轮对。去掉围栏来自提示 v2 第 5 条；按渠道给出均值来自 v2 第 2 条。

### Q14　找出已完成订单数不少于3单的会员，显示会员编号、姓名、订单数和消费总额，按消费总额从高到低排序。

难度：较难　覆盖：多表连接、GROUP BY、HAVING、排序　业务含义：识别高频高价值会员，用于会员运营。

**第 1 轮 SQL（模型原文）**

```sql
-- 查询已完成订单数不少于3单的会员信息
SELECT
    m.member_id,
    m.member_name,
    COUNT(o.order_id) AS order_count,
    SUM(o.amount) AS total_amount
FROM
    member m
LEFT JOIN
    orders o ON m.member_id = o.member_id AND o.status IN ('已完成')
GROUP BY
    m.member_id, m.member_name
HAVING
    COUNT(o.order_id) >= 3
ORDER BY
    total_amount DESC
```

**第 1 轮执行结果**：直接执行成功，返回 4 行（4 列）。

| member_id | member_name | order_count | total_amount |
| --- | --- | --- | --- |
| 5 | 孙七 | 5 | 390.00 |
| 1 | 张三 | 5 | 270.00 |
| 2 | 李四 | 4 | 261.00 |
| 3 | 王五 | 4 | 133.00 |

**第 1 轮判定**：**通过**　问题类型：无

4 行：孙七 5 单/390.00、张三 5/270.00、李四 4/261.00、王五 4/133.00；LEFT JOIN 把状态条件写在 ON 上，HAVING COUNT(o.order_id)>=3，按总额降序，正确。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询已完成订单数不少于3单的会员信息
SELECT
    m.member_id,
    m.member_name,
    COUNT(o.order_id) AS order_count,
    CAST(SUM(o.amount) AS decimal(18,2)) AS total_amount
FROM
    member m
LEFT JOIN
    orders o ON m.member_id = o.member_id AND o.status IN ('已完成')
GROUP BY
    m.member_id, m.member_name
HAVING
    COUNT(o.order_id) >= 3
ORDER BY
    total_amount DESC
```

**第 2 轮执行结果**：直接执行成功，返回 4 行（4 列）。

| member_id | member_name | order_count | total_amount |
| --- | --- | --- | --- |
| 5 | 孙七 | 5 | 390.00 |
| 1 | 张三 | 5 | 270.00 |
| 2 | 李四 | 4 | 261.00 |
| 3 | 王五 | 4 | 133.00 |

**第 2 轮判定**：**通过**　问题类型：无

4 行与参考完全一致；在首轮基础上加了 CAST(SUM(o.amount) AS decimal(18,2))，等价。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT m.member_id,m.member_name,COUNT(*) AS order_count,CAST(SUM(o.amount) AS DECIMAL(10,2)) AS total_amount FROM dbo.member m JOIN dbo.orders o ON o.member_id=m.member_id WHERE o.status=N'已完成' GROUP BY m.member_id,m.member_name HAVING COUNT(*)>=3 ORDER BY total_amount DESC;
```

参考结果：4 行。

**人工修改**：无需修改

**结论**：**保持正确** —— 两轮均正确；LEFT JOIN + ON 状态条件的写法是本题正确关键。

### Q15　列出每个分类及其父分类名称、直接商品数量，根分类的父分类显示为“(根分类)”。

难度：较难　覆盖：自连接、LEFT JOIN、分组统计　业务含义：展示分类层级和直接挂载商品数量，辅助商品结构维护。

**第 1 轮 SQL（模型原文）**

```sql
-- 查询每个分类及其父分类名称，以及直接商品数量，根分类的父分类显示为“(根分类)”
SELECT
    c.category_name AS '分类名称',
    p.parent_id AS '父分类编号',
    p.category_name AS '父分类名称',
    COUNT(DISTINCT o.product_id) AS '直接商品数量'
FROM
    category c
LEFT JOIN
    product p ON c.category_id = p.category_id
LEFT JOIN
    orders o ON p.product_id = o.product_id
WHERE
    c.category_id = p.category_id
GROUP BY
    c.category_name, p.parent_id, p.category_name
HAVING
    p.parent_id IS NOT NULL OR c.category_id = (SELECT category_id FROM category WHERE parent_id IS NULL)
```

**第 1 轮执行结果**：执行失败 —— 错误号 **207**，SQLSTATE `42S22`：`[42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'product_id' 无效。 (207) (SQLExecDirectW); [42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'parent_id' 无效。 (207); [42S22] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]列名 'category_name' 无效。 (207); [42S22] [Micro`

**第 1 轮判定**：**未通过**　问题类型：字段/表名错误、连接条件遗漏或错误、业务含义理解错误

错误 207 列名 'product_id' 无效（'parent_id'、'category_name' 亦无效）：把 orders 别名成 o 后引用 o.product_id（orders 无此列），又对 product p 取 p.parent_id（父分类在 category 表）；连接顺序与 HAVING/WHERE 条件自相矛盾，根分类的“(根分类)”显示也未实现。

**第 2 轮 SQL（模型原文）**

```sql
-- 查询每个分类及其父分类名称，根分类的父分类显示为“(根分类)”，并统计直接商品数量
SELECT
    c.category_name AS '分类名称',
    COALESCE(p.category_name, '(根分类)') AS '父分类名称',
    COUNT(DISTINCT p.product_id) AS '直接商品数量'
FROM
    category c
LEFT JOIN
    category p ON c.parent_id = p.category_id
LEFT JOIN
    product p ON c.category_id = p.category_id
GROUP BY
    c.category_name, COALESCE(p.category_name, '(根分类)')
```

**第 2 轮执行结果**：执行失败 —— 错误号 **1011**，SQLSTATE `42000`：`[42000] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]在 FROM 子句中多次指定了相关名称 'p'。 (1011) (SQLExecDirectW)`

**第 2 轮判定**：**未通过**　问题类型：SQL Server 语法错误、连接条件遗漏或错误

错误 1011：在 FROM 子句中多次指定了相关名称 'p' —— 父分类 category p 与商品 product p 用了同一个别名；改为不同别名（c、pc、p）即可，同时父分类名应用 ISNULL/COALESCE(...,N'(根分类)')。

**核对 SQL / 人工修改建议**（`questions.json` 的 `verification_sql`，结果见参考列）：

```sql
SELECT c.category_name,ISNULL(pc.category_name,N'(根分类)') AS parent_name,COUNT(p.product_id) AS product_count FROM dbo.category c LEFT JOIN dbo.category pc ON pc.category_id=c.parent_id LEFT JOIN dbo.product p ON p.category_id=c.category_id GROUP BY c.category_id,c.category_name,pc.category_name ORDER BY c.category_id;
```

参考结果：10 行。

**人工修改**：SELECT c.category_name, ISNULL(pc.category_name,N'(根分类)') AS parent_name, COUNT(p.product_id) AS product_count FROM dbo.category c LEFT JOIN dbo.category pc ON pc.category_id=c.parent_id LEFT JOIN dbo.product p ON p.category_id=c.category_id GROUP BY c.category_id,c.category_name,pc.category_name ORDER BY c.category_id;

**结论**：**持续错误** —— 持续错误。参考结果 10 行：5 个根分类（父分类均为 (根分类)，直接商品数 3/5/1/1/1）+ 5 个子分类（直接商品数均为 0）。

## 五、边界反例与快照口径

### 5.1 为什么要用边界反例

Q10 与 Q12 在**当前快照**上第二轮结果与参考完全一致，但语义或边界写错了；如果只比对当前行值会把它们判对。我用两个只读 CTE 反例（不改原始档案、不改业务表，脚本是 `第二棒复核/Q10-boundary.sql`、`Q12-boundary.sql`）在同一个测试库上复跑，结果写入 `第14周结果/boundary-results.json`：

| 题号 | 反例构造 | 第二轮表现 | 预期 | 实测 | 判定 |
| --- | --- | --- | ---: | ---: | --- |
| Q10 | 会员 901 只有一张“已取消”订单 | `HAVING COUNT(o.order_id)=0` 找不到他 | 1 行 | 0 行 | 错（业务含义理解错误） |
| Q12 | 原料 902 的批次到期时间恰为 2026-09-22 00:00:00、余量 1 | `expire_time <= '2026-09-22'` 把它算进来 | 0 行 | 1 行 | 错（日期边界错误） |

### 5.2 数据快照说明

- 本次两轮 SQL、参考 SQL 与边界反例全部在**同一个一次性测试库**、同一次会话里执行，互相可比。该库由第 12 周建库工具新建，数据是建库脚本的种子快照：已完成订单中**外卖 9 单 / 565.00**、芝士茶 18 件 / 485.00、孙七 5 单 / 390.00。
- 正式库 `HeyTeaStoreDB` 在 2026-12-12 多了一笔已完成外卖订单 `20260927002`（孙七，50.00，P007×2），所以正式库上 Q05/Q07/Q13/Q14 的数值会变大（外卖 10 单 / 615.00、芝士茶 20/535.00、孙七 6 单/440.00），这是快照差异，不影响本次判定——**不能用正式库的新数值去判测试库上生成的 SQL 对错**（黎子木的 `sql执行结果-20261212/复核分析.md` 也记录了同一件事）。
- Q06 并列：P001 与 P005 均为 11 件，题目未指定并列次序。首轮只按数量降序，SQL Server 给出 P005 在前；核对 SQL 用 `ORDER BY qty DESC, p.product_code` 给出 P001 在前。**入选集合相同、第 6 名 5 件无并列**，因此按“未指定行序”判对；若按 `check_method` 的并列次序要求则首轮只差展示顺序，不改变正确性结论。
- Q04 首轮多返回了“订单号”一列（题目只要会员姓名和积分）；属于多余列，不影响题意正确，记为轻微提示。
- Q13 第二轮列名“店到平均实收金额”是“到店”的笔误，且两个渠道拆成两列、每行一半为 NULL；数值 64.08 / 62.78 正确且保留两位小数，判对并在人工修改建议里写明统一列写法的 SQL。

## 六、与第二棒预检的一致性核对

- 第二棒在 `第二棒复核/` 里给出过一份 AI 辅助预检（9/6 题正确、2 改进、5 退化）。我把它的 `round1.json`/`round2.json` 与本次独立执行的 `execution-evidence.json` 逐题比对：**可执行性、行数、返回行、错误完全一致（0 处差异）**，参考结果与 `reference_sha256` 也一致。
- 逐题正确性判定与第二棒一致（15 题 × 2 轮），只在两处表述上更细：Q04 首轮注明“多返回订单号一列”；Q06 首轮注明“并列次序与核对 SQL 不同但题目未要求”。
- 运行 `tools/check_evidence.py` 得到 `{executable1: 11, correct1: 9, executable2: 11, correct2: 6, unchanged: 8, regressed: 5, improved: 2}`，与本报告统计一致。

## 七、遗留问题与建议

1. **提示模板**：规则不要一次加太多；下一轮建议一次只改一条并在同一测试库重跑，才能判断哪条规则有效、哪条引起退化（尤其“多连一张表”的倾向：Q07 二轮、Q01 两轮、Q13 二轮都加了不必要的表）。
2. **测试库口径**：本次评测用的是第 12 周建库快照，与正式库 12-12 快照不同；后续周次如需继续对比，应沿用同一建库快照或导出一份固定的评测备份，并在报告里注明。
3. **Q10/Q12 类题型**：只比对当前结果会漏判，建议 `expected_checks` 每题都补一个“最小反例”（边界数据），本次已对这两题做了，后续可推广。
4. **模型局限**：Qwen2.5-3B-Instruct Q4 是本机 CPU 小模型，多表连接与字段归属是它的明显短板（15 题里 Q05、Q15 两轮都没跑通，Q09、Q12 两轮口径都不对）；换更大模型或换成“先检索相关表字段再生成”的流程可能更有效，但需另做实验，本报告不外推。

