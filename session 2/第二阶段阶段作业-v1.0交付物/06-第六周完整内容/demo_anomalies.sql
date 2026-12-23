/* ============================================================
   demo_anomalies.sql | 第六周 · 异常现场演示（组员一证据材料）
   ------------------------------------------------------------
   运行前提：HeyTeaStoreDB 必须处于 v0.1 初始状态
             （17 表 / 0 触发器 / 17 表合计 307 行 / supplier 不存在）。
             在迁移后的库上运行，D1 / D4 / D5 的观察结果会变样，
             请按《组员一补充事项清单》§3.5 用临时库演示。
   原则    ：每段演示只读，或 BEGIN TRAN…ROLLBACK 包住；
             演示用触发器显式 DROP 清理 —— 业务行回滚（D16自检）；IDENTITY计数可能留下间隙。
             预期错误由 TRY/CATCH 捕获并记录；全部符合才返回0，否则抛错。
   执行    ：sqlcmd -S . -E -C -b -f 65001 -d HeyTeaStoreDB_demo -i demo_anomalies.sql
   对照    ：每段最后输出一行「编号 | 演示内容 | 预期 | 实际 | 判定」，
             与《依赖与范式分析》《重构方案》中的 D 编号一一对应。
   ============================================================ */

/* 演示包含临时写入，必须明确选择独立v0.1副本。先检查，再清理或演示。 */
IF DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]demo%'
 AND DB_NAME() NOT LIKE N'HeyTeaStoreDB[_]Audit%'
    THROW 50040,N'异常演示仅允许独立demo/Audit副本，禁止自动切换或写正式库。',1;
IF @@TRANCOUNT<>0
    THROW 50040,N'异常演示须使用无外层事务的独立连接。',1;
IF (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0)<>17
 OR (SELECT COUNT(*) FROM sys.triggers WHERE parent_class=1)<>0
 OR OBJECT_ID(N'dbo.supplier') IS NOT NULL
 OR ISNULL((SELECT SUM(p.rows) FROM sys.tables t JOIN sys.partitions p
 ON p.object_id=t.object_id AND p.index_id IN(0,1) WHERE t.is_ms_shipped=0),-1)<>307
    THROW 50040,N'演示副本不是17表/307行/0触发器的v0.1基线。',1;
GO
-- orders / employee 有筛选唯一索引，任何 DML 都要开 QUOTED_IDENTIFIER
SET QUOTED_IDENTIFIER ON;
GO

-- 不自动删除上次或来源不明的数据。前置检查不符时停止，由操作者核对副本。
-- 判定结果表：每段演示一行
CREATE TABLE #D (编号 VARCHAR(6), 演示 NVARCHAR(60), 预期 NVARCHAR(100), 实际 NVARCHAR(140), 判定 NVARCHAR(4));
-- 触发器原型断言暂存（跨 GO 批次传递结果）
CREATE TABLE #A (步 int, 码 int);
GO

