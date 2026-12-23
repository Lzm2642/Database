# 黎子木 SSMS 操作步骤（第 10 周任务 1、4）

> 目标：在 SQL Server 中创建并验证
> `dbo.sp_sales_statistics` 和 `dbo.fn_sales_summary`。
> 不需要改表、不需要做库存/折扣、不需要做页面。

## 一、打开 SSMS 并连接

1. 在 Windows 开始菜单搜索 `SQL Server Management Studio`，打开 SSMS。
2. 如果弹出连接窗口：
   - Server type：`Database Engine`
   - Server name：`.\SQLEXPRESS`
   - Authentication：`Windows Authentication`
   - 点击 `Connect`。
3. 如果已经打开 SSMS，但左侧没有对象资源管理器：
   - 菜单 `View` → `Object Explorer`。
4. 左侧展开：

```text
Databases
└── HeyTeaStoreDB
```

如果看不到 `HeyTeaStoreDB`，右键 `Databases` → `Refresh`。

---

## 二、打开并执行 procedure.sql

1. 菜单 `File` → `Open` → `File...`，或按 `Ctrl+O`。
2. 打开：

```text
E:\lzm大学\大三\数据库实验\Database-Systems-Principles-Lab\session3\week10\procedure.sql
```

3. 确认 SSMS 上方工具栏的数据库下拉框是 `HeyTeaStoreDB`。
   如果不是，手动选择 `HeyTeaStoreDB`。
4. 不要只选中一部分代码。按 `Ctrl+A` 全选，或直接点一下代码区域。
5. 按 `F5`，或点上方绿色三角形 `Execute`。
6. 看下方 `Messages` 窗口，应出现：

```text
Commands completed successfully.
```

或者中文：

```text
命令已成功完成。
```

7. 如果出现红色错误，先不要继续，按第十节排查。

---

## 三、打开并执行 function.sql

1. 再次按 `Ctrl+O`，打开：

```text
E:\lzm大学\大三\数据库实验\Database-Systems-Principles-Lab\session3\week10\function.sql
```

2. 确认数据库仍是 `HeyTeaStoreDB`。
3. 按 `F5` 执行。
4. `Messages` 窗口应显示成功。

---

## 四、确认两个对象真的创建成功

### 方法 1：对象资源管理器

左侧依次展开：

```text
HeyTeaStoreDB
└── Programmability
    ├── Stored Procedures
    │   └── dbo.sp_sales_statistics
    └── Functions
        └── Table-valued Functions
            └── dbo.fn_sales_summary
```

如果看不到，右键 `Stored Procedures` 或 `Functions` → `Refresh`。

### 方法 2：执行检查 SQL

新建查询，复制执行：

```sql
USE HeyTeaStoreDB;
GO

SELECT name, type_desc, create_date
FROM sys.objects
WHERE name IN ('sp_sales_statistics', 'fn_sales_summary')
ORDER BY name;
```

预期两行：

```text
fn_sales_summary       SQL_INLINE_TABLE_VALUED_FUNCTION
sp_sales_statistics    SQL_STORED_PROCEDURE
```

---

## 五、测试任务 1：销售统计正常结果

新建查询，执行：

```sql
USE HeyTeaStoreDB;
GO

EXEC dbo.sp_sales_statistics
    @start_date = '2026-09-01',
    @end_date   = '2026-09-30';
```

下方 `Results` 窗口会出现两个结果集，向下滚动查看。

### 结果集 1：汇总

预期：

```text
订单数 | 销售数量 | 销售金额(折前) | 优惠金额 | 实收金额
37     | 83       | 2432.00        | 0.00     | 2432.00
```

> 如果这里只有“订单数 / 销售数量 / 销售金额”三列，说明当前库还是旧口径，
> 不要截图旧结果。最新 5 列口径需要先按
> `migration_week10.sql → function.sql → procedure.sql` 安装到测试库或正式库。
> 本机正式库 `HeyTeaStoreDB` 已于 2026-11-18 完成安装，正常情况下现在应看到 5 列。

### 结果集 2：商品明细

预期 11 行，第一行类似：

```text
P001 | 芝芝莓莓 | 11 | 372.00 | 9
```

完整 11 行：

