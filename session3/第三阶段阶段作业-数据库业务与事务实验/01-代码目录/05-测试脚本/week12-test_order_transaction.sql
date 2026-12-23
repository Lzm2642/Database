/* ============================================================
   第 12 周 · 订单完成事务测试（陈建宇 · 任务 2）
   ------------------------------------------------------------
   前置：一次性测试库已安装 v1.0、第 6 周迁移、第 10 周对象、
         第 11 周 trigger.sql（含 trg_orders_complete_guard）、
         第 12 周 order_transaction.sql。
   运行：sqlcmd -S <server> -E -C -b -f 65001 -d <一次性测试库> -i test_order_transaction.sql
         （从 session3/week12 目录运行；统一入口见 test_week12.sql）

   【测试策略】
     1. 夹具（建有效批次、建各色待完成订单）先提交，随后把整库基线拍进
        #base_* 临时表，之后每条用例结束都用 sp_w12_assert_baseline 对比基线；
     2. 正向用例真的 COMMIT（验证提交真的落盘），断言完再调用
        sp_w12_restore_baseline 把库恢复到基线，保证用例之间互不影响；
     3. 拒绝用例依赖存储过程自身的回滚，断言错误号后直接对比基线——
        基线一致即证明「没有部分写入」。

   用例矩阵（输入 / 预期 / 错误号 / 是否部分写入）：
   ┌─────┬────────────────────────────────────────┬────────┬────────┬──────────┐
   │ 用例 │ 输入                                    │ 预期    │ 错误号  │ 部分写入 │
   ├─────┼────────────────────────────────────────┼────────┼────────┼──────────┤
   │ A1  │ 42 号（制作中，1 条明细，无预扣流水）    │ 提交    │ —      │ 否       │
   │ A2  │ 41 号（排队中，2 条明细，5 种原料）      │ 提交    │ —      │ 否       │
   │ A3  │ 已有预扣流水的制作中订单                 │ 提交    │ —      │ 不重复扣 │
   │ B1  │ 订单号不存在                            │ 拒绝    │ 54001  │ 否       │
   │ B2  │ 已完成订单再完成                        │ 拒绝    │ 54001  │ 否       │
   │ B3  │ 已取消订单完成                          │ 拒绝    │ 54001  │ 否       │
   │ B4  │ 无明细订单完成                          │ 拒绝    │ 54002  │ 否       │
   │ B5  │ 明细引用不存在的商品                    │ 拒绝    │ 54002  │ 否       │
   │ B6  │ original_amount ≠ Σ(数量×单价)          │ 拒绝    │ 54003  │ 否       │
   │ B7  │ amount ≠ original_amount − 优惠          │ 拒绝    │ 54003  │ 否       │
   │ B8  │ 需求超过库存                            │ 拒绝    │ 54004  │ 否       │
   │ B9  │ 只有过期批次可用                        │ 拒绝    │ 54004  │ 否       │
   │ B10 │ 注入失败（无预扣，已扣库存后抛错）      │ 回滚    │ 54007  │ 否       │
   │ B11 │ 注入失败（有预扣）                      │ 回滚    │ 54007  │ 否       │
   └─────┴────────────────────────────────────────┴────────┴────────┴──────────┘

   说明：
   · 种子批次大多在 2026-09 过期（库内时间已到 12 月），夹具为芝士奶盖粉(7)、
     西柚果粒(13) 各补一条 2027-12-31 到期的有效批次，并把库存同步加上同样数量，
     以维持「库存 = Σ 批次剩余」不变式；这是补数据，不改业务表结构。
   · B5 通过事务外 NOCHECK 关闭外码后插一条指向不存在商品的明细，再 CKECK 回来
     （数据库 FK 正常时会先拦截，过程检查是第二道防线）。
   ============================================================ */
SET NOCOUNT ON;
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]W2Test[_]%'
    THROW 53200, N'请使用一次性测试库', 1;
IF @@TRANCOUNT <> 0
    THROW 53200, N'请在独立连接中运行测试', 1;
IF OBJECT_ID(N'dbo.sp_complete_order', N'P') IS NULL
    THROW 53200, N'请先安装 order_transaction.sql', 1;
IF OBJECT_ID(N'dbo.trg_orders_complete_guard', N'TR') IS NULL
    THROW 53200, N'请先安装第 11 周 trigger.sql（订单完成触发器是最后防线）', 1;
GO
/* orders 有筛选唯一索引，sqlcmd 默认 QUOTED_IDENTIFIER OFF 会让写订单报表 1934 */
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================
   一、基线断言 / 恢复（测试辅助过程，仅存在于一次性测试库）
   ============================================================ */
