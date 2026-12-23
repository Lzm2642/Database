/* 王鹏杰：库存审计段。先安装 v1.0 及第 10 周对象，再执行本脚本。
   审计表使用原料快照，保留原料及库存删除前的记录。 */
SET NOCOUNT ON;
GO
IF OBJECT_ID(N'dbo.inventory_audit', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.inventory_audit (
        audit_id BIGINT IDENTITY PRIMARY KEY,
        material_id INT NOT NULL,
        material_code VARCHAR(20) NOT NULL,
        quantity_before DECIMAL(10,2) NOT NULL,
        quantity_after DECIMAL(10,2) NOT NULL,
        delta DECIMAL(10,2) NOT NULL,
        change_type NVARCHAR(20) NOT NULL,
        changed_at DATETIME2 NOT NULL,
        employee_id INT NULL,
        source NVARCHAR(50) NOT NULL,
        CONSTRAINT CK_inventory_audit_delta CHECK (delta = quantity_after - quantity_before),
        CONSTRAINT CK_inventory_audit_type CHECK (
            change_type IN (N'插入', N'增加', N'减少', N'修改', N'删除'))
    );
END;
GO
CREATE OR ALTER TRIGGER dbo.trg_inventory_audit
ON dbo.inventory
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @changed_at DATETIME2 = SYSDATETIME();
    INSERT dbo.inventory_audit (
        material_id, material_code, quantity_before, quantity_after, delta,
        change_type, changed_at, employee_id, source
    )
    SELECT COALESCE(i.material_id, d.material_id), m.material_code,
           COALESCE(d.quantity, 0), COALESCE(i.quantity, 0),
           COALESCE(i.quantity, 0) - COALESCE(d.quantity, 0),
           CASE WHEN d.material_id IS NULL THEN N'插入'
                WHEN i.material_id IS NULL THEN N'删除'
                WHEN i.quantity > d.quantity THEN N'增加'
                WHEN i.quantity < d.quantity THEN N'减少' ELSE N'修改' END,
           @changed_at, TRY_CONVERT(INT, SESSION_CONTEXT(N'employee_id')),
           COALESCE(CONVERT(NVARCHAR(50), SESSION_CONTEXT(N'inventory_source')), N'直接SQL')
    FROM inserted AS i
    FULL OUTER JOIN deleted AS d ON d.material_id = i.material_id
    JOIN dbo.material AS m ON m.material_id = COALESCE(i.material_id, d.material_id);
END;
GO
EXEC sys.sp_settriggerorder N'dbo.trg_inv_batch_consistency', N'First', N'INSERT';
EXEC sys.sp_settriggerorder N'dbo.trg_inv_batch_consistency', N'First', N'UPDATE';
EXEC sys.sp_settriggerorder N'dbo.trg_inventory_audit', N'Last', N'INSERT';
EXEC sys.sp_settriggerorder N'dbo.trg_inventory_audit', N'Last', N'UPDATE';
EXEC sys.sp_settriggerorder N'dbo.trg_inventory_audit', N'Last', N'DELETE';
GO
GRANT SELECT ON dbo.inventory_audit TO role_app;
DENY INSERT, UPDATE, DELETE ON dbo.inventory_audit TO role_app;
GO

/* ============================================================
   陈建宇：订单完成段（第 11 周任务 2 · 分工 §4.3）
   ------------------------------------------------------------
   前置：v1.0 + 第 10 周对象（migration_week10.sql 折扣三列）已安装。
   对象：dbo.trg_orders_complete_guard，挂在 dbo.orders，AFTER UPDATE。
   错误号（分工 §3.4 D1 冻结）：
     52001 订单重复完成（旧/新状态同为已完成，且 status 确实出现在 SET 中）
     52002 订单无明细
     52003 商品不存在 / 明细数量非法（<= 0）
     52004 订单金额不一致（original_amount <> 明细合计，
           或 amount <> original_amount - discount_amount）
     52005 库存或批次异常（原料库存为负、批次剩余为负、库存与批次不一致）
   设计约定：
     · 仅在 UPDATE(status) 时检查——备注、取消、其他状态流转不受影响；
     · 检查按 52001 → 52005 顺序短路，先命中先抛；
     · 一次更新多张订单时任一张不满足即 THROW，整条语句失败并回滚，
       触发器内不写 ROLLBACK（语句级回滚由数据库完成）；
     · 全部基于 inserted / deleted 集合判断，不用单变量保存一行；
     · 库存与批次一致性口径与 trg_inv_batch_consistency 相同：
       只核对「启用批次」的原料，未启用批次的原料不参与 Σ 校验；
     · 金额口径与第 10 周定案一致：unit_price 为折前单价快照，
       original_amount = Σ(quantity × unit_price)，amount = 原价 − 优惠。
   装入本段后，库内触发器共 5 个（原 3 + 审计 1 + 本段 1）。
   ============================================================ */
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER TRIGGER dbo.trg_orders_complete_guard
ON dbo.orders
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF UPDATE(status)
    BEGIN
        DECLARE @msg NVARCHAR(500);

        /* --- 1. 重复完成：旧/新状态同为已完成（52001） --- */
        /* 写法说明：@msg 由「违规订单聚合子查询」整体赋值——
           没有违规行时聚合结果为 NULL，@msg 保持 NULL，不抛错。 */
        SELECT @msg = (SELECT N'订单重复完成：' + STRING_AGG(CONVERT(NVARCHAR(20), order_no), N',')
                       FROM (SELECT TOP (3) i.order_no
                             FROM inserted AS i
                             JOIN deleted AS d ON d.order_id = i.order_id
                             WHERE d.status = N'已完成' AND i.status = N'已完成'
                             ORDER BY i.order_id) AS bad);
        IF @msg IS NOT NULL
            THROW 52001, @msg, 1;

        /* 以下检查只针对「本次被置为已完成」的订单行 */
        IF EXISTS (SELECT 1 FROM inserted WHERE status = N'已完成')
        BEGIN
            /* --- 2. 无明细（52002） --- */
            SELECT @msg = (SELECT N'订单无明细，不能完成：' + STRING_AGG(CONVERT(NVARCHAR(20), order_no), N',')
                           FROM (SELECT TOP (3) i.order_no
                                 FROM inserted AS i
                                 WHERE i.status = N'已完成'
                                   AND NOT EXISTS (SELECT 1 FROM dbo.order_item AS oi
                                                   WHERE oi.order_id = i.order_id)
                                 ORDER BY i.order_id) AS bad);
            IF @msg IS NOT NULL
                THROW 52002, @msg, 1;

            /* --- 3. 商品不存在 / 数量非法（52003） --- */
            SELECT @msg = (SELECT N'订单明细商品不存在或数量非法：' + STRING_AGG(CONVERT(NVARCHAR(20), order_no), N',')
                           FROM (SELECT DISTINCT TOP (3) i.order_no
                                 FROM inserted AS i
                                 JOIN dbo.order_item AS oi ON oi.order_id = i.order_id
                                 WHERE i.status = N'已完成'
                                   AND (oi.quantity <= 0
                                        OR NOT EXISTS (SELECT 1 FROM dbo.product AS p
                                                       WHERE p.product_id = oi.product_id))
                                 ORDER BY i.order_no) AS bad);
            IF @msg IS NOT NULL
                THROW 52003, @msg, 1;

            /* --- 4. 金额不一致（52004） --- */
            SELECT @msg = (SELECT N'订单金额与明细不一致：' + STRING_AGG(CONVERT(NVARCHAR(20), order_no), N',')
                           FROM (SELECT TOP (3) i.order_no
                                 FROM inserted AS i
                                 WHERE i.status = N'已完成'
                                   AND (i.original_amount <> ISNULL((SELECT SUM(CAST(oi.quantity AS DECIMAL(10, 2)) * oi.unit_price)
                                                                     FROM dbo.order_item AS oi
                                                                     WHERE oi.order_id = i.order_id), 0)
                                        OR i.amount <> i.original_amount - i.discount_amount)
                                 ORDER BY i.order_id) AS bad);
            IF @msg IS NOT NULL
                THROW 52004, @msg, 1;

            /* --- 5. 库存或批次异常（52005） --- */
            /* 基础配方兼容历史订单；预扣流水覆盖实际消耗的加料，以及下单后
               已从配方移除的原料。按订单、原料去重，避免串查其他订单。 */
            ;WITH related_material AS (
                SELECT i.order_id, r.material_id
                FROM inserted AS i
                JOIN dbo.order_item AS oi ON oi.order_id = i.order_id
                JOIN dbo.recipe AS r ON r.product_id = oi.product_id
                WHERE i.status = N'已完成'
                UNION
                SELECT i.order_id, l.material_id
                FROM inserted AS i
                JOIN dbo.inventory_log AS l ON l.order_id = i.order_id
                WHERE i.status = N'已完成' AND l.change_type = N'预扣'
            )
            SELECT @msg = (SELECT N'订单相关原料库存或批次异常：' + STRING_AGG(CONVERT(NVARCHAR(20), order_no), N',')
                           FROM (SELECT DISTINCT TOP (3) i.order_no
                                 FROM inserted AS i
                                 JOIN related_material AS r ON r.order_id = i.order_id
                                 JOIN dbo.inventory AS inv ON inv.material_id = r.material_id
                                 WHERE i.status = N'已完成'
                                   AND (inv.quantity < 0
                                        OR EXISTS (SELECT 1 FROM dbo.material_batch AS b
                                                   WHERE b.material_id = r.material_id
                                                     AND b.remaining_quantity < 0)
                                        OR (EXISTS (SELECT 1 FROM dbo.material_batch AS b2
                                                    WHERE b2.material_id = r.material_id)
                                            AND inv.quantity <> (SELECT SUM(b3.remaining_quantity)
                                                                 FROM dbo.material_batch AS b3
                                                                 WHERE b3.material_id = r.material_id)))
                                 ORDER BY i.order_no) AS bad);
            IF @msg IS NOT NULL
                THROW 52005, @msg, 1;
        END
    END
END;
GO