```text
P001 | 芝芝莓莓       | 11 | 372.00 | 9
P002 | 多肉葡萄       | 10 | 299.00 | 8
P003 | 多肉芒芒甘露   | 7  | 236.00 | 5
P004 | 多肉桃桃       | 13 | 390.00 | 9
P005 | 芝芝绿妍       | 14 | 372.00 | 9
P006 | 芝芝金凤茶王   | 5  | 141.00 | 4
P007 | 芝芝茉香       | 4  | 103.00 | 3
P008 | 茉莉初雪       | 3  | 56.00  | 3
P009 | 黑糖波波奶茶   | 5  | 116.00 | 5
P010 | 三倍厚抹       | 6  | 184.00 | 6
P011 | 芝芝莓莓桃     | 5  | 163.00 | 3
```

---

## 六、测试任务 1：异常和无数据

### 6.1 开始日期晚于结束日期

```sql
EXEC dbo.sp_sales_statistics
    @start_date = '2026-09-30',
    @end_date   = '2026-09-01';
```

预期：`Messages` 窗口出现：

```text
Msg 51001, Level 16, State 1
开始日期不能晚于结束日期
```

### 6.2 开始日期为空

```sql
EXEC dbo.sp_sales_statistics
    @start_date = NULL,
    @end_date   = '2026-09-30';
```

预期：

```text
Msg 51001
开始日期和结束日期不能为空
```

### 6.3 结束日期为空

```sql
EXEC dbo.sp_sales_statistics
    @start_date = '2026-09-01',
    @end_date   = NULL;
```

预期同样是 `51001`。

### 6.4 无销售记录

```sql
EXEC dbo.sp_sales_statistics
    @start_date = '2000-01-01',
    @end_date   = '2000-01-02';
```

预期：

- 汇总结果：`0 | 0 | 0.00 | 0.00 | 0.00`
- 商品明细：0 行
- 不报错

### 6.5 单日范围

```sql
EXEC dbo.sp_sales_statistics
    @start_date = '2026-09-21',
    @end_date   = '2026-09-21';
```

预期：

```text
订单数 | 销售数量 | 销售金额(折前) | 优惠金额 | 实收金额
6      | 9        | 242.00        | 0.00     | 242.00
```

商品明细 7 行。

---

## 七、测试任务 4：销售汇总表值函数

### 7.1 正常范围

```sql
SELECT *
FROM dbo.fn_sales_summary('2026-09-01', '2026-09-30')
ORDER BY 商品编号;
```

预期 11 行，结果与第五节的商品明细一致。

再执行汇总：

```sql
SELECT
    COUNT(*) AS 商品行数,
    SUM(销售数量) AS 销售数量,
    CAST(SUM(销售金额) AS DECIMAL(10,2)) AS 销售金额
FROM dbo.fn_sales_summary('2026-09-01', '2026-09-30');
```

预期：

```text
商品行数 | 销售数量 | 销售金额
11       | 83       | 2432.00
```

### 7.2 无销售记录

```sql
SELECT COUNT(*) AS 返回行数
FROM dbo.fn_sales_summary('2000-01-01', '2000-01-02');
```

预期：

```text
返回行数
0
```

### 7.3 开始日期晚于结束日期

```sql
SELECT COUNT(*) AS 返回行数
FROM dbo.fn_sales_summary('2026-09-30', '2026-09-01');
```

预期：`0` 行，不报错。

### 7.4 日期为空

```sql
SELECT COUNT(*) AS 返回行数
FROM dbo.fn_sales_summary(NULL, '2026-09-30');

SELECT COUNT(*) AS 返回行数
FROM dbo.fn_sales_summary('2026-09-01', NULL);
```

预期都是 `0` 行，不报错。

### 7.5 在 SELECT / CROSS APPLY 中调用

```sql
SELECT
    p.product_code AS 商品编号,
    x.销售数量,
    x.销售金额
FROM dbo.product AS p
CROSS APPLY dbo.fn_sales_summary('2026-09-01', '2026-09-30') AS x
WHERE x.商品编号 = p.product_code
ORDER BY p.product_code;
```

预期返回 11 行。

---

## 八、直接运行现成测试脚本

### 方法 1：在 SSMS 中

打开并执行：

```text
session3\week10\test_sales.sql
session3\week10\test_sales_summary.sql
```

