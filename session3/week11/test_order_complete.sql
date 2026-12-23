/* ============================================================
   第 11 周 · 订单完成触发器测试（陈建宇）
   ------------------------------------------------------------
   前置：一次性测试库已安装 v1.0、第 10 周对象、trigger.sql
         （含王鹏杰库存审计段 + 陈建宇订单完成段）。
   运行：sqlcmd -S <server> -E -C -b -f 65001 -d <一次性测试库> -i test_order_complete.sql
         （统一入口见 test_week11.sql）
   说明：所有测试数据回滚，正式库与测试库基线数据不变。

   用例矩阵（输入 / 预期 / 错误号 / 是否部分写入）：
   ┌────┬──────────────────────────────┬────────┬────────┬──────────┐
   │ 用例 │ 输入                          │ 预期    │ 错误号  │ 部分写入 │
   ├────┼──────────────────────────────┼────────┼────────┼──────────┤
   │ A1 │ 42 号制作中→已完成（单行）      │ 成功    │ —      │ 否       │
   │ A2 │ 两条合法订单一次更新完成        │ 成功    │ —      │ 否       │
   │ A3 │ 已完成订单改备注（不触发检查）  │ 成功    │ —      │ 否       │
   │ A4 │ 排队中→制作中（非完成不检查）  │ 成功    │ —      │ 否       │
   │ A5 │ 无明细订单→制作中（不检查）    │ 成功    │ —      │ 否       │
   │ A6 │ 仅加料原料零库存且批次一致       │ 成功    │ —      │ 否       │
   │ B1 │ 已完成订单再改回已完成          │ 拒绝    │ 52001  │ 否       │
   │ B2 │ 无明细订单置为已完成            │ 拒绝    │ 52002  │ 否       │
   │ B3 │ 明细引用不存在的商品            │ 拒绝    │ 52003  │ 否       │
   │ B4 │ 明细数量为 0                   │ 拒绝    │ 52003  │ 否       │
   │ B5 │ original_amount ≠ 明细合计    │ 拒绝    │ 52004  │ 否       │
   │ B6 │ amount ≠ 原价 − 优惠           │ 拒绝    │ 52004  │ 否       │
   │ B7 │ 配方原料库存与批次不一致        │ 拒绝    │ 52005  │ 否       │
   │ B8 │ 两张订单一次更新，一张无明细    │ 整批拒绝│ 52002  │ 否       │
   │ B9 │ 仅加料原料库存与批次不一致       │ 拒绝    │ 52005  │ 否       │
   └────┴──────────────────────────────┴────────┴────────┴──────────┘
   B3 / B4 通过事务内 NOCHECK 约束构造反例（数据库 CHECK/FK 正常时应
   先拦截，触发器检查是第二道防线），事务回滚后约束状态一并还原。
   ============================================================ */
SET NOCOUNT ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 52100, N'请使用一次性测试库', 1;
IF @@TRANCOUNT <> 0 THROW 52100, N'请在独立连接中运行测试', 1;
IF OBJECT_ID(N'dbo.trg_orders_complete_guard', N'TR') IS NULL
    THROW 52100, N'请先安装 trigger.sql（订单完成段）', 1;
GO
/* orders 上有筛选唯一索引（取餐号、平台单号），
   sqlcmd 默认 QUOTED_IDENTIFIER OFF 会让 INSERT/UPDATE 报 1934，必须显式打开。 */
SET QUOTED_IDENTIFIER ON;
GO

DECLARE @order_count  BIGINT = (SELECT COUNT_BIG(*) FROM dbo.orders);
DECLARE @item_count   BIGINT = (SELECT COUNT_BIG(*) FROM dbo.order_item);
DECLARE @audit_count  BIGINT = (SELECT COUNT_BIG(*) FROM dbo.inventory_audit);
DECLARE @err INT = 0;
DECLARE @oid INT, @oid1 INT, @oid2 INT, @oid7 INT;
DECLARE @mat INT, @prd INT;

/* ============================================================
   A 组：正向用例（一个大事务，结束统一回滚）
   ============================================================ */
