/* ============================================================
   第 12 周 · 订单完成事务（陈建宇 · 任务 2）
   ------------------------------------------------------------
   对象：dbo.sp_complete_order(@order_id INT, @operator_id INT = NULL,
                              @simulate_failure BIT = 0)
   前置：v1.0 + 第 6 周迁移 + 第 10 周折扣字段/函数/过程 + 第 11 周 trigger.sql
         （第 11 周订单完成触发器是本过程的最后一道防线，两者口径必须一致）
   运行：sqlcmd -S <server> -E -C -b -f 65001 -d <库> -i order_transaction.sql

   【事务顺序】（对应任务书 §3.2）
     1. 锁订单行（UPDLOCK + HOLDLOCK），检查订单存在且状态为「排队中 / 制作中」；
     2. 检查至少一条明细、商品存在、数量 > 0；
     3. 核对 original_amount = Σ(quantity × unit_price) 与
        amount = original_amount - discount_amount；
     4. 查 inventory_log 是否已有该订单的「预扣」流水：
          · 有 → 先校验耗料清单完整，再只更新状态，绝不重复扣减；
          · 无 → 对历史基础配方/明文杯型订单补扣一次；无可靠清单的应用定制单拒绝；
     5. @simulate_failure = 1 时在状态更新前主动 THROW（失败注入点必须落在
        已经写入部分数据之后，用来验证回滚）；
     6. 更新 status = 已完成、finish_time，排队中订单补 make_start_time；
     7. 提交；任一步失败整体回滚。

   【为什么完成时通常不扣库存】
     应用层下单时已按配方预扣批次/库存并写「预扣」流水（week7-9 order_service）。
     完成时再扣一次会把库存扣成两倍，所以必须先查预扣流水再决定。

   【库存不变式】
     有批次记录的原料必须满足 inventory.quantity = Σ material_batch.remaining_quantity
     （trg_inv_batch_consistency 在 inventory 的 AFTER UPDATE 上强制）。
     因此扣减顺序固定为「先批次、后库存」，两者扣同一个数量。

   【错误号】（任务书 §3.5）
     54001 订单不存在 / 状态不允许完成 / 操作员工无效
     54002 订单无明细 / 明细商品不存在 / 数量非法
     54003 数量或金额不一致
     54004 库存不足 / 缺库存记录 / 批次异常 / 有效批次不足
     54007 测试注入的模拟失败

   【与第 11 周触发器的分工】
     本过程是业务入口，负责事务与库存；触发器是最后防线，负责拒绝绕过过程的
     直接 UPDATE。正常路径上过程先拦，触发器只在有人直接改 orders 时兜底。
   ============================================================ */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE dbo.sp_complete_order
    @order_id         INT,
    @operator_id      INT = NULL,
    @simulate_failure BIT = 0
