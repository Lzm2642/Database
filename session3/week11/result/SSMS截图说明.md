# 第 11 周 SSMS 验证截图说明

> 截图来源：2026-11-30 在正式库 `HeyTeaStoreDB` 的 SSMS 验证截图。
> 对应内容：第 11 周触发器/审计表安装后的正式库核对。

| 文件 | 截图内容 | 结论 |
| --- | --- | --- |
| `01-正式库对象-审计表与触发器.png` | 对象资源管理器展开 `HeyTeaStoreDB` | 可见 `dbo.inventory_audit`、`dbo.inventory` 下的 `trg_inv_batch_consistency` / `trg_inventory_audit`、`dbo.orders` 下的 `trg_orders_complete_guard` |
| `02-用户表20与触发器5.png` | 查询 `sys.tables`、`sys.triggers`、`sys.objects` | 用户表 **20** 张；5 个触发器均启用；3 个新增对象存在 |
| `03-role_app权限.png` | 查询 `sys.database_permissions` | `role_app` 对 `inventory_audit`：SELECT=GRANT，INSERT/UPDATE/DELETE=DENY |
| `04-审计回滚验证.png` | 事务内更新库存、查询审计、ROLLBACK | 事务内审计 **1** 行；回滚后 **0** 行，正式库无残留 |

## 结论

- 正式库已安装第 11 周库存审计与订单完成触发器；
- 当前为 20 张用户表、5 个启用触发器；
- 审计表权限符合最小权限要求；
- 审计触发器可记录事务内变化，并随事务回滚一起恢复。