每个文件打开后按 `Ctrl+A` 全选，再按 `F5`。

### 方法 2：在命令行

```cmd
cd /d "E:\lzm大学\大三\数据库实验\Database-Systems-Principles-Lab\session3\week10"

sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -W -s "|" ^
  -i test_sales.sql -o result\sales_test.txt

sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -W -s "|" ^
  -i test_sales_summary.sql -o result\sales_summary_test.txt
```

结果文件：

```text
result\sales_test.txt
result\sales_summary_test.txt
```

---

## 九、确认没有改坏业务数据

执行：

```sql
USE HeyTeaStoreDB;
GO

SELECT
    (SELECT COUNT(*) FROM dbo.orders) AS orders_cnt,
    (SELECT COUNT(*) FROM dbo.order_item) AS items_cnt,
    (SELECT COUNT(*) FROM dbo.product) AS products_cnt;
```

预期：

```text
orders_cnt | items_cnt | products_cnt
42         | 71        | 11
```

任务 1、4 都是只读，不应改变任何业务表。

---

## 十、常见问题排查

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| 连接不上 `.\SQLEXPRESS` | 服务未启动/实例名错 | 打开 SQL Server 配置管理器，确认 SQL Server (SQLEXPRESS) 正在运行 |
| 找不到 `HeyTeaStoreDB` | 连到了别的实例或没刷新 | 右键 `Databases` → `Refresh`；确认服务器是 `.\SQLEXPRESS` |
| 执行报“对象不存在” | 数据库下拉框不是 `HeyTeaStoreDB` | 手动选库，或先执行 `USE HeyTeaStoreDB;` |
| 执行 `CREATE OR ALTER` 报语法错 | SSMS 连到了很老的 SQL Server | 本项目是 SQL Server 2022，正常支持；确认实例 |
| 执行测试时只跑了一部分 | 只选中了部分代码 | `Ctrl+A` 全选后按 `F5` |
| 结果窗口看不到第二个结果集 | 只看了第一个表格 | 在 `Results` 窗口向下滚动 |
| 错误信息看不到 | 停在 `Results` 标签 | 点下方 `Messages` 标签 |
| 中文显示乱码 | 客户端编码问题 | 不影响对象执行；以 SSMS 结果为准 |

---

## 十一、给组员看什么

至少把下面内容发给陈建宇/王鹏杰：

1. 对象截图/查询结果：
   - `sp_sales_statistics`
   - `fn_sales_summary`
2. 正常结果：
   - 37 单 / 83 杯 / 折前 2432.00 元 / 优惠 0.00 / 实收 2432.00
   - 商品明细 11 行
3. 异常结果：
   - 错误日期 → `51001`
   - 无销售 → 0/空结果集
4. 文件：
   - `procedure.sql`
   - `function.sql`
   - `test_sales.sql`
   - `test_sales_summary.sql`
   - `result/sales_test.txt`
   - `result/sales_summary_test.txt`
   - `result/黎子木任务结果记录.md`

接口说明一定要说清楚：

- `sp_sales_statistics` 返回两个结果集，页面调用时第二个要用 `nextset()`；
- `fn_sales_summary` 可直接 `SELECT * FROM dbo.fn_sales_summary(?, ?)`；
- 统计口径：`status <> N'已取消'`；
- 日期范围包含结束当天；
- 无销售：过程返回 0 汇总，函数返回 0 行。

## 十二、最终检查清单

- [ ] `procedure.sql` 执行成功
- [ ] `function.sql` 执行成功
- [ ] 对象资源管理器能看到两个对象
- [ ] 正常销售统计：37 / 83 / 2432.00 / 0.00 / 2432.00
- [ ] 商品明细 11 行
- [ ] 无销售：0 / 0 / 0.00 / 0.00 / 0.00，明细 0 行，不报错
- [ ] 错误日期：51001
- [ ] 单日：6 / 9 / 242.00 / 0.00 / 242.00
- [ ] 函数正常：11 行 / 83 / 2432.00
- [ ] 函数无销售/非法日期：0 行
- [ ] 业务表行数仍为 42 / 71 / 11
- [ ] 测试结果文件已保存
- [ ] 已把对象名、参数、返回格式告诉组员
