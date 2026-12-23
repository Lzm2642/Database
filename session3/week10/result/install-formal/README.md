# 第 10 周正式库安装记录

> 数据库：`HeyTeaStoreDB`（SQL Server 2022 Express，实例 `.\SQLEXPRESS`）
> 安装时间：2026-11-18
> 执行人：按陈建宇整合说明执行，黎子木复核

## 一、安装前备份

```text
D:\Program Files\Microsoft SQL Server\MSSQL16.SQLEXPRESS\MSSQL\Backup\HeyTeaStoreDB_before_week10_20261118.bak
```

## 二、安装顺序

```cmd
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d HeyTeaStoreDB -i migration_week10.sql
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d HeyTeaStoreDB -i function.sql
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d HeyTeaStoreDB -i procedure.sql
```

三步退出码均为 `0`。

## 三、安装结果

`orders` 已增加：

- `original_amount`：原价合计
- `discount_rate`：折扣率
- `discount_amount`：优惠金额

已创建：

```text
sp_sales_statistics
fn_sales_summary
sp_inventory_adjust
fn_replenishment_qty
sp_replenishment_quote
sp_discount_quote
fn_discount_rate
fn_discount_amount
```

## 四、正式库验证

执行：

```sql
EXEC dbo.sp_sales_statistics
    @start_date = '2026-09-01',
    @end_date   = '2026-09-30';
```

结果集 1：

```text
订单数 | 销售数量 | 销售金额 | 优惠金额 | 实收金额
37     | 83       | 2432.00  | 0.00     | 2432.00
```

商品明细 11 行。

其他验证：

```text
dbo.fn_replenishment_qty(1, 5000) = 800.00
dbo.sp_discount_quote(1, 120.00, 1) = 0.90 / 12.00
```

## 五、证据文件

- `01_migration_week10.log`
- `02_function.log`
- `03_procedure.log`
- `04_verify.log`

## 六、说明

- 正式库现已具备第 10 周对象，可直接在 SSMS 中重新截取 5 列销售统计截图。
- 旧截图 `result/04-销售统计-正常结果.jpg` 仍为 3 列历史截图，建议替换。
- 测试库侧已有 `result/week10-final-verify/` 的 322 项全量验证记录。
