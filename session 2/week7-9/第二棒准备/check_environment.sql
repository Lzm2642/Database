/* 第二棒只读环境核查。不会创建对象或修改业务数据。
   运行前用 -d 指定 HeyTeaStoreDB；不要在 master 执行。
   sqlcmd -S . -E -C -b -d HeyTeaStoreDB -i check_environment.sql
*/
SET NOCOUNT ON;
IF DB_NAME() <> N'HeyTeaStoreDB'
    THROW 50100, N'检查目标必须是 HeyTeaStoreDB。', 1;

SELECT N'环境' AS section, @@SERVERNAME AS server_name, DB_NAME() AS database_name,
       CAST(SERVERPROPERTY('ProductVersion') AS varchar(30)) AS version,
       ORIGINAL_LOGIN() AS login_name, USER_NAME() AS database_user,
       IS_SRVROLEMEMBER('sysadmin') AS is_sysadmin,
       IS_MEMBER('db_owner') AS is_db_owner;

SELECT N'结构指纹' AS section,
 (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0) AS tables_count,
 (SELECT COUNT(*) FROM sys.key_constraints WHERE type='PK') AS pk_count,
 (SELECT COUNT(*) FROM sys.foreign_keys) AS fk_count,
 (SELECT COUNT(*) FROM sys.key_constraints WHERE type='UQ') AS uq_count,
 (SELECT COUNT(*) FROM sys.check_constraints) AS ck_count,
 (SELECT COUNT(*) FROM sys.default_constraints) AS df_count,
 (SELECT COUNT(*) FROM sys.views WHERE is_ms_shipped=0) AS views_count,
 (SELECT COUNT(*) FROM sys.triggers WHERE parent_class=1 AND is_ms_shipped=0) AS triggers_count;

SELECT N'触发器' AS section, name, OBJECT_NAME(parent_id) AS table_name, is_disabled
FROM sys.triggers WHERE parent_class=1 AND is_ms_shipped=0 ORDER BY name;
SELECT N'视图' AS section, name FROM sys.views WHERE is_ms_shipped=0 ORDER BY name;

SELECT N'业务基线' AS section,
 (SELECT COUNT(*) FROM dbo.orders) AS orders_count,
 (SELECT COUNT(*) FROM dbo.orders WHERE status<>N'已取消') AS effective_orders,
 (SELECT COUNT(*) FROM dbo.order_item) AS items_count,
 (SELECT SUM(amount) FROM dbo.orders WHERE status<>N'已取消') AS effective_amount,
 (SELECT SUM(i.quantity) FROM dbo.order_item i JOIN dbo.orders o ON o.order_id=i.order_id
  WHERE o.status<>N'已取消') AS effective_cups,
 (SELECT COUNT(*) FROM dbo.inventory) AS inventory_rows,
 (SELECT COUNT(*) FROM dbo.material_batch) AS batch_rows,
 (SELECT COUNT(*) FROM dbo.inventory_log) AS log_rows;

SELECT N'金额不一致订单' AS section,o.order_id,o.amount,ISNULL(x.total,0) AS detail_total
FROM dbo.orders o OUTER APPLY
 (SELECT SUM(quantity*unit_price) AS total FROM dbo.order_item WHERE order_id=o.order_id) x
WHERE x.total IS NULL OR o.amount<>x.total;

SELECT N'批次数量不一致' AS section,i.material_id,i.quantity,SUM(b.remaining_quantity) AS batch_total
FROM dbo.inventory i JOIN dbo.material_batch b ON b.material_id=i.material_id
GROUP BY i.material_id,i.quantity HAVING i.quantity<>SUM(b.remaining_quantity);

DECLARE @now datetime=GETDATE();
SELECT N'批次效期统计' AS section,@now AS checked_at,COUNT(*) AS batch_count,
 SUM(CASE WHEN expire_time<=@now THEN 1 ELSE 0 END) AS expired_count
FROM dbo.material_batch;
SELECT N'批次可用量' AS section,m.material_code,i.quantity AS book_quantity,
 SUM(b.remaining_quantity) AS all_batch_quantity,
 SUM(CASE WHEN b.in_time<=@now AND b.expire_time>@now AND b.status IN(N'在库',N'已开封')
          THEN b.remaining_quantity ELSE 0 END) AS usable_quantity
FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id
JOIN dbo.material_batch b ON b.material_id=i.material_id
GROUP BY m.material_code,i.quantity ORDER BY m.material_code;

SELECT N'第二棒商品与配方' AS section,p.product_id,p.product_code,p.price,p.status,
 m.material_code,r.quantity AS per_cup,i.quantity AS book_quantity
FROM dbo.product p JOIN dbo.recipe r ON r.product_id=p.product_id
JOIN dbo.material m ON m.material_id=r.material_id
JOIN dbo.inventory i ON i.material_id=m.material_id
WHERE p.product_code IN ('P002','P004','P005','P008')
ORDER BY p.product_code,m.material_code;

SELECT N'排队历史订单预扣情况' AS section,o.order_id,o.status,o.pay_time,
 (SELECT COUNT(*) FROM dbo.inventory_log l WHERE l.order_id=o.order_id AND l.change_type=N'预扣') AS hold_rows