BEGIN TRANSACTION;
BEGIN TRY
    /* A1 正常完成：42 号 制作中 → 已完成（单行） */
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = 42;
    IF (SELECT status FROM dbo.orders WHERE order_id = 42) <> N'已完成'
        THROW 52100, N'A1 失败：42 号订单未能正常完成', 1;

    /* A2 两条合法订单一次更新全部完成（多行正向） */
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0001', N'W11T1', N'到店', 28.00, 28.00, 1.00, 0.00, N'制作中'),
           (N'W11T0002', N'W11T2', N'到店', 28.00, 28.00, 1.00, 0.00, N'制作中');
    SELECT @oid1 = order_id FROM dbo.orders WHERE order_no = N'W11T0001';
    SELECT @oid2 = order_id FROM dbo.orders WHERE order_no = N'W11T0002';
    INSERT dbo.order_item(order_id, product_id, quantity, unit_price)
    VALUES (@oid1, 1, 1, 28.00), (@oid2, 1, 1, 28.00);

    UPDATE dbo.orders SET status = N'已完成' WHERE order_id IN (@oid1, @oid2);
    IF (SELECT COUNT(*) FROM dbo.orders
        WHERE order_id IN (@oid1, @oid2) AND status <> N'已完成') <> 0
        THROW 52100, N'A2 失败：合法多行完成未全部生效', 1;

    /* A3 已完成订单改备注：status 未出现在 SET 中，不触发检查 */
    UPDATE dbo.orders SET remark = N'完成段不误伤备注修改' WHERE order_id = 1;

    /* A4 排队中 → 制作中：状态更新但不是完成，不做完成检查 */
    UPDATE dbo.orders SET status = N'制作中', make_start_time = GETDATE() WHERE order_id = 41;
    IF (SELECT status FROM dbo.orders WHERE order_id = 41) <> N'制作中'
        THROW 52100, N'A4 失败：非完成的状态流转被误伤', 1;

    /* A5 无明细订单 → 制作中：只有置为「已完成」才检查明细 */
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0003', N'W11T3', N'到店', 0.00, 0.00, 1.00, 0.00, N'制作中');
    UPDATE dbo.orders SET status = N'排队中' WHERE order_no = N'W11T0003';

    /* A6 加料原料有正常批次、且不在基础配方中：仍可正常完成。
       零剩余也是合法库存；完成订单不应再次扣减它。 */
    INSERT dbo.material(material_code, material_name, unit, cost_price)
    VALUES ('W11T-ADD-OK', N'完成测试加料', N'克', 1.00);
    SET @mat = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.material_batch(material_id, batch_no, in_quantity,
                              remaining_quantity, expire_time)
    VALUES (@mat, 'W11T-ADD-OK', 1.00, 0.00, DATEADD(day, 30, GETDATE()));
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0004', N'W11T4', N'到店', 28.00, 28.00, 1.00, 0.00, N'制作中');
    SET @oid = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.order_item(order_id, product_id, quantity, unit_price)
    VALUES (@oid, 1, 1, 28.00);
    INSERT dbo.inventory_log(material_id, change_type, quantity, order_id)
    VALUES (@mat, N'预扣', -1.00, @oid);
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = @oid;
    IF (SELECT status FROM dbo.orders WHERE order_id = @oid) <> N'已完成'
       OR (SELECT quantity FROM dbo.inventory WHERE material_id = @mat) <> 0
        THROW 52100, N'A6 失败：正常加料订单未完成或重复扣减库存', 1;

    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

/* A 组回滚核验：基线订单状态与行数全部还原 */
IF (SELECT status FROM dbo.orders WHERE order_id = 42) <> N'制作中'
    THROW 52100, N'A 组失败：42 号订单状态未随回滚还原', 1;
IF (SELECT status FROM dbo.orders WHERE order_id = 41) <> N'排队中'
    THROW 52100, N'A 组失败：41 号订单状态未随回滚还原', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.orders) <> @order_count
   OR (SELECT COUNT_BIG(*) FROM dbo.order_item) <> @item_count
   OR (SELECT COUNT_BIG(*) FROM dbo.inventory_audit) <> @audit_count
    THROW 52100, N'A 组失败：回滚后行数基线不符', 1;

/* ============================================================
   B 组：拒绝用例（每个用例独立事务，失败即整体回滚）
   ============================================================ */

/* B1 重复完成：已完成 → 已完成（52001） */
SET @err = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = 1;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF @err <> 52001
    THROW 52100, N'B1 失败：重复完成未按 52001 拒绝', 1;
IF (SELECT status FROM dbo.orders WHERE order_id = 1) <> N'已完成'
    THROW 52100, N'B1 失败：拒绝后订单状态被改动', 1;

