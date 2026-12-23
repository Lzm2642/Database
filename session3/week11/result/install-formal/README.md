# 第 11 周正式库安装记录

> 数据库：`HeyTeaStoreDB`（SQL Server 2022 Express，实例 `.\SQLEXPRESS`）
> 安装时间：2026-11-30
> 执行内容：第 11 周 `trigger.sql`（库存审计段 + 订单完成段）

## 一、安装前备份

```text
D:\Program Files\Microsoft SQL Server\MSSQL16.SQLEXPRESS\MSSQL\Backup\HeyTeaStoreDB_before_week11_20261130.bak
```

## 二、安装

```cmd
sqlcmd -S .\SQLEXPRESS -E -C -b -f 65001 -d HeyTeaStoreDB -i session3\week11\trigger.sql
```

退出码：`0`。

## 三、安装结果

`HeyTeaStoreDB` 当前：

- 用户表：**20 张**（19 张业务表 + `inventory_audit`）
- 启用触发器：**5 个**

```text
trg_inv_batch_consistency      inventory
trg_inventory_audit            inventory
trg_material_new_inventory     material
trg_orders_complete_guard      orders
trg_restore_requires_hold      inventory_log
```

- `inventory_audit` 表已创建；
- 库存审计触发器已设置为一组库存触发器的 `Last`；
- 订单完成触发器已创建在 `orders` 上；
- `role_app` 对 `inventory_audit` 只读（SELECT），无 INSERT/UPDATE/DELETE。

## 四、安装后验证

1. 对象存在、触发器启用：`02_verify.log`
2. 审计触发器事务回滚验证：`03_audit_rollback_test.log`

回滚测试结果：

```text
事务内审计行数：1
回滚后审计行数：0
```

说明：正式库审计触发器可以在事务内记录变化，且事务回滚时审计记录一起回滚，不会留下独立失败日志。

## 五、SSMS 验证截图

- `../01-正式库对象-审计表与触发器.png`
- `../02-用户表20与触发器5.png`
- `../03-role_app权限.png`
- `../04-审计回滚验证.png`

截图说明见 `../SSMS截图说明.md`。

## 六、说明

- 正式库已具备第 11 周触发器和审计表，可直接用于演示；
- 测试库侧的全量验证仍以 `result/final/` 和 `result/final-rerun/` 为准（326 项通过）；
- 签字页仍由各成员本人填写。