FROM dbo.orders o WHERE o.status=N'排队中';

SELECT N'旧角色与授权' AS section,pr.name AS role_name,OBJECT_NAME(p.major_id) AS object_name,
 p.permission_name,p.state_desc
FROM sys.database_permissions p JOIN sys.database_principals pr ON pr.principal_id=p.grantee_principal_id
WHERE p.class=1 AND pr.name IN(N'role_clerk',N'role_stockkeeper',N'role_store_manager',N'role_app')
 AND OBJECT_NAME(p.major_id) IN(N'orders',N'order_item',N'recipe',N'inventory',N'material_batch',N'inventory_log')
ORDER BY pr.name,object_name,p.permission_name;

SELECT N'当前连接对象权限' AS section,v.object_name,
 HAS_PERMS_BY_NAME(v.object_name,'OBJECT','SELECT') AS can_select,
 HAS_PERMS_BY_NAME(v.object_name,'OBJECT','INSERT') AS can_insert,
 HAS_PERMS_BY_NAME(v.object_name,'OBJECT','UPDATE') AS can_update,
 HAS_PERMS_BY_NAME(v.object_name,'OBJECT','DELETE') AS can_delete
FROM (VALUES('dbo.orders'),('dbo.order_item'),('dbo.recipe'),('dbo.inventory'),
 ('dbo.material_batch'),('dbo.inventory_log')) v(object_name);

/* 本脚本检查未开发前的归档基线；应用写入后可能合理偏离。
   不符时返回非零，不能仅凭SELECT执行成功就判定环境通过。 */
IF (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0)<>19
 OR (SELECT COUNT(*) FROM sys.key_constraints WHERE type='PK')<>19
 OR (SELECT COUNT(*) FROM sys.foreign_keys)<>28
 OR (SELECT COUNT(*) FROM sys.key_constraints WHERE type='UQ')<>13
 OR (SELECT COUNT(*) FROM sys.check_constraints)<>47
 OR (SELECT COUNT(*) FROM sys.default_constraints)<>24
 OR (SELECT COUNT(*) FROM sys.views WHERE is_ms_shipped=0)<>4
 OR (SELECT COUNT(*) FROM sys.triggers WHERE parent_class=1 AND is_ms_shipped=0)<>3
 OR EXISTS(SELECT 1 FROM sys.triggers WHERE parent_class=1 AND is_ms_shipped=0 AND is_disabled=1)
 OR EXISTS(SELECT 1 FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1)
 OR EXISTS(SELECT 1 FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1)
    THROW 50106, N'结构、启用状态或约束可信状态与v1.0基线不符。', 1;
IF OBJECT_ID(N'dbo.trg_inv_batch_consistency',N'TR') IS NULL
 OR OBJECT_ID(N'dbo.trg_material_new_inventory',N'TR') IS NULL
 OR OBJECT_ID(N'dbo.trg_restore_requires_hold',N'TR') IS NULL
 OR OBJECT_ID(N'dbo.v_order_detail',N'V') IS NULL
 OR OBJECT_ID(N'dbo.v_product_sales',N'V') IS NULL
 OR OBJECT_ID(N'dbo.v_inventory_status',N'V') IS NULL
 OR OBJECT_ID(N'dbo.v_member_consumption',N'V') IS NULL
    THROW 50107, N'缺少预期名称的触发器或视图。', 1;
IF (SELECT COUNT(*) FROM dbo.orders)<>42
 OR (SELECT COUNT(*) FROM dbo.orders WHERE status<>N'已取消')<>37
 OR (SELECT COUNT(*) FROM dbo.order_item)<>71
 OR ISNULL((SELECT SUM(amount) FROM dbo.orders WHERE status<>N'已取消'),-1)<>2432.00
 OR ISNULL((SELECT SUM(i.quantity) FROM dbo.order_item i JOIN dbo.orders o ON o.order_id=i.order_id
            WHERE o.status<>N'已取消'),-1)<>83
 OR (SELECT COUNT(*) FROM dbo.inventory)<>18
 OR (SELECT COUNT(*) FROM dbo.material_batch)<>12
 OR (SELECT COUNT(*) FROM dbo.inventory_log)<>46
    THROW 50108, N'业务数据与开发前基线不符，请检查输出；不要自动覆盖现有数据。', 1;
IF EXISTS(SELECT 1 FROM dbo.orders o OUTER APPLY
 (SELECT SUM(quantity*unit_price) AS total FROM dbo.order_item WHERE order_id=o.order_id) x
 WHERE x.total IS NULL OR o.amount<>x.total)
 OR EXISTS(SELECT 1 FROM dbo.inventory i JOIN dbo.material_batch b ON b.material_id=i.material_id
 GROUP BY i.material_id,i.quantity HAVING i.quantity<>SUM(b.remaining_quantity))
    THROW 50109, N'存在订单金额或批次库存不一致。', 1;
SELECT N'PASS：开发前结构与业务基线检查通过；不代表应用权限或业务事务测试通过。' AS result;