/* B2 无明细（52002）：订单插入与完成同一事务，回滚后不应残留 */
SET @err = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0100', N'W11A1', N'到店', 0.00, 0.00, 1.00, 0.00, N'制作中');
    SET @oid = CONVERT(INT, SCOPE_IDENTITY());
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = @oid;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF @err <> 52002
    THROW 52100, N'B2 失败：无明细完成未按 52002 拒绝', 1;
IF EXISTS (SELECT 1 FROM dbo.orders WHERE order_no = N'W11T0100')
    THROW 52100, N'B2 失败：拒绝后残留半条订单数据', 1;

/* B3 商品不存在（52003）：事务内临时停用外码构造反例 */
SET @err = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    ALTER TABLE dbo.order_item NOCHECK CONSTRAINT FK_order_item_product;
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0101', N'W11A2', N'到店', 20.00, 20.00, 1.00, 0.00, N'制作中');
    SET @oid = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.order_item(order_id, product_id, quantity, unit_price)
    VALUES (@oid, 999, 1, 20.00);
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = @oid;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF @err <> 52003
    THROW 52100, N'B3 失败：商品不存在未按 52003 拒绝', 1;
IF EXISTS (SELECT 1 FROM dbo.orders WHERE order_no = N'W11T0101')
    THROW 52100, N'B3 失败：拒绝后残留半条订单数据', 1;

/* B4 数量非法（52003）：事务内临时停用数量检查构造反例 */
SET @err = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    ALTER TABLE dbo.order_item NOCHECK CONSTRAINT CK_order_item_quantity;
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0102', N'W11A3', N'到店', 0.00, 0.00, 1.00, 0.00, N'制作中');
    SET @oid = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.order_item(order_id, product_id, quantity, unit_price)
    VALUES (@oid, 1, 0, 20.00);
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = @oid;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF @err <> 52003
    THROW 52100, N'B4 失败：数量非法未按 52003 拒绝', 1;
IF EXISTS (SELECT 1 FROM dbo.orders WHERE order_no = N'W11T0102')
    THROW 52100, N'B4 失败：拒绝后残留半条订单数据', 1;

/* B5 原价与明细合计不一致（52004） */
SET @err = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0103', N'W11A4', N'到店', 999.00, 999.00, 1.00, 0.00, N'制作中');
    SET @oid = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.order_item(order_id, product_id, quantity, unit_price)
    VALUES (@oid, 1, 1, 28.00);
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = @oid;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF @err <> 52004
    THROW 52100, N'B5 失败：原价不一致未按 52004 拒绝', 1;
IF EXISTS (SELECT 1 FROM dbo.orders WHERE order_no = N'W11T0103')
    THROW 52100, N'B5 失败：拒绝后残留半条订单数据', 1;

/* B6 实收金额与 原价 − 优惠 不一致（52004） */
SET @err = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0104', N'W11A5', N'到店', 20.00, 28.00, 1.00, 0.00, N'制作中');
    SET @oid = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.order_item(order_id, product_id, quantity, unit_price)
    VALUES (@oid, 1, 1, 28.00);
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = @oid;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF @err <> 52004
    THROW 52100, N'B6 失败：实收不一致未按 52004 拒绝', 1;
IF EXISTS (SELECT 1 FROM dbo.orders WHERE order_no = N'W11T0104')
    THROW 52100, N'B6 失败：拒绝后残留半条订单数据', 1;

/* B7 库存与批次不一致（52005）：
   批次侧直接插入不经过 inventory 触发器（trg_inv_batch_consistency 只挂
   inventory 写入），构造 Σ批次(5) ≠ 库存(0) 的反例。 */
SET @err = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.material(material_code, material_name, unit, cost_price)
    VALUES ('W11T-M1', N'订单完成测试原料', N'克', 1.00);
    SET @mat = CONVERT(INT, SCOPE_IDENTITY());
    /* trg_material_new_inventory 自动建库存行，数量 0 */
    INSERT dbo.product(product_code, product_name, category_id, price, status)
    VALUES ('W11T-P1', N'订单完成测试商品', 1, 20.00, N'在售');
    SET @prd = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.recipe(product_id, material_id, quantity)
    VALUES (@prd, @mat, 1.000);
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0105', N'W11A6', N'到店', 20.00, 20.00, 1.00, 0.00, N'制作中');
    SET @oid7 = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.order_item(order_id, product_id, quantity, unit_price)
    VALUES (@oid7, @prd, 1, 20.00);
    INSERT dbo.material_batch(material_id, batch_no, in_quantity,
                              remaining_quantity, expire_time)
    VALUES (@mat, 'W11T-B1', 5.00, 5.00, DATEADD(day, 30, GETDATE()));
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = @oid7;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF @err <> 52005
    THROW 52100, N'B7 失败：库存批次不一致未按 52005 拒绝', 1;