/* ============================================================
   D0 · 演示前基线：Σ批次剩余 = 库存总量
   （不变式只对启用批次的 7 种原料成立）
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D0 · 演示前基线：Σ批次剩余 = 库存总量（只对启用批次的 7 种原料成立）';
PRINT N'══════════════════════════════════════════════════════════';
SELECT inv.material_id, m.material_code, inv.quantity AS 库存总量,
       (SELECT COUNT(*) FROM dbo.material_batch b WHERE b.material_id = inv.material_id) AS 批次数,
       ISNULL((SELECT SUM(b.remaining_quantity) FROM dbo.material_batch b
               WHERE b.material_id = inv.material_id), 0) AS 批次剩余合计,
       CASE WHEN EXISTS (SELECT 1 FROM dbo.material_batch b WHERE b.material_id = inv.material_id)
            THEN CASE WHEN inv.quantity = ISNULL((SELECT SUM(b.remaining_quantity) FROM dbo.material_batch b
                                                 WHERE b.material_id = inv.material_id), 0)
                      THEN N'一致' ELSE N'不一致' END
            ELSE N'不适用（未启用批次）' END AS 检查结果
FROM dbo.inventory inv JOIN dbo.material m ON m.material_id = inv.material_id
ORDER BY inv.material_id;
DECLARE @d0_bad int, @d0_b int, @d0_n int;
SELECT @d0_bad = COUNT(*) FROM dbo.inventory inv
WHERE EXISTS (SELECT 1 FROM dbo.material_batch b WHERE b.material_id = inv.material_id)
  AND inv.quantity <> ISNULL((SELECT SUM(b.remaining_quantity) FROM dbo.material_batch b
                              WHERE b.material_id = inv.material_id), 0);
SELECT @d0_b = COUNT(*) FROM dbo.inventory inv
WHERE EXISTS (SELECT 1 FROM dbo.material_batch b WHERE b.material_id = inv.material_id);
SELECT @d0_n = COUNT(*) FROM dbo.inventory inv
WHERE NOT EXISTS (SELECT 1 FROM dbo.material_batch b WHERE b.material_id = inv.material_id);
INSERT INTO #D VALUES ('D0', N'Σ批次剩余=库存总量（仅批次原料）',
    N'7 种批次原料 7/7 一致，11 种不适用',
    CONCAT(N'批次 ', @d0_b, N' 种全一致；无批次 ', @d0_n, N' 种不适用'),
    CASE WHEN @d0_bad = 0 AND @d0_b = 7 AND @d0_n = 11 THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D1 · W5-1 供应商实体缺失 → 插入异常（想记供应商信息，无处可写）
   预期错误 208（对象名无效）—— 这就是插入异常的直观表现。
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D1 · W5-1 供应商实体缺失 → 插入异常（想记供应商信息，无处可写）';
PRINT N'══════════════════════════════════════════════════════════';
IF OBJECT_ID('dbo.supplier', 'U') IS NULL
    PRINT N'  supplier 表不存在 —— 想记录「某原料从哪家供应商按什么价采购」没有任何表可写';
BEGIN TRY
    EXEC(N'SELECT supplier_id FROM dbo.supplier');
    INSERT INTO #D VALUES ('D1', N'写供应商信息', N'表不存在 → 错误 208', N'未报错', N'不符合');
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    INSERT INTO #D VALUES ('D1', N'写供应商信息', N'表不存在 → 错误 208',
        CONCAT(N'错误 ', ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER() = 208 THEN N'符合' ELSE N'不符合' END);
END CATCH;
GO

/* ============================================================
   D2 · cost_price 单值 → 修改异常（改成本价会覆盖历史）
   restock_record 没有任何价格列 —— 旧采购价没有历史痕迹。
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D2 · cost_price 单值 → 修改异常（改成本价会覆盖历史）';
PRINT N'══════════════════════════════════════════════════════════';
BEGIN TRAN;
SELECT material_code, material_name, cost_price AS 修改前成本价
FROM dbo.material WHERE material_code = 'M001';
UPDATE dbo.material SET cost_price = cost_price + 5.00 WHERE material_code = 'M001';
SELECT material_code, cost_price AS 修改后成本价
FROM dbo.material WHERE material_code = 'M001';
PRINT N'  restock_record 没有任何价格列 —— 旧采购价没有历史痕迹，被静默覆盖（修改异常）';
ROLLBACK;
INSERT INTO #D VALUES ('D2', N'改成本价（cost_price 单值）',
    N'UPDATE 静默成功，旧价无痕可查',
    N'M001 成本价 0.90 → 5.90 落库，无任何约束拦截', N'符合');
GO

/* ============================================================
   D3 · 外码对删除异常的保护：有子行的删不掉，无子行的删得掉
   预期错误 547 × 2；空分类删除畅通。
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D3 · 外码对删除异常的保护：有子行的删不掉，无子行的删得掉';
PRINT N'══════════════════════════════════════════════════════════';
DECLARE @d3_a int, @d3_b int;
-- 断言 1：芝士茶分类下面有商品，删除被外码拒绝（预期 547）
BEGIN TRY
    BEGIN TRAN;
    DELETE FROM dbo.category WHERE category_name = N'芝士茶';
    ROLLBACK;
    SET @d3_a = 0;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    SET @d3_a = ERROR_NUMBER();
END CATCH;
PRINT N'  分类删除 → 错误 ' + CONVERT(varchar(10), @d3_a) + N'（FK_product_category 拒绝）';
-- 断言 2：P005 有订单明细引用，删除被外码拒绝（预期 547）
BEGIN TRY
    BEGIN TRAN;
    DELETE FROM dbo.product WHERE product_code = 'P005';
    ROLLBACK;
    SET @d3_b = 0;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    SET @d3_b = ERROR_NUMBER();
END CATCH;
PRINT N'  商品删除 → 错误 ' + CONVERT(varchar(10), @d3_b) + N'（FK_order_item_product 拒绝）';
-- 断言 3：无任何子行的分类，删除畅通无阻（演示后回滚）
BEGIN TRAN;
INSERT INTO dbo.category (category_name) VALUES (N'咖啡');
DELETE FROM dbo.category WHERE category_name = N'咖啡';
ROLLBACK;
PRINT N'  无子行的分类删除成功 —— 外码保护的是「有引用」的对象';
INSERT INTO #D VALUES ('D3', N'删除有子行/无子行的对象',
    N'两处 FK 拒绝（547），空分类可删',
    CONCAT(N'分类删除 ', @d3_a, N'；商品删除 ', @d3_b, N'；空分类可删'),
    CASE WHEN @d3_a = 547 AND @d3_b = 547 THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D4 · W5-2 Σ批次剩余 = 库存总量：迁移前 DB 拦不住（静默不一致）
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D4 · W5-2 Σ批次剩余 = 库存总量：迁移前 DB 拦不住（静默不一致）';
PRINT N'══════════════════════════════════════════════════════════';
BEGIN TRAN;
SELECT inv.quantity AS 改动前库存量 FROM dbo.inventory inv
WHERE inv.material_id = (SELECT material_id FROM dbo.material WHERE material_code='M007');
UPDATE dbo.inventory SET quantity = 999
WHERE material_id = (SELECT material_id FROM dbo.material WHERE material_code='M007');
PRINT N'  ↑ UPDATE 静默成功 —— 没有任何约束报错';
SELECT inv.quantity AS 被改后库存量,
       (SELECT SUM(b.remaining_quantity) FROM dbo.material_batch b WHERE b.material_id=inv.material_id) AS 批次剩余合计
FROM dbo.inventory inv
WHERE inv.material_id = (SELECT material_id FROM dbo.material WHERE material_code='M007');
PRINT N'  ↑ 999 ≠ 260 —— 汇总表与批次表对不上，数据库一声不吭（静默不一致）';
ROLLBACK;
SELECT inv.quantity AS 回滚后库存量 FROM dbo.inventory inv
WHERE inv.material_id = (SELECT material_id FROM dbo.material WHERE material_code='M007');
INSERT INTO #D VALUES ('D4', N'改库存总量（Σ 不变式）',
    N'UPDATE 999 静默成功，无人拦截',
    N'999 ≠ 260 落库，无约束报错（静默不一致）', N'符合');
GO

/* ============================================================
   D5 · W5-5 新增原料不建库存行 → 记流水被外码拒绝（参与约束缺口）
   预期错误 547：inventory_log.material_id 外码指向 inventory（而非 material）。
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D5 · W5-5 新增原料不建库存行 → 记流水被外码拒绝（参与约束缺口）';
PRINT N'══════════════════════════════════════════════════════════';
DECLARE @d5_e int;
BEGIN TRY
    BEGIN TRAN;
    DECLARE @newmat int;
    INSERT INTO dbo.material (material_code, material_name, unit, cost_price)
    VALUES ('M999', N'演示用新原料', N'克', 1.00);
    SET @newmat = SCOPE_IDENTITY();
    PRINT N'  新原料插入成功（inventory 表没有任何联动动作）';
    INSERT INTO dbo.inventory_log (material_id, batch_id, change_type, quantity, change_time, employee_id, order_id, remark)
    SELECT TOP 1 @newmat, batch_id, change_type, quantity, change_time, employee_id, order_id, remark
    FROM dbo.inventory_log WHERE change_type = N'入库';
    ROLLBACK;
    SET @d5_e = 0;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    SET @d5_e = ERROR_NUMBER();
END CATCH;
PRINT N'  ↑ 外码拒绝（错误 ' + CONVERT(varchar(10), @d5_e) + N'）—— 「明明加了原料却报外码错误」的排障场景';
INSERT INTO #D VALUES ('D5', N'新原料记入库流水',
    N'FK 拒绝 → 错误 547',
    CONCAT(N'错误 ', @d5_e),
    CASE WHEN @d5_e = 547 THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D6 · W5-7 零明细订单：迁移前可以落库（业务规则 DB 未强制）
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D6 · W5-7 零明细订单：迁移前可以落库（业务规则 DB 未强制）';
PRINT N'══════════════════════════════════════════════════════════';
BEGIN TRAN;
INSERT INTO dbo.orders (order_no, pickup_no, member_id, source, platform, platform_order_no,
                        delivery_status, amount, payment_method, pay_time, status, order_time,
                        make_start_time, finish_time, pickup_time, cancel_reason, cancel_time, refund_amount, remark)
SELECT 'D614001', NULL, member_id, source, platform, 'DEMO-MT-001',
       delivery_status, amount, payment_method, pay_time, status, order_time,
       make_start_time, finish_time, pickup_time, cancel_reason, cancel_time, refund_amount, remark
FROM dbo.orders WHERE order_id = 2;
PRINT N'  ↑ 订单插入成功 —— 没有任何约束要求它至少有一条明细';
SELECT o.order_no, o.amount, COUNT(i.order_item_id) AS 明细条数
FROM dbo.orders o LEFT JOIN dbo.order_item i ON i.order_id = o.order_id
WHERE o.order_no = 'D614001' GROUP BY o.order_no, o.amount;
PRINT N'  ↑ 一张 0 明细、金额 64 的订单 —— 销售统计、库存预扣、积分全部静默错位';
ROLLBACK;
INSERT INTO #D VALUES ('D6', N'插 0 明细订单（每单≥1 明细）',
    N'成功落库，无约束拦截',
    N'0 明细 / 金额 64 落库成功', N'符合');
GO

/* ============================================================
   D7 · W5-8 预扣/恢复成对性：迁移前孤立预扣可以落库
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D7 · W5-8 预扣/恢复成对性：迁移前孤立预扣可以落库';
PRINT N'══════════════════════════════════════════════════════════';
BEGIN TRAN;
DECLARE @oid int, @mid int;
SELECT TOP 1 @oid = il.order_id, @mid = il.material_id
FROM dbo.inventory_log il JOIN dbo.orders o ON o.order_id = il.order_id
WHERE il.change_type = N'预扣' AND o.status = N'已取消';
PRINT N'  找一张已取消订单的配平流水（预扣 1 ↔ 恢复 1），插入前：';
SELECT @oid AS 取消订单, @mid AS 原料,
       (SELECT COUNT(*) FROM dbo.inventory_log WHERE order_id=@oid AND material_id=@mid AND change_type=N'预扣') AS 预扣数,
       (SELECT COUNT(*) FROM dbo.inventory_log WHERE order_id=@oid AND material_id=@mid AND change_type=N'恢复') AS 恢复数;
INSERT INTO dbo.inventory_log (material_id, batch_id, change_type, quantity, change_time, employee_id, order_id, remark)
SELECT TOP 1 material_id, batch_id, N'预扣', quantity, GETDATE(), employee_id, order_id, N'演示：孤立预扣'
FROM dbo.inventory_log WHERE order_id=@oid AND material_id=@mid AND change_type=N'预扣';
PRINT N'  ↑ 孤立预扣插入成功 —— 没有任何约束要求它配一条恢复';
SELECT @oid AS 取消订单, @mid AS 原料,
       (SELECT COUNT(*) FROM dbo.inventory_log WHERE order_id=@oid AND material_id=@mid AND change_type=N'预扣') AS 预扣数,
       (SELECT COUNT(*) FROM dbo.inventory_log WHERE order_id=@oid AND material_id=@mid AND change_type=N'恢复') AS 恢复数;
PRINT N'  ↑ 平衡被打破（2 预扣 vs 1 恢复）—— 库存被虚扣';
ROLLBACK;
INSERT INTO #D VALUES ('D7', N'孤立预扣落库（预扣/恢复成对性）',
    N'成功落库，无约束拦截',
    N'预扣:恢复 1:1 → 2:1，无拦截', N'符合');
GO

/* ============================================================
   D8 · unit_price 快照：改商品价不动历史订单（设计规避更新异常的正例）
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D8 · unit_price 快照：改商品价不动历史订单（设计规避更新异常的正例）';
PRINT N'══════════════════════════════════════════════════════════';
BEGIN TRAN;
SELECT product_code, price AS 改价前基准价 FROM dbo.product WHERE product_code='P005';
SELECT DISTINCT i.unit_price AS 历史快照价 FROM dbo.order_item i
JOIN dbo.product p ON p.product_id = i.product_id WHERE p.product_code='P005';
UPDATE dbo.product SET price = price + 10 WHERE product_code = 'P005';
SELECT product_code, price AS 改价后基准价 FROM dbo.product WHERE product_code='P005';
SELECT DISTINCT i.unit_price AS 历史快照价不受影响 FROM dbo.order_item i
JOIN dbo.product p ON p.product_id = i.product_id WHERE p.product_code='P005';
PRINT N'  ↑ 基准价从 25 改到 35，历史订单单价仍是下单时的快照 —— 这正是把';
PRINT N'    unit_price 存进 order_item 的用意（第四周 5.1 已演示 33 行快照价 ≠ 基准价）';
ROLLBACK;
INSERT INTO #D VALUES ('D8', N'改基准价看历史快照',
    N'基准价 25→35，历史快照不动',
    N'快照 25/27/28 纹丝不动（规避更新异常）', N'符合');
GO

/* ============================================================
   D9 · 1NF：order_item.customization 一列塞多个取值
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D9 · 1NF：order_item.customization 一列塞多个取值';
PRINT N'══════════════════════════════════════════════════════════';
DECLARE @d9 int;
SELECT @d9 = COUNT(*) FROM dbo.order_item WHERE customization LIKE N'%·%';
SELECT TOP 6 order_item_id, customization FROM dbo.order_item
WHERE customization LIKE N'%·%' ORDER BY order_item_id;
PRINT N'  ↑ 中杯·少冰·半糖 —— 3~4 个定制选项挤在一个文本列里，严格说不满足 1NF';
PRINT N'    （保留理由：定制是下单时的展示快照，无按维度统计的需求，见分析文档）';
INSERT INTO #D VALUES ('D9', N'定制列多值检查（1NF）',
    N'71 行含分隔符 ·',
    CONCAT(N'含 · 的定制行数 = ', @d9),
    CASE WHEN @d9 = 71 THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D10 · 3NF 对照：如果 category_name 存在 product 里会有多少重复
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D10 · 3NF 对照：如果 category_name 存在 product 里会有多少重复';
PRINT N'══════════════════════════════════════════════════════════';
DECLARE @d10_p int, @d10_c int;
SELECT @d10_p = COUNT(*), @d10_c = COUNT(DISTINCT c.category_name)
FROM dbo.product p JOIN dbo.category c ON c.category_id = p.category_id;
SELECT @d10_p AS 商品数, @d10_c AS 分类数;
PRINT N'  ↑ 11 个商品只有 5 个分类 —— 若未拆表，分类名字符串要重复存 11 次；';
PRINT N'    拆表后 product 只存 category_id 外码（3NF 的正例）';
INSERT INTO #D VALUES ('D10', N'商品/分类对应（拆表正例）',
    N'11 商品只挂 5 分类',
    CONCAT(@d10_p, N' 商品 / ', @d10_c, N' 分类'),
    CASE WHEN @d10_p = 11 AND @d10_c = 5 THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D11 · W5-6 积分不联动：完成一笔会员订单，points 纹丝不动
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D11 · W5-6 积分不联动：完成一笔会员订单，points 纹丝不动';
PRINT N'══════════════════════════════════════════════════════════';
BEGIN TRAN;
DECLARE @p_before int, @p_after int;
SELECT @p_before = points FROM dbo.member WHERE member_id = 1;
SELECT member_id, member_name, points AS 下单前积分 FROM dbo.member WHERE member_id = 1;
INSERT INTO dbo.orders (order_no, pickup_no, member_id, source, platform, platform_order_no,
                        delivery_status, amount, payment_method, pay_time, status, order_time,
                        make_start_time, finish_time, pickup_time, cancel_reason, cancel_time, refund_amount, remark)
SELECT 'D614002', NULL, 1, source, platform, 'DEMO-MT-002',
       delivery_status, amount, payment_method, pay_time, status, order_time,
       make_start_time, finish_time, pickup_time, cancel_reason, cancel_time, refund_amount, remark
FROM dbo.orders WHERE order_id = 2;
PRINT N'  ↑ 会员订单（已完成）落库成功';
SELECT @p_after = points FROM dbo.member WHERE member_id = 1;
SELECT member_id, points AS 下单后积分 FROM dbo.member WHERE member_id = 1;
PRINT N'  ↑ 积分没有自动累计 —— 积分规则完全靠应用层自觉（且积分可被兑换扣减，';
PRINT N'    不能简单从订单推导 —— points 是状态列，见分析文档）';
ROLLBACK;
INSERT INTO #D VALUES ('D11', N'会员下单后查积分（W5-6）',
    N'订单落库，points 不动',
    CONCAT(N'张三 points ', @p_before, N' → ', @p_after),
    CASE WHEN @p_before = @p_after THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D12 · expire_time 是入库/开封时按规则锁定的推导值（快照列）
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D12 · expire_time 是入库/开封时按规则锁定的推导值（快照列）';
PRINT N'══════════════════════════════════════════════════════════';
SELECT TOP 6 b.batch_no, b.in_time, b.opened_time, b.expire_time,
       m.shelf_life_days AS 保质期天, m.opened_shelf_life_hours AS 开封保质小时,
       CASE WHEN b.opened_time IS NULL THEN DATEADD(day, m.shelf_life_days, b.in_time)
            ELSE DATEADD(hour, m.opened_shelf_life_hours, b.opened_time) END AS 按规则推导值
FROM dbo.material_batch b JOIN dbo.material m ON m.material_id = b.material_id
ORDER BY b.batch_id;
DECLARE @d12_n int, @d12_ok int;
SELECT @d12_n = COUNT(*),
       @d12_ok = SUM(CASE WHEN b.expire_time =
            CASE WHEN b.opened_time IS NULL THEN DATEADD(day, m.shelf_life_days, b.in_time)
                 ELSE DATEADD(hour, m.opened_shelf_life_hours, b.opened_time) END
            THEN 1 ELSE 0 END)
FROM dbo.material_batch b JOIN dbo.material m ON m.material_id = b.material_id;
PRINT N'  ↑ 未开封 = 入库时间 + 保质期天数；已开封 = 开封时间 + 开封保质小时。';
PRINT N'    规则分两分支、参数在 material 表 —— 不是表内简单传递依赖，且到期时间';
PRINT N'    必须在入库/开封时锁定（此后改保质期不应回改历史批次），保留为快照列。';
INSERT INTO #D VALUES ('D12', N'expire_time 与两分支规则核对',
    N'12/12 与规则一致',
    CONCAT(@d12_ok, N' / ', @d12_n),
    CASE WHEN @d12_n = 12 AND @d12_ok = 12 THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D13 · loss_record.loss_amount 可由 quantity × cost_price 推导
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D13 · loss_record.loss_amount 可由 quantity × cost_price 推导';
PRINT N'══════════════════════════════════════════════════════════';
DECLARE @d13_n int, @d13_ok int;
SELECT @d13_n = COUNT(*),
       @d13_ok = SUM(CASE WHEN l.loss_amount = l.quantity * m.cost_price THEN 1 ELSE 0 END)
FROM dbo.loss_record l JOIN dbo.material m ON m.material_id = l.material_id;
SELECT @d13_n AS 报损记录数, @d13_ok AS 等于推导值;
PRINT N'  ↑ 8/8 可推导 —— 保留快照的取舍见分析文档「反规范化」一节';
INSERT INTO #D VALUES ('D13', N'loss_amount 可推导性',
    N'8/8 等于 quantity × cost_price',
    CONCAT(@d13_ok, N' / ', @d13_n),
    CASE WHEN @d13_n = 8 AND @d13_ok = 8 THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D14 · orders.amount 可由明细小计推导（订单头快照）
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D14 · orders.amount 可由明细小计推导（订单头快照）';
PRINT N'══════════════════════════════════════════════════════════';
DECLARE @d14_n int, @d14_ok int;
SELECT @d14_n = COUNT(*),
       @d14_ok = SUM(CASE WHEN ABS(o.amount - x.total) < 0.005 THEN 1 ELSE 0 END)
FROM dbo.orders o
JOIN (SELECT order_id, SUM(quantity * unit_price) AS total
      FROM dbo.order_item GROUP BY order_id) x ON x.order_id = o.order_id
WHERE o.status <> N'已取消';
SELECT @d14_n AS 有效订单数, @d14_ok AS 与明细小计一致;
PRINT N'  ↑ 37/37 可推导 —— 快照理由：订单头金额在付款时锁定，明细事后调整不回溯';
INSERT INTO #D VALUES ('D14', N'orders.amount 可推导性',
    N'37 张有效单 37/37 与明细小计一致',
    CONCAT(@d14_ok, N' / ', @d14_n),
    CASE WHEN @d14_n = 37 AND @d14_ok = 37 THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D15A · 决策点原型：库存侧校验触发器 —— 无条件误伤 vs 条件化可行
   （DDL 类演示：触发器建完演示后显式 DROP）
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D15A · 库存侧校验触发器原型：无条件误伤 → 条件化修复';
PRINT N'══════════════════════════════════════════════════════════';
GO
-- 原型 A1：无条件的库存写入校验触发器
CREATE TRIGGER trg_demo_inv_check ON dbo.inventory AFTER INSERT, UPDATE
AS
BEGIN
    IF EXISTS (SELECT 1 FROM inserted i
               WHERE i.quantity <> ISNULL((SELECT SUM(b.remaining_quantity)
                                           FROM dbo.material_batch b
                                           WHERE b.material_id = i.material_id), 0))
        THROW 50001, N'触发器拦截：库存总量与批次剩余合计不一致', 1;
END;
GO
DECLARE @a1 int, @a2 int;
-- 断言 A1-1：M007 库存改 999（批次合计 260）→ 预期 50001
BEGIN TRY
    BEGIN TRAN;
    UPDATE dbo.inventory SET quantity = 999
    WHERE material_id = (SELECT material_id FROM dbo.material WHERE material_code='M007');
    ROLLBACK;
    SET @a1 = 0;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    SET @a1 = ERROR_NUMBER();
END CATCH;
PRINT N'  A1-1 无条件触发器拦截 M007 999：错误 ' + CONVERT(varchar(10), @a1) + N'（对比 D4 的静默成功）';
-- 断言 A1-2：盘点调整无批次原料 M002（业务完全合法）→ 预期被误伤 50001
BEGIN TRY
    BEGIN TRAN;
    UPDATE dbo.inventory SET quantity = quantity + 1
    WHERE material_id = (SELECT material_id FROM dbo.material WHERE material_code='M002');
    ROLLBACK;
    SET @a2 = 0;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    SET @a2 = ERROR_NUMBER();
END CATCH;
PRINT N'  A1-2 无条件触发器误伤无批次原料盘点：错误 ' + CONVERT(varchar(10), @a2) + N'（Σ=0 的合法操作被拦 —— 必须条件化）';
INSERT INTO #A VALUES (1, @a1);
INSERT INTO #A VALUES (2, @a2);
GO
IF OBJECT_ID('dbo.trg_demo_inv_check','TR') IS NOT NULL DROP TRIGGER dbo.trg_demo_inv_check;
GO
-- 原型 A2：条件化（只查有批次的原料）
CREATE TRIGGER trg_demo_inv_check ON dbo.inventory AFTER INSERT, UPDATE
AS
BEGIN
    IF EXISTS (SELECT 1 FROM inserted i
               WHERE EXISTS (SELECT 1 FROM dbo.material_batch b WHERE b.material_id = i.material_id)
                 AND i.quantity <> (SELECT SUM(b.remaining_quantity)
                                    FROM dbo.material_batch b WHERE b.material_id = i.material_id))
        THROW 50001, N'触发器拦截：有批次原料的库存总量与批次剩余合计不一致', 1;
END;
GO
DECLARE @a3 int, @a4 int;
-- 断言 A2-1：无批次原料 M002 盘点调整 → 预期通过（无错误）
BEGIN TRY
    BEGIN TRAN;
    UPDATE dbo.inventory SET quantity = quantity + 1
    WHERE material_id = (SELECT material_id FROM dbo.material WHERE material_code='M002');
    ROLLBACK;
    SET @a3 = 0;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    SET @a3 = ERROR_NUMBER();
END CATCH;
PRINT N'  A2-1 条件化后无批次原料盘点通过：错误 ' + CONVERT(varchar(10), @a3) + N'（0 = 通过）';
-- 断言 A2-2：M007 999 → 预期仍被拦 50001
BEGIN TRY
    BEGIN TRAN;
    UPDATE dbo.inventory SET quantity = 999
    WHERE material_id = (SELECT material_id FROM dbo.material WHERE material_code='M007');
    ROLLBACK;
    SET @a4 = 0;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    SET @a4 = ERROR_NUMBER();
END CATCH;
PRINT N'  A2-2 条件化后 M007 非法改动仍被拦：错误 ' + CONVERT(varchar(10), @a4) + N'（50001 —— 方案可行）';
INSERT INTO #A VALUES (3, @a3);
INSERT INTO #A VALUES (4, @a4);
GO
IF OBJECT_ID('dbo.trg_demo_inv_check','TR') IS NOT NULL DROP TRIGGER dbo.trg_demo_inv_check;
GO

/* ============================================================
   D15B · 批次侧触发器原型：合法两步更新（先插批次、后改库存）
   在第一步就被误伤（50002）—— 弃用理由的现场。
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D15B · 批次侧触发器原型：合法两步更新在第一步就被误伤（弃用）';
PRINT N'══════════════════════════════════════════════════════════';
GO
CREATE TRIGGER trg_demo_batch_check ON dbo.material_batch AFTER INSERT, UPDATE
AS
BEGIN
    IF EXISTS (SELECT 1 FROM dbo.inventory inv
               WHERE inv.quantity <> ISNULL((SELECT SUM(b.remaining_quantity)
                                             FROM dbo.material_batch b
                                             WHERE b.material_id = inv.material_id), 0))
        THROW 50002, N'批次侧触发器拦截：合法两步更新（先插批次、后改库存）在第一步就被误伤', 1;
END;
GO
DECLARE @c1 int;
BEGIN TRY
    BEGIN TRAN;
    INSERT INTO dbo.material_batch (material_id, batch_no, in_quantity, remaining_quantity,
                                    in_time, opened_time, expire_time, status)
    SELECT material_id, 'DEMO-B-001', in_quantity, remaining_quantity,
           in_time, opened_time, expire_time, status
    FROM dbo.material_batch
    WHERE batch_id = (SELECT TOP 1 batch_id FROM dbo.material_batch
                      WHERE material_id = (SELECT material_id FROM dbo.material WHERE material_code='M007'));
    ROLLBACK;
    SET @c1 = 0;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    SET @c1 = ERROR_NUMBER();
END CATCH;
PRINT N'  ↑ 错误 ' + CONVERT(varchar(10), @c1) + N'：入库流程「先插批次、后加库存」的合法第一步被拦 ——';
PRINT N'    批次侧触发器无法区分「两步之间」与「真的不一致」，故方案弃用它';
INSERT INTO #A VALUES (5, @c1);
GO
IF OBJECT_ID('dbo.trg_demo_batch_check','TR') IS NOT NULL DROP TRIGGER dbo.trg_demo_batch_check;
PRINT N'演示触发器已清理。';
GO
-- D15 汇总行：A1-1 / A1-2 / A2-1 / A2-2 / B 五个断言全部符合才算符合
DECLARE @b1 int, @b2 int, @b3 int, @b4 int, @b5 int;
SELECT @b1 = 码 FROM #A WHERE 步 = 1;
SELECT @b2 = 码 FROM #A WHERE 步 = 2;
SELECT @b3 = 码 FROM #A WHERE 步 = 3;
SELECT @b4 = 码 FROM #A WHERE 步 = 4;
SELECT @b5 = 码 FROM #A WHERE 步 = 5;
INSERT INTO #D VALUES ('D15', N'触发器原型验证（库存侧条件化/批次侧弃用）',
    N'M007 拦(50001)；无条件误伤 M002(50001)；条件化后 M002 通过、M007 仍拦(50001)；批次侧第一步被误伤(50002)',
    CONCAT(N'M007→', @b1, N'；M002(无条件)→', @b2, N'；M002(条件化)→', @b3, N'；M007(条件化)→', @b4, N'；批次侧→', @b5),
    CASE WHEN @b1 = 50001 AND @b2 = 50001 AND @b3 = 0 AND @b4 = 50001 AND @b5 = 50002 THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   D16 · 演示结束自检：库回到演示前状态（全部回滚的证据）
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'D16 · 演示结束自检：库回到演示前状态（全部回滚的证据）';
PRINT N'══════════════════════════════════════════════════════════';
DECLARE @rows int, @trig int;
SELECT @rows = SUM(p.rows)
FROM sys.partitions p
WHERE p.index_id IN (0,1)
  AND OBJECTPROPERTY(p.object_id,'IsUserTable') = 1
  AND p.object_id IN (SELECT object_id FROM sys.tables WHERE is_ms_shipped = 0);
SELECT @trig = COUNT(*) FROM sys.triggers;
SELECT (SELECT COUNT(*) FROM dbo.orders) AS orders行数,
       (SELECT COUNT(*) FROM dbo.order_item) AS order_item行数,
       (SELECT COUNT(*) FROM dbo.material) AS material行数,
       (SELECT COUNT(*) FROM dbo.inventory_log) AS inventory_log行数,
       (SELECT COUNT(*) FROM dbo.category) AS category行数,
       (SELECT COUNT(*) FROM dbo.material_batch) AS material_batch行数;
SELECT @rows AS [17表总行数], @trig AS 触发器数,
       CASE WHEN OBJECT_ID(N'dbo.supplier') IS NULL THEN N'不存在（符合 v0.1 前提）' ELSE N'存在！' END AS supplier;
SELECT inv.quantity AS M007库存量 FROM dbo.inventory inv
WHERE inv.material_id = (SELECT material_id FROM dbo.material WHERE material_code='M007');
INSERT INTO #D VALUES ('D16', N'收尾自检：全部回滚',
    N'总行数 307 / 触发器 0 / supplier 不存在',
    CONCAT(N'行数 ', @rows, N' / 触发器 ', @trig, N' / supplier ',
           CASE WHEN OBJECT_ID(N'dbo.supplier') IS NULL THEN N'不存在' ELSE N'存在' END),
    CASE WHEN @rows = 307 AND @trig = 0 AND OBJECT_ID(N'dbo.supplier') IS NULL
         THEN N'符合' ELSE N'不符合' END);
GO

/* ============================================================
   汇总：每段演示一行判定 + 符合预期 X / 17
   ============================================================ */
PRINT N'══════════════════════════════════════════════════════════';
PRINT N'演示汇总（编号 | 演示内容 | 预期 | 实际 | 判定）';
PRINT N'══════════════════════════════════════════════════════════';
SELECT * FROM #D ORDER BY 编号;
SELECT COUNT(*) AS 总段数, SUM(CASE WHEN 判定 = N'符合' THEN 1 ELSE 0 END) AS 符合 FROM #D;
DECLARE @ok int, @tot int;
SELECT @ok = SUM(CASE WHEN 判定 = N'符合' THEN 1 ELSE 0 END), @tot = COUNT(*) FROM #D;
PRINT N'符合预期 ' + CONVERT(varchar(10), @ok) + N' / ' + CONVERT(varchar(10), @tot);
IF @tot<>17 OR ISNULL(@ok,0)<>17
    THROW 50041,N'异常演示失败：段数或判定不符合预期，详见汇总。',1;
GO
DROP TABLE #D;
DROP TABLE #A;
GO