CREATE OR ALTER PROCEDURE dbo.sp_w12_assert_baseline
    @label NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    IF OBJECT_ID(N'tempdb..#base_orders', N'U') IS NULL
        THROW 53200, N'请先运行 test_order_transaction.sql 建立基线', 1;

    IF EXISTS (SELECT order_id, status, make_start_time, finish_time FROM dbo.orders
               EXCEPT
               SELECT order_id, status, make_start_time, finish_time FROM #base_orders)
       OR EXISTS (SELECT order_id, status, make_start_time, finish_time FROM #base_orders
                  EXCEPT
                  SELECT order_id, status, make_start_time, finish_time FROM dbo.orders)
        THROW 53201, N'订单状态与基线不一致（存在部分写入或未恢复）', 1;

    IF EXISTS (SELECT material_id, quantity FROM dbo.inventory
               EXCEPT
               SELECT material_id, quantity FROM #base_inventory)
       OR EXISTS (SELECT material_id, quantity FROM #base_inventory
                  EXCEPT
                  SELECT material_id, quantity FROM dbo.inventory)
        THROW 53202, N'库存与基线不一致（存在部分扣减或未恢复）', 1;

    IF EXISTS (SELECT batch_id, remaining_quantity, status FROM dbo.material_batch
               EXCEPT
               SELECT batch_id, remaining_quantity, status FROM #base_batch)
       OR EXISTS (SELECT batch_id, remaining_quantity, status FROM #base_batch
                  EXCEPT
                  SELECT batch_id, remaining_quantity, status FROM dbo.material_batch)
        THROW 53203, N'批次余量与基线不一致（存在部分扣减或未恢复）', 1;

    IF (SELECT COUNT_BIG(*) FROM dbo.inventory_log)
       <> (SELECT val FROM #base_meta WHERE name = N'log_count')
       OR ISNULL((SELECT MAX(log_id) FROM dbo.inventory_log), 0)
       <> (SELECT val FROM #base_meta WHERE name = N'log_max')
        THROW 53204, N'库存流水有新写入（回滚或恢复不完整）', 1;

    IF (SELECT COUNT_BIG(*) FROM dbo.inventory_audit)
       <> (SELECT val FROM #base_meta WHERE name = N'audit_count')
       OR ISNULL((SELECT MAX(audit_id) FROM dbo.inventory_audit), 0)
       <> (SELECT val FROM #base_meta WHERE name = N'audit_max')
        THROW 53205, N'审计表有新写入（回滚或恢复不完整）', 1;

    PRINT N'  [基线一致] ' + @label;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_w12_restore_baseline
AS
BEGIN
    SET NOCOUNT ON;
    IF OBJECT_ID(N'tempdb..#base_orders', N'U') IS NULL
        THROW 53200, N'请先运行 test_order_transaction.sql 建立基线', 1;

    DECLARE @log_max BIGINT = (SELECT val FROM #base_meta WHERE name = N'log_max');
    DECLARE @audit_max BIGINT = (SELECT val FROM #base_meta WHERE name = N'audit_max');

    /* 1. 订单状态回退 */
    UPDATE o
    SET status = b.status,
        make_start_time = b.make_start_time,
        finish_time = b.finish_time
    FROM dbo.orders AS o
    JOIN #base_orders AS b ON b.order_id = o.order_id
    WHERE o.status <> b.status
       OR ISNULL(o.make_start_time, '19000101') <> ISNULL(b.make_start_time, '19000101')
       OR ISNULL(o.finish_time, '19000101') <> ISNULL(b.finish_time, '19000101');

    /* 2. 删掉本次新增的流水与审计 */
    DELETE FROM dbo.inventory_log WHERE log_id > @log_max;
    DELETE FROM dbo.inventory_audit WHERE audit_id > @audit_max;

    /* 3. 批次先恢复、库存后恢复（保持 Σ 不变式，避免触发器拦截） */
    UPDATE mb
    SET remaining_quantity = b.remaining_quantity,
        status = b.status
    FROM dbo.material_batch AS mb
    JOIN #base_batch AS b ON b.batch_id = mb.batch_id
    WHERE mb.remaining_quantity <> b.remaining_quantity OR mb.status <> b.status;

    UPDATE i
    SET quantity = b.quantity
    FROM dbo.inventory AS i
    JOIN #base_inventory AS b ON b.material_id = i.material_id
    WHERE i.quantity <> b.quantity;

    /* 4. 恢复动作本身也会写审计，再清一次 */
    DELETE FROM dbo.inventory_audit WHERE audit_id > @audit_max;
END;
GO

/* ============================================================
   二、夹具：有效批次 + 各色待完成订单（提交，作为基线的一部分）
   ============================================================ */
DECLARE @oid_nodetail INT, @oid_badproduct INT, @oid_badamt INT, @oid_badpay INT,
        @oid_short INT, @oid_expired INT, @oid_fail INT, @oid_pre INT, @oid_pre2 INT;
DECLARE @fix7 INT, @fix13 INT;
DECLARE @now DATETIME = GETDATE();

/* 夹具必须从干净库开始，否则会残留上次的订单与批次 */
IF EXISTS (SELECT 1 FROM dbo.orders WHERE order_no LIKE N'W12T-%')
   OR EXISTS (SELECT 1 FROM dbo.material_batch WHERE batch_no LIKE N'W12FIX-%')
    THROW 53202, N'测试库已有上次夹具残留，请换一个全新一次性测试库', 1;

/* 夹具之前的原始水位，供脚本末尾清理夹具时回到「测试前」状态 */
CREATE TABLE #orig (name VARCHAR(20) PRIMARY KEY, val BIGINT NOT NULL);
INSERT #orig (name, val)
SELECT 'log_max',   ISNULL(MAX(log_id), 0)   FROM dbo.inventory_log
UNION ALL SELECT 'audit_max', ISNULL(MAX(audit_id), 0) FROM dbo.inventory_audit;

/* 2.1 芝士奶盖粉(7)、西柚果粒(13) 的种子批次都在 9 月过期，
       补一条 2027-12-31 到期的有效批次，并同步抬库存以维持 Σ 不变式 */
INSERT dbo.material_batch (material_id, batch_no, in_quantity, remaining_quantity,
                           in_time, expire_time, status)
VALUES (7,  'W12FIX-M007', 300, 300, DATEADD(minute, -5, @now), '2027-12-31 23:59', N'在库'),
       (13, 'W12FIX-M013', 300, 300, DATEADD(minute, -5, @now), '2027-12-31 23:59', N'在库');
SELECT @fix7 = batch_id FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007';
SELECT @fix13 = batch_id FROM dbo.material_batch WHERE batch_no = N'W12FIX-M013';
UPDATE dbo.inventory SET quantity = quantity + 300 WHERE material_id IN (7, 13);

/* 2.2 各色待完成订单 */
INSERT dbo.orders (order_no, pickup_no, source, amount, original_amount,
                   discount_rate, discount_amount, status, make_start_time)
VALUES (N'W12T-NODTL', N'W12N1', N'到店', 0.00, 0.00, 1.00, 0.00, N'排队中', NULL);
SET @oid_nodetail = SCOPE_IDENTITY();

INSERT dbo.orders (order_no, pickup_no, source, amount, original_amount,
                   discount_rate, discount_amount, status)
VALUES (N'W12T-BADPRD', N'W12N2', N'到店', 25.00, 25.00, 1.00, 0.00, N'排队中');
SET @oid_badproduct = SCOPE_IDENTITY();

INSERT dbo.orders (order_no, pickup_no, source, amount, original_amount,
                   discount_rate, discount_amount, status)
VALUES (N'W12T-ORIG', N'W12N3', N'到店', 30.00, 30.00, 1.00, 0.00, N'排队中');
SET @oid_badamt = SCOPE_IDENTITY();

INSERT dbo.orders (order_no, pickup_no, source, amount, original_amount,
                   discount_rate, discount_amount, status)
VALUES (N'W12T-PAY', N'W12N4', N'到店', 20.00, 25.00, 1.00, 0.00, N'排队中');
SET @oid_badpay = SCOPE_IDENTITY();

INSERT dbo.orders (order_no, pickup_no, source, amount, original_amount,
                   discount_rate, discount_amount, status)
VALUES (N'W12T-SHORT', N'W12N5', N'到店', 28000.00, 28000.00, 1.00, 0.00, N'排队中');
SET @oid_short = SCOPE_IDENTITY();

INSERT dbo.orders (order_no, pickup_no, source, amount, original_amount,
                   discount_rate, discount_amount, status)
VALUES (N'W12T-EXPIRE', N'W12N6', N'到店', 30.00, 30.00, 1.00, 0.00, N'排队中');
SET @oid_expired = SCOPE_IDENTITY();

INSERT dbo.orders (order_no, pickup_no, source, amount, original_amount,
                   discount_rate, discount_amount, status, make_start_time)
VALUES (N'W12T-FAIL', N'W12N7', N'到店', 25.00, 25.00, 1.00, 0.00, N'制作中', DATEADD(minute, -3, @now));
SET @oid_fail = SCOPE_IDENTITY();

INSERT dbo.orders (order_no, pickup_no, source, amount, original_amount,
                   discount_rate, discount_amount, status, make_start_time)
VALUES (N'W12T-PRE', N'W12N8', N'到店', 25.00, 25.00, 1.00, 0.00, N'制作中', DATEADD(minute, -6, @now));
SET @oid_pre = SCOPE_IDENTITY();

INSERT dbo.orders (order_no, pickup_no, source, amount, original_amount,
                   discount_rate, discount_amount, status, make_start_time)
VALUES (N'W12T-PRE2', N'W12N9', N'到店', 25.00, 25.00, 1.00, 0.00, N'制作中', DATEADD(minute, -2, @now));
SET @oid_pre2 = SCOPE_IDENTITY();

/* 明细：商品 7 = 茉莉花茶 6 + 奶盖粉 30；商品 9 = 鲜牛乳 150 + 果葡糖浆 15 + 黑糖珍珠 60 */
INSERT dbo.order_item (order_id, product_id, quantity, unit_price)
VALUES (@oid_badamt,     7,   1, 25.00),   -- original 30 ≠ 25
       (@oid_badpay,     7,   1, 25.00),   -- amount 20 ≠ 25 − 0
       (@oid_short,      1,   1000, 28.00),-- 需绿妍 5000、奶盖粉 30000、草莓 80000
       (@oid_expired,    9,   1, 30.00),   -- 鲜牛乳/黑糖珍珠只有过期批次
       (@oid_fail,       7,   1, 25.00),
       (@oid_pre,        7,   1, 25.00),
       (@oid_pre2,       7,   1, 25.00);
GO

/* 2.3 B5 用：指向不存在商品的明细（关闭外码插入后立刻恢复约束状态） */
ALTER TABLE dbo.order_item NOCHECK CONSTRAINT FK_order_item_product;
GO
INSERT dbo.order_item (order_id, product_id, quantity, unit_price)
SELECT order_id, 999, 1, 25.00 FROM dbo.orders WHERE order_no = N'W12T-BADPRD';
GO
ALTER TABLE dbo.order_item CHECK CONSTRAINT FK_order_item_product;
GO

/* 2.4 模拟应用层「下单即预扣」：W12T-PRE / W12T-PRE2 各扣一次，
       让 A3、B11 走「已有预扣流水」分支 */
DECLARE @oid INT, @fix7 INT = (SELECT batch_id FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007');
DECLARE @now DATETIME = GETDATE();
DECLARE pre_cur CURSOR LOCAL FAST_FORWARD FOR
    SELECT order_id FROM dbo.orders WHERE order_no IN (N'W12T-PRE', N'W12T-PRE2') ORDER BY order_id;
OPEN pre_cur;
FETCH NEXT FROM pre_cur INTO @oid;
WHILE @@FETCH_STATUS = 0
BEGIN
    /* 商品 7 每杯：茉莉花茶(2) 6、奶盖粉(7) 30 */
    UPDATE dbo.material_batch SET remaining_quantity = remaining_quantity - 30 WHERE batch_id = @fix7;
    UPDATE dbo.inventory SET quantity = quantity - 30 WHERE material_id = 7;
    UPDATE dbo.inventory SET quantity = quantity - 6  WHERE material_id = 2;
    INSERT dbo.inventory_log (material_id, batch_id, change_type, quantity, change_time,
                              employee_id, order_id, remark)
    VALUES (7, @fix7, N'预扣', -30, @now, 2, @oid, N'下单预扣'),
           (2, NULL,  N'预扣',  -6, @now, 2, @oid, N'下单预扣');
    FETCH NEXT FROM pre_cur INTO @oid;
END
CLOSE pre_cur;
DEALLOCATE pre_cur;
GO

/* ============================================================
   三、拍基线
   ============================================================ */
CREATE TABLE #base_orders (
    order_id INT PRIMARY KEY, status NVARCHAR(10) NOT NULL,
    make_start_time DATETIME NULL, finish_time DATETIME NULL);
INSERT #base_orders (order_id, status, make_start_time, finish_time)
SELECT order_id, status, make_start_time, finish_time FROM dbo.orders;

CREATE TABLE #base_inventory (material_id INT PRIMARY KEY, quantity DECIMAL(10, 2) NOT NULL);
INSERT #base_inventory (material_id, quantity) SELECT material_id, quantity FROM dbo.inventory;

CREATE TABLE #base_batch (
    batch_id INT PRIMARY KEY, remaining_quantity DECIMAL(10, 2) NOT NULL, status NVARCHAR(10) NOT NULL);
INSERT #base_batch (batch_id, remaining_quantity, status)
SELECT batch_id, remaining_quantity, status FROM dbo.material_batch;

CREATE TABLE #base_meta (name VARCHAR(20) PRIMARY KEY, val BIGINT NOT NULL);
INSERT #base_meta (name, val)
SELECT 'log_count',   COUNT_BIG(*) FROM dbo.inventory_log
UNION ALL SELECT 'log_max',   ISNULL(MAX(log_id), 0) FROM dbo.inventory_log
UNION ALL SELECT 'audit_count', COUNT_BIG(*) FROM dbo.inventory_audit
UNION ALL SELECT 'audit_max',   ISNULL(MAX(audit_id), 0) FROM dbo.inventory_audit;

/* 基线自身必须满足「有批次原料 库存 = Σ 批次剩余」，否则后面的
   扣减用例即使通过也没有意义 */
IF EXISTS (SELECT 1 FROM dbo.inventory AS i
           WHERE EXISTS (SELECT 1 FROM dbo.material_batch AS b WHERE b.material_id = i.material_id)
             AND i.quantity <> (SELECT SUM(b2.remaining_quantity) FROM dbo.material_batch AS b2
                                WHERE b2.material_id = i.material_id))
    THROW 53206, N'基线不满足「库存 = Σ 批次剩余」，请检查夹具', 1;

DECLARE @n_orders INT = (SELECT COUNT(*) FROM #base_orders);
DECLARE @n_inv    INT = (SELECT COUNT(*) FROM #base_inventory);
DECLARE @n_batch  INT = (SELECT COUNT(*) FROM #base_batch);
DECLARE @n_log    BIGINT = (SELECT val FROM #base_meta WHERE name = N'log_count');
DECLARE @n_audit  BIGINT = (SELECT val FROM #base_meta WHERE name = N'audit_count');
PRINT N'基线：订单 ' + CAST(@n_orders AS NVARCHAR(10)) + N' 条，库存 '
    + CAST(@n_inv AS NVARCHAR(10)) + N' 行，批次 ' + CAST(@n_batch AS NVARCHAR(10))
    + N' 行，流水 ' + CAST(@n_log AS NVARCHAR(20)) + N' 条，审计 '
    + CAST(@n_audit AS NVARCHAR(20)) + N' 条';
GO

/* ============================================================
   四、A 组：正向用例（真提交 → 断言 → 恢复基线）
   ============================================================ */
PRINT N'--- A1：42 号（制作中，商品 7×2，无预扣流水）---';
DECLARE @inv2 DECIMAL(10, 2), @inv7 DECIMAL(10, 2), @b7 DECIMAL(10, 2),
        @log_cnt BIGINT, @audit_cnt BIGINT, @ms DATETIME, @log_max BIGINT;

SET @inv2  = (SELECT quantity FROM dbo.inventory WHERE material_id = 2);
SET @inv7  = (SELECT quantity FROM dbo.inventory WHERE material_id = 7);
SET @b7    = (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007');
SET @log_cnt = (SELECT COUNT_BIG(*) FROM dbo.inventory_log);
SET @ms    = (SELECT make_start_time FROM dbo.orders WHERE order_id = 42);
SET @log_max = (SELECT val FROM #base_meta WHERE name = N'log_max');
SET @audit_cnt = (SELECT COUNT_BIG(*) FROM dbo.inventory_audit);

EXEC dbo.sp_complete_order @order_id = 42, @operator_id = 2;

IF (SELECT status FROM dbo.orders WHERE order_id = 42) <> N'已完成'
    THROW 53210, N'A1 失败：订单状态未变为已完成', 1;
IF (SELECT finish_time FROM dbo.orders WHERE order_id = 42) IS NULL
    THROW 53211, N'A1 失败：finish_time 未写入', 1;
IF (SELECT make_start_time FROM dbo.orders WHERE order_id = 42) <> @ms
    THROW 53212, N'A1 失败：原本已有的 make_start_time 被改写', 1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id = 2) <> @inv2 - 12
    THROW 53213, N'A1 失败：茉莉花茶应扣 12', 1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id = 7) <> @inv7 - 60
    THROW 53214, N'A1 失败：奶盖粉应扣 60', 1;
IF (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007') <> @b7 - 60
    THROW 53215, N'A1 失败：批次余量未同步扣减（Σ 不变式会失衡）', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.inventory_log) <> @log_cnt + 2
    THROW 53216, N'A1 失败：应新增 2 条流水（无批次 1 条 + 批次 1 条）', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.inventory_log WHERE log_id > @log_max AND change_type = N'预扣'
    AND order_id = 42) <> 2
    THROW 53217, N'A1 失败：新增流水未挂到该订单', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.inventory_audit) <= @audit_cnt
    THROW 53218, N'A1 失败：第 11 周审计触发器没有记录库存变化', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.inventory_audit WHERE audit_id > (SELECT val FROM #base_meta WHERE name = N'audit_max')
               AND source = N'sp_complete_order')
    THROW 53219, N'A1 失败：审计来源未标记为 sp_complete_order', 1;
PRINT N'  [A1 通过] 状态已提交、库存按配方扣减、流水与审计齐全';

EXEC dbo.sp_w12_restore_baseline;
EXEC dbo.sp_w12_assert_baseline @label = N'A1 已恢复基线';
GO

PRINT N'--- A2：41 号（排队中，商品 3×2 + 商品 5×3，5 种原料）---';
DECLARE @inv1 DECIMAL(10,2), @inv7 DECIMAL(10,2), @inv11 DECIMAL(10,2),
        @inv13 DECIMAL(10,2), @inv18 DECIMAL(10,2), @b1 DECIMAL(10,2),
        @b7 DECIMAL(10,2), @b13 DECIMAL(10,2), @log_cnt BIGINT, @log_max BIGINT;
SET @inv1  = (SELECT quantity FROM dbo.inventory WHERE material_id = 1);
SET @inv7  = (SELECT quantity FROM dbo.inventory WHERE material_id = 7);
SET @inv11 = (SELECT quantity FROM dbo.inventory WHERE material_id = 11);
SET @inv13 = (SELECT quantity FROM dbo.inventory WHERE material_id = 13);
SET @inv18 = (SELECT quantity FROM dbo.inventory WHERE material_id = 18);
SET @b1  = (SELECT SUM(remaining_quantity) FROM dbo.material_batch WHERE material_id = 1);
SET @b7  = (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007');
SET @b13 = (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M013');
SET @log_cnt = (SELECT COUNT_BIG(*) FROM dbo.inventory_log);

EXEC dbo.sp_complete_order @order_id = 41, @operator_id = 2;

IF (SELECT status FROM dbo.orders WHERE order_id = 41) <> N'已完成'
    THROW 53220, N'A2 失败：41 号未完成', 1;
IF (SELECT make_start_time FROM dbo.orders WHERE order_id = 41) IS NULL
    THROW 53221, N'A2 失败：排队中订单完成后未补 make_start_time', 1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id = 1)  <> @inv1  - 23.40  THROW 53222, N'A2 失败：绿妍茶叶应扣 23.40', 1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id = 7)  <> @inv7  - 117  THROW 53223, N'A2 失败：奶盖粉应扣 117', 1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id = 11) <> @inv11 - 312 THROW 53224, N'A2 失败：芒果果肉应扣 312', 1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id = 13) <> @inv13 - 78  THROW 53225, N'A2 失败：西柚果粒应扣 78', 1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id = 18) <> @inv18 - 156 THROW 53226, N'A2 失败：椰浆应扣 156', 1;
IF (SELECT SUM(remaining_quantity) FROM dbo.material_batch WHERE material_id = 1) <> @b1 - 23.40
    THROW 53227, N'A2 失败：绿妍批次未同步扣减', 1;
IF (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007') <> @b7 - 117
    THROW 53228, N'A2 失败：奶盖粉批次未同步扣减', 1;
IF (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M013') <> @b13 - 78
    THROW 53229, N'A2 失败：西柚批次未同步扣减', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.inventory_log) <> @log_cnt + 5
    THROW 53230, N'A2 失败：应新增 5 条流水（3 个有批次 + 2 个无批次）', 1;
/* 完成动作本身不能把库存扣成负数或破坏 Σ 不变式 */
IF EXISTS (SELECT 1 FROM dbo.inventory i
           WHERE i.quantity < 0
              OR (EXISTS (SELECT 1 FROM dbo.material_batch b WHERE b.material_id = i.material_id)
                  AND i.quantity <> (SELECT SUM(b2.remaining_quantity) FROM dbo.material_batch b2
                                     WHERE b2.material_id = i.material_id)))
    THROW 53231, N'A2 失败：扣减后库存/批次不变式被破坏', 1;
PRINT N'  [A2 通过] 多商品多原料、有批次与无批次混合扣减正确';

EXEC dbo.sp_w12_restore_baseline;
EXEC dbo.sp_w12_assert_baseline @label = N'A2 已恢复基线';
GO

PRINT N'--- A3：已有预扣流水的订单不得重复扣库存 ---';
DECLARE @oid INT = (SELECT order_id FROM dbo.orders WHERE order_no = N'W12T-PRE');
DECLARE @inv2 DECIMAL(10,2) = (SELECT quantity FROM dbo.inventory WHERE material_id = 2);
DECLARE @inv7 DECIMAL(10,2) = (SELECT quantity FROM dbo.inventory WHERE material_id = 7);
DECLARE @b7 DECIMAL(10,2) = (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007');
DECLARE @log_cnt BIGINT = (SELECT COUNT_BIG(*) FROM dbo.inventory_log);

EXEC dbo.sp_complete_order @order_id = @oid, @operator_id = 2;

IF (SELECT status FROM dbo.orders WHERE order_id = @oid) <> N'已完成'
    THROW 53240, N'A3 失败：订单未完成', 1;
IF (SELECT quantity FROM dbo.inventory WHERE material_id = 2) <> @inv2
   OR (SELECT quantity FROM dbo.inventory WHERE material_id = 7) <> @inv7
   OR (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007') <> @b7
    THROW 53241, N'A3 失败：已有预扣流水却被再次扣减（重复扣库存）', 1;
IF (SELECT COUNT_BIG(*) FROM dbo.inventory_log) <> @log_cnt
    THROW 53242, N'A3 失败：不应新增流水', 1;
PRINT N'  [A3 通过] 有预扣流水时只更新状态，库存与流水一行未动';

EXEC dbo.sp_w12_restore_baseline;
EXEC dbo.sp_w12_assert_baseline @label = N'A3 已恢复基线';
GO

/* ============================================================
   五、B 组：拒绝用例（断言错误号 + 基线一致）
   ============================================================ */
PRINT N'--- B1：订单不存在 → 54001 ---';
BEGIN TRY
    EXEC dbo.sp_complete_order @order_id = 999999, @operator_id = 2;
    THROW 53250, N'B1 失败：不存在的订单竟然完成成功', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54001
        THROW 53251, N'B1 失败：错误号不是 54001', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B1';
GO

PRINT N'--- B2：已完成订单重复完成 → 54001 ---';
BEGIN TRY
    EXEC dbo.sp_complete_order @order_id = 1, @operator_id = 2;
    THROW 53252, N'B2 失败：已完成订单被再次完成', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54001
        THROW 53253, N'B2 失败：错误号不是 54001', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B2';
GO

PRINT N'--- B3：已取消订单完成 → 54001 ---';
BEGIN TRY
    EXEC dbo.sp_complete_order @order_id = 4, @operator_id = 2;
    THROW 53254, N'B3 失败：已取消订单被完成', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54001
        THROW 53255, N'B3 失败：错误号不是 54001', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B3';
GO

PRINT N'--- B4：无明细订单 → 54002 ---';
BEGIN TRY
    DECLARE @oid_case INT = (SELECT order_id FROM dbo.orders WHERE order_no = N'W12T-NODTL');
    EXEC dbo.sp_complete_order @order_id = @oid_case, @operator_id = 2;
    THROW 53256, N'B4 失败：无明细订单完成成功', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54002
        THROW 53257, N'B4 失败：错误号不是 54002', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B4';
GO

PRINT N'--- B5：明细引用不存在的商品 → 54002 ---';
BEGIN TRY
    DECLARE @oid_case INT = (SELECT order_id FROM dbo.orders WHERE order_no = N'W12T-BADPRD');
    EXEC dbo.sp_complete_order @order_id = @oid_case, @operator_id = 2;
    THROW 53258, N'B5 失败：商品不存在的订单完成成功', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54002
        THROW 53259, N'B5 失败：错误号不是 54002', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B5';
GO

PRINT N'--- B6：original_amount ≠ Σ(数量×单价) → 54003 ---';
BEGIN TRY
    DECLARE @oid_case INT = (SELECT order_id FROM dbo.orders WHERE order_no = N'W12T-ORIG');
    EXEC dbo.sp_complete_order @order_id = @oid_case, @operator_id = 2;
    THROW 53260, N'B6 失败：原价不符的订单完成成功', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54003
        THROW 53261, N'B6 失败：错误号不是 54003', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B6';
GO

PRINT N'--- B7：amount ≠ 原价 − 优惠 → 54003 ---';
BEGIN TRY
    DECLARE @oid_case INT = (SELECT order_id FROM dbo.orders WHERE order_no = N'W12T-PAY');
    EXEC dbo.sp_complete_order @order_id = @oid_case, @operator_id = 2;
    THROW 53262, N'B7 失败：实收不符的订单完成成功', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54003
        THROW 53263, N'B7 失败：错误号不是 54003', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B7';
GO

PRINT N'--- B8：需求超过库存 → 54004 ---';
BEGIN TRY
    DECLARE @oid_case INT = (SELECT order_id FROM dbo.orders WHERE order_no = N'W12T-SHORT');
    EXEC dbo.sp_complete_order @order_id = @oid_case, @operator_id = 2;
    THROW 53264, N'B8 失败：库存不足的订单完成成功', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54004
        THROW 53265, N'B8 失败：错误号不是 54004', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B8';
GO

PRINT N'--- B9：只有过期批次可用 → 54004 ---';
BEGIN TRY
    DECLARE @oid_case INT = (SELECT order_id FROM dbo.orders WHERE order_no = N'W12T-EXPIRE');
    EXEC dbo.sp_complete_order @order_id = @oid_case, @operator_id = 2;
    THROW 53266, N'B9 失败：只能靠过期批次完成的订单竟然成功', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54004
        THROW 53267, N'B9 失败：错误号不是 54004', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B9';
GO

PRINT N'--- B10：注入失败（无预扣路径，已扣库存后抛错）→ 54007 且全部回滚 ---';
DECLARE @oid_case INT = (SELECT order_id FROM dbo.orders WHERE order_no = N'W12T-FAIL');
/* 自增值不会被回滚：如果失败点确实在「已写入之后」，回滚后
   IDENT_CURRENT 会比回滚前大，而表里的 MAX(id) 仍等于基线——
   两者一起构成「先写入、后整体回滚」的直接证据。 */
DECLARE @ident_log BIGINT = IDENT_CURRENT('dbo.inventory_log');
DECLARE @ident_audit BIGINT = IDENT_CURRENT('dbo.inventory_audit');
BEGIN TRY
    EXEC dbo.sp_complete_order @order_id = @oid_case, @operator_id = 2, @simulate_failure = 1;
    THROW 53268, N'B10 失败：注入失败却没有抛错', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54007
        THROW 53269, N'B10 失败：错误号不是 54007', 1;
END CATCH
IF IDENT_CURRENT('dbo.inventory_log') <= @ident_log
    THROW 53272, N'B10 失败：无法证明「先扣库存后抛错」——流水自增值未推进', 1;
IF IDENT_CURRENT('dbo.inventory_audit') <= @ident_audit
    THROW 53273, N'B10 失败：无法证明「先写审计后抛错」——审计自增值未推进', 1;
EXEC dbo.sp_w12_assert_baseline @label = N'B10（库存/批次/流水/审计/订单状态全部回到基线）';
GO

PRINT N'--- B11：注入失败（有预扣路径）→ 54007 且状态不变 ---';
BEGIN TRY
    DECLARE @oid_case INT = (SELECT order_id FROM dbo.orders WHERE order_no = N'W12T-PRE2');
    EXEC dbo.sp_complete_order @order_id = @oid_case, @operator_id = 2, @simulate_failure = 1;
    THROW 53270, N'B11 失败：注入失败却没有抛错', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 54007
        THROW 53271, N'B11 失败：错误号不是 54007', 1;
END CATCH
EXEC dbo.sp_w12_assert_baseline @label = N'B11';
GO

/* ============================================================
   六、清理夹具：让本脚本能在同一个库里重复运行
   ------------------------------------------------------------
   顺序：夹具订单的流水 → 明细 → 订单 → 批次 → 库存（-300）
        → 审计。批次先删、库存后减，Σ 不变式在库存 UPDATE 时
        仍然成立，不会被 trg_inv_batch_consistency 拦截。
   ============================================================ */
DECLARE @fix7 INT = (SELECT batch_id FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007');
DECLARE @fix13 INT = (SELECT batch_id FROM dbo.material_batch WHERE batch_no = N'W12FIX-M013');
DECLARE @audit0 BIGINT = (SELECT val FROM #orig WHERE name = N'audit_max');
DECLARE @log0 BIGINT = (SELECT val FROM #orig WHERE name = N'log_max');
/* 夹具批次可能已被预扣用例消耗一部分，回退库存时按「实际剩余量」减，
   不能写死 300，否则会破坏 Σ 不变式 */
DECLARE @take7 DECIMAL(10, 2) = (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M007');
DECLARE @take13 DECIMAL(10, 2) = (SELECT remaining_quantity FROM dbo.material_batch WHERE batch_no = N'W12FIX-M013');

DELETE FROM dbo.inventory_log
WHERE order_id IN (SELECT order_id FROM dbo.orders WHERE order_no LIKE N'W12T-%')
   OR log_id > @log0;

DELETE FROM dbo.order_item
WHERE order_id IN (SELECT order_id FROM dbo.orders WHERE order_no LIKE N'W12T-%');

DELETE FROM dbo.orders WHERE order_no LIKE N'W12T-%';

DELETE FROM dbo.material_batch WHERE batch_no IN (N'W12FIX-M007', N'W12FIX-M013');

UPDATE dbo.inventory SET quantity = quantity - @take7 WHERE material_id = 7;
UPDATE dbo.inventory SET quantity = quantity - @take13 WHERE material_id = 13;

DELETE FROM dbo.inventory_audit WHERE audit_id > @audit0;

DROP TABLE #orig;

/* ============================================================
   七、汇总（清理后的库应与测试前一致）
   ============================================================ */
DECLARE @orders BIGINT = (SELECT COUNT_BIG(*) FROM dbo.orders);
DECLARE @items  BIGINT = (SELECT COUNT_BIG(*) FROM dbo.order_item);
DECLARE @logs   BIGINT = (SELECT COUNT_BIG(*) FROM dbo.inventory_log);
DECLARE @audits BIGINT = (SELECT COUNT_BIG(*) FROM dbo.inventory_audit);

SELECT N'订单完成事务专项通过' AS result, @orders AS orders, @items AS items,
       @logs AS inventory_log, @audits AS inventory_audit;

DROP PROCEDURE IF EXISTS dbo.sp_w12_assert_baseline;
DROP PROCEDURE IF EXISTS dbo.sp_w12_restore_baseline;
GO