IF EXISTS (SELECT 1 FROM dbo.orders WHERE order_no = N'W11T0105')
   OR EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'W11T-M1')
    THROW 52100, N'B7 失败：拒绝后残留半条数据', 1;

/* B8 多行一张非法：42 号（合法）+ 无明细订单（非法）整批拒绝（52002），
   验证不会出现「合法那张被部分完成」。 */
SET @err = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.orders(order_no, pickup_no, source, amount, original_amount,
                      discount_rate, discount_amount, status)
    VALUES (N'W11T0106', N'W11A7', N'到店', 0.00, 0.00, 1.00, 0.00, N'制作中');
    SET @oid = CONVERT(INT, SCOPE_IDENTITY());
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id IN (42, @oid);
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF @err <> 52002
    THROW 52100, N'B8 失败：多行更新未按 52002 整批拒绝', 1;
IF (SELECT status FROM dbo.orders WHERE order_id = 42) <> N'制作中'
    THROW 52100, N'B8 失败：多行失败出现部分完成（42 号被改动）', 1;
IF EXISTS (SELECT 1 FROM dbo.orders WHERE order_no = N'W11T0106')
    THROW 52100, N'B8 失败：拒绝后残留半条订单数据', 1;

/* B9 仅实际预扣的加料原料异常（不属于基础配方）：应按 52005 拒绝。
   借用合法的 42 号订单，补一条加料预扣流水，再从批次侧构造不一致。 */
SET @err = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    INSERT dbo.material(material_code, material_name, unit, cost_price)
    VALUES ('W11T-ADD-BAD', N'完成测试异常加料', N'克', 1.00);
    SET @mat = CONVERT(INT, SCOPE_IDENTITY());
    INSERT dbo.material_batch(material_id, batch_no, in_quantity,
                              remaining_quantity, expire_time)
    VALUES (@mat, 'W11T-ADD-BAD', 5.00, 5.00, DATEADD(day, 30, GETDATE()));
    INSERT dbo.inventory_log(material_id, change_type, quantity, order_id)
    VALUES (@mat, N'预扣', -1.00, 42);
    UPDATE dbo.orders SET status = N'已完成' WHERE order_id = 42;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    SET @err = ERROR_NUMBER();
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
END CATCH;
IF @err <> 52005
    THROW 52100, N'B9 失败：仅加料原料异常未按 52005 拒绝', 1;
IF (SELECT status FROM dbo.orders WHERE order_id = 42) <> N'制作中'
   OR EXISTS (SELECT 1 FROM dbo.material WHERE material_code = 'W11T-ADD-BAD')
    THROW 52100, N'B9 失败：状态未还原或残留加料测试数据', 1;

/* ============================================================
   收尾核验：基线不变、无测试残留、触发器就位
   ============================================================ */
IF (SELECT COUNT_BIG(*) FROM dbo.orders WHERE order_no LIKE N'W11T%') <> 0
    THROW 52100, N'收尾失败：存在 W11T 前缀残留数据', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.orders) <> @order_count
   OR (SELECT COUNT_BIG(*) FROM dbo.order_item) <> @item_count
   OR (SELECT COUNT_BIG(*) FROM dbo.inventory_audit) <> @audit_count
    THROW 52100, N'收尾失败：行数基线不符', 1;
IF (SELECT COUNT_BIG(*) FROM sys.triggers
    WHERE name IN (N'trg_inv_batch_consistency', N'trg_material_new_inventory',
                   N'trg_restore_requires_hold', N'trg_inventory_audit',
                   N'trg_orders_complete_guard')) <> 5
    THROW 52100, N'收尾失败：触发器数量不是 5 个', 1;

SELECT N'订单完成专项通过' AS result,
       @order_count AS orders_before,
       (SELECT COUNT_BIG(*) FROM dbo.orders) AS orders_after,
       @item_count AS items_before,
       (SELECT COUNT_BIG(*) FROM dbo.order_item) AS items_after,
       @audit_count AS audit_before,
       (SELECT COUNT_BIG(*) FROM dbo.inventory_audit) AS audit_after;
GO