AS
BEGIN
    SET NOCOUNT ON;

    /* ---------- 参数：保留旧签名的NULL默认值，但业务校验要求有效店长/店员 ---------- */
    IF @order_id IS NULL
        THROW 54001, N'订单编号必填', 1;
    IF @simulate_failure IS NULL
        SET @simulate_failure = 0;

    DECLARE @outer BIT = CASE WHEN @@TRANCOUNT > 0 THEN 1 ELSE 0 END;
    DECLARE @now DATETIME = GETDATE();

    DECLARE @status   NVARCHAR(10) = NULL,
            @order_no VARCHAR(20)  = NULL,
            @original DECIMAL(10, 2) = NULL,
            @amount   DECIMAL(10, 2) = NULL,
            @discount DECIMAL(10, 2) = NULL;

    DECLARE @item_sum DECIMAL(18, 4) = NULL;
    DECLARE @prehold  INT = 0;
    DECLARE @log_rows INT = 0;
    DECLARE @stock_action NVARCHAR(20);

    DECLARE @material_id INT, @qty_need DECIMAL(10, 2);
    DECLARE @inv_qty DECIMAL(10, 2), @batch_count INT, @batch_total DECIMAL(10, 2),
            @taken DECIMAL(10, 2);

    /* 会话上下文：让第 11 周审计触发器把来源记成 sp_complete_order 而不是「直接SQL」 */
    DECLARE @previous_employee SQL_VARIANT = SESSION_CONTEXT(N'employee_id');
    DECLARE @previous_source   SQL_VARIANT = SESSION_CONTEXT(N'inventory_source');

    IF OBJECT_ID(N'tempdb..#need', N'U')  IS NOT NULL DROP TABLE #need;
    IF OBJECT_ID(N'tempdb..#alloc', N'U') IS NOT NULL DROP TABLE #alloc;

    IF @outer = 1
        SAVE TRANSACTION week12_complete_order;
    ELSE
        BEGIN TRANSACTION;

    BEGIN TRY
        /* 网页绑定当前员工，数据库入口再次核对岗位；NULL不作为绕过权限的系统入口。 */
        IF @operator_id IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.employee WITH (HOLDLOCK)
              WHERE employee_id=@operator_id AND account_status=N'正常' AND role IN (N'店长',N'店员'))
            THROW 54001, N'操作员工不存在、已停用或无完成订单权限', 1;

        /* ---------- 1. 锁订单 + 状态检查 ---------- */
        SELECT @status = status, @order_no = order_no,
               @original = original_amount, @amount = amount, @discount = discount_amount
        FROM dbo.orders WITH (UPDLOCK, HOLDLOCK)
        WHERE order_id = @order_id;

        IF @status IS NULL
            THROW 54001, N'订单不存在', 1;
        IF @status NOT IN (N'排队中', N'制作中')
            THROW 54001, N'只有排队中或制作中的订单可以完成（已完成/已取消不能再完成）', 1;

        /* ---------- 2. 明细与商品 ---------- */
        IF NOT EXISTS (SELECT 1 FROM dbo.order_item WHERE order_id = @order_id)
            THROW 54002, N'订单没有明细，不能完成', 1;

        IF EXISTS (SELECT 1 FROM dbo.order_item AS oi
                   WHERE oi.order_id = @order_id
                     AND (oi.quantity <= 0
                          OR NOT EXISTS (SELECT 1 FROM dbo.product AS p
                                         WHERE p.product_id = oi.product_id)))
            THROW 54002, N'订单明细引用的商品不存在或数量非法', 1;

        /* ---------- 3. 金额恒等式 ---------- */
        SELECT @item_sum = SUM(CONVERT(DECIMAL(18, 4), oi.quantity) * oi.unit_price)
        FROM dbo.order_item AS oi
        WHERE oi.order_id = @order_id;

        IF @original <> @item_sum OR @amount <> @original - @discount
            THROW 54003, N'订单金额与明细不一致：请核对 original_amount / amount / discount_amount', 1;

        /* ---------- 4. 预扣流水判定 ---------- */
        SELECT @prehold = COUNT(*)
        FROM dbo.inventory_log WITH (UPDLOCK, HOLDLOCK)
        WHERE order_id = @order_id AND change_type = N'预扣';

        IF @prehold > 0
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.inventory_log WHERE order_id=@order_id AND change_type=N'恢复')
                THROW 54004, N'订单存在恢复流水，不能沿用原预扣', 1;
            IF EXISTS (SELECT 1 FROM dbo.inventory_log l LEFT JOIN dbo.material_batch b ON b.batch_id=l.batch_id
                       WHERE l.order_id=@order_id AND l.change_type=N'预扣'
                         AND (l.quantity>=0 OR (l.batch_id IS NOT NULL AND (b.batch_id IS NULL OR b.material_id<>l.material_id))))
                THROW 54004, N'预扣记录数量或批次归属异常', 1;
            IF @order_no LIKE 'W2%' AND LEN(@order_no)=20
            BEGIN
                /* 与下单时 _manifest 的 Python json.dumps 排序及ASCII序列化一致。
                   校验实际耗料清单，允许下单之后正常修改配方。哈希用于完整性核对，非身份认证。 */
                DECLARE @manifest_json VARCHAR(MAX), @manifest NVARCHAR(100);
                SELECT @manifest_json='['+STRING_AGG(CONVERT(VARCHAR(MAX),
                    '['+CONVERT(VARCHAR(20),material_id)+', '+CONVERT(VARCHAR(20),ISNULL(batch_id,0))
                    +', "'+CONVERT(VARCHAR(40),CAST(-quantity AS DECIMAL(10,2)))+'"]'), ', ')
                    WITHIN GROUP (ORDER BY material_id,ISNULL(batch_id,0),CONVERT(VARCHAR(40),CAST(-quantity AS DECIMAL(10,2))) COLLATE Latin1_General_100_BIN2)+']'
                FROM dbo.inventory_log WHERE order_id=@order_id AND change_type=N'预扣';
                SET @manifest=N'W2:'+LEFT(LOWER(CONVERT(VARCHAR(64),HASHBYTES('SHA2_256',CONVERT(VARCHAR(MAX),@order_no)+@manifest_json),2)),40);
                IF EXISTS (SELECT 1 FROM dbo.inventory_log WHERE order_id=@order_id AND change_type=N'预扣'
                           AND (remark IS NULL OR remark COLLATE Latin1_General_100_BIN2<>@manifest COLLATE Latin1_General_100_BIN2))
                    THROW 54004, N'订单预扣清单不完整或已改动，请人工核查', 1;
            END
            ELSE
            BEGIN
                /* 无应用签名的旧单支持基础配方及明文大杯，数量须逐原料吻合。 */
                IF EXISTS (SELECT 1 FROM dbo.order_item oi WHERE oi.order_id=@order_id
                           AND (ISJSON(oi.customization)=1 OR (oi.customization LIKE N'%大杯%' AND oi.customization NOT LIKE N'大杯·%') OR oi.customization LIKE N'%加料%'
                                OR NOT EXISTS (SELECT 1 FROM dbo.recipe r WHERE r.product_id=oi.product_id)))
                    THROW 54004, N'历史定制单或无配方单的预扣无法验证', 1;
                IF EXISTS (
                    SELECT 1 FROM (SELECT r.material_id,SUM(CONVERT(DECIMAL(18,4),oi.quantity)*r.quantity*CASE WHEN oi.customization LIKE N'大杯·%' THEN 1.3 ELSE 1 END) qty
                        FROM dbo.order_item oi JOIN dbo.recipe r ON r.product_id=oi.product_id
                        WHERE oi.order_id=@order_id GROUP BY r.material_id) n
                    FULL JOIN (SELECT material_id,SUM(-quantity) qty FROM dbo.inventory_log
                        WHERE order_id=@order_id AND change_type=N'预扣' GROUP BY material_id) h ON h.material_id=n.material_id
                    WHERE n.material_id IS NULL OR h.material_id IS NULL OR n.qty<>h.qty)
                    THROW 54004, N'历史订单预扣数量不完整，请人工核查', 1;
            END;
            /* 下单时已扣：完成只改状态，库存一行不动 */
            SET @stock_action = N'沿用预扣';
        END
        ELSE
        BEGIN
            IF (@order_no LIKE 'W2%' AND LEN(@order_no)=20)
               OR EXISTS (SELECT 1 FROM dbo.order_item oi WHERE oi.order_id=@order_id
                    AND (ISJSON(oi.customization)=1 OR (oi.customization LIKE N'%大杯%' AND oi.customization NOT LIKE N'大杯·%') OR oi.customization LIKE N'%加料%'))
                THROW 54004, N'缺少完整耗料快照的定制订单不能按基础配方补扣', 1;
            IF EXISTS (SELECT 1 FROM dbo.order_item oi WHERE oi.order_id=@order_id
                       AND NOT EXISTS (SELECT 1 FROM dbo.recipe r WHERE r.product_id=oi.product_id))
                THROW 54004, N'订单商品缺少配方，不能补扣库存', 1;
            /* 历史待完成订单：完成时补扣一次 */
            SET @stock_action = N'补扣库存';

            CREATE TABLE #need (material_id INT PRIMARY KEY, qty DECIMAL(10, 2) NOT NULL);
            CREATE TABLE #alloc (batch_id INT NOT NULL, take DECIMAL(10, 2) NOT NULL);

            INSERT #need (material_id, qty)
            SELECT r.material_id,
                   CONVERT(DECIMAL(10, 2),
                           ROUND(SUM(CONVERT(DECIMAL(18, 4), oi.quantity) * r.quantity * CASE WHEN oi.customization LIKE N'大杯·%' THEN 1.3 ELSE 1 END), 2))
            FROM dbo.order_item AS oi
            JOIN dbo.recipe AS r ON r.product_id = oi.product_id
            WHERE oi.order_id = @order_id
            GROUP BY r.material_id;

            IF EXISTS (SELECT 1 FROM #need WHERE qty <= 0 OR qty > 99999999.99)
                THROW 54004, N'订单原料需求超出可处理范围', 1;

            /* 按 material_id 升序加锁，避免两个订单并发完成时交叉等待 */
            DECLARE need_cur CURSOR LOCAL FAST_FORWARD FOR
                SELECT material_id, qty FROM #need ORDER BY material_id;
            OPEN need_cur;
            FETCH NEXT FROM need_cur INTO @material_id, @qty_need;

            WHILE @@FETCH_STATUS = 0
            BEGIN
                SET @inv_qty=NULL;
                SELECT @inv_qty = quantity
                FROM dbo.inventory WITH (UPDLOCK, HOLDLOCK)
                WHERE material_id = @material_id;

                IF @inv_qty IS NULL
                    THROW 54004, N'订单所需原料缺少库存记录', 1;

                SELECT @batch_count = COUNT(*), @batch_total = ISNULL(SUM(remaining_quantity), 0)
                FROM dbo.material_batch WITH (UPDLOCK, HOLDLOCK)
                WHERE material_id = @material_id;

                SET @now=GETDATE();
                IF @batch_count > 0 AND @batch_total <> @inv_qty
                    THROW 54004, N'库存与批次数量不一致，请先核对', 1;
                IF @inv_qty < @qty_need
                    THROW 54004, N'原料库存不足，不能完成订单', 1;

                IF @batch_count > 0
                BEGIN
                    TRUNCATE TABLE #alloc;

                    /* 先失效先出：只取未过期、在库/已开封且有余量的批次 */
                    ;WITH b AS (
                        SELECT batch_id, remaining_quantity,
                               SUM(remaining_quantity) OVER (
                                   ORDER BY expire_time, batch_id
                                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cum
                        FROM dbo.material_batch WITH (UPDLOCK, HOLDLOCK)
                        WHERE material_id = @material_id
                          AND status IN (N'在库', N'已开封')
                          AND in_time <= @now AND expire_time > @now
                          AND remaining_quantity > 0
                    )
                    INSERT #alloc (batch_id, take)
                    SELECT batch_id,
                           CASE WHEN cum - remaining_quantity >= @qty_need
                                    THEN 0
                                WHEN cum >= @qty_need
                                    THEN @qty_need - (cum - remaining_quantity)
                                ELSE remaining_quantity END
                    FROM b
                    WHERE cum - remaining_quantity < @qty_need;

                    SELECT @taken = ISNULL(SUM(take), 0) FROM #alloc WHERE take > 0;
                    IF @taken < @qty_need
                        THROW 54004, N'有效批次库存不足（批次过期或余量不够）', 1;

                    /* 批次先写 */
                    UPDATE mb
                    SET remaining_quantity = mb.remaining_quantity - a.take,
                        status = CASE WHEN mb.remaining_quantity - a.take = 0
                                      THEN N'已用完' ELSE mb.status END
                    FROM dbo.material_batch AS mb
                    JOIN #alloc AS a ON a.batch_id = mb.batch_id
                    WHERE a.take > 0;

                    INSERT dbo.inventory_log
                        (material_id, batch_id, change_type, quantity, change_time,
                         employee_id, order_id, remark)
                    SELECT @material_id, a.batch_id, N'预扣', -a.take, @now,
                           @operator_id, @order_id, N'完成订单时补扣'
                    FROM #alloc AS a
                    WHERE a.take > 0;
                    SET @log_rows = @log_rows + @@ROWCOUNT;
                END
                ELSE
                BEGIN
                    /* 无批次记录的原料：只写一条无批次的流水 */
                    INSERT dbo.inventory_log
                        (material_id, batch_id, change_type, quantity, change_time,
                         employee_id, order_id, remark)
                    VALUES (@material_id, NULL, N'预扣', -@qty_need, @now,
                            @operator_id, @order_id, N'完成订单时补扣（无批次）');
                    SET @log_rows = @log_rows + 1;
                END

                /* 库存后写：与批次扣同一个数量，Σ 不变式保持 */
                EXEC sys.sp_set_session_context @key = N'employee_id', @value = @operator_id;
                EXEC sys.sp_set_session_context @key = N'inventory_source', @value = N'sp_complete_order';
                UPDATE dbo.inventory
                SET quantity = quantity - @qty_need
                WHERE material_id = @material_id AND quantity>=@qty_need;
                IF @@ROWCOUNT<>1 THROW 54004, N'库存不足或记录已变更', 1;

                FETCH NEXT FROM need_cur INTO @material_id, @qty_need;
            END

            CLOSE need_cur;
            DEALLOCATE need_cur;
        END

        /* ---------- 5. 失败注入：部分数据已写入，检查回滚 ---------- */
        IF @simulate_failure = 1
            THROW 54007, N'测试注入：订单状态更新前主动失败', 1;

        /* ---------- 6. 更新完成状态 ---------- */
        UPDATE dbo.orders
        SET status = N'已完成',
            make_start_time = ISNULL(make_start_time, @now),
            finish_time = @now
        WHERE order_id = @order_id;

        /* ---------- 7. 提交 ---------- */
        EXEC sys.sp_set_session_context @key = N'employee_id', @value = @previous_employee;
        EXEC sys.sp_set_session_context @key = N'inventory_source', @value = @previous_source;

        IF @outer = 0
            COMMIT TRANSACTION;

        SELECT @order_id AS order_id, @order_no AS order_no, N'已完成' AS status,
               @stock_action AS stock_action, @log_rows AS log_rows,
               @prehold AS prehold_rows;
    END TRY
    BEGIN CATCH
        IF CURSOR_STATUS('local', 'need_cur') >= 0
        BEGIN
            CLOSE need_cur;
            DEALLOCATE need_cur;
        END

        EXEC sys.sp_set_session_context @key = N'employee_id', @value = @previous_employee;
        EXEC sys.sp_set_session_context @key = N'inventory_source', @value = @previous_source;

        IF @outer = 1 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION week12_complete_order;
        ELSE IF @outer=0 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;
    END CATCH
END;
GO

/* 受限身份也能通过过程完成订单；触发器读取的几张表 role_app 已有 SELECT 权限 */
IF DATABASE_PRINCIPAL_ID(N'role_app') IS NOT NULL
    GRANT EXECUTE ON dbo.sp_complete_order TO role_app;
GO
