/* ============================================================
   第 10 周 · 折扣对象测试脚本 test_discount.sql（组员三 陈建宇）
   ------------------------------------------------------------
   数据库名 ：HeyTeaStoreDB（建议一次性测试库 HeyTeaStoreDB_W2Test_*）
   执行顺序 ：09_full_setup → constraint → role → view → week6/migration
              → customization_names → customization_materials → crystal_boba
              → role_app → migration_week10 → function.sql → procedure.sql
              → 【test_discount.sql】（本脚本）
   执行方式 ：sqlcmd -S <实例> -E -C -b -f 65001 -d <库名> -i test_discount.sql
   幂等性   ：只读调用，不写业务表，可重复执行。
   ------------------------------------------------------------
   【预期结果】
     正常路径：非会员 1.00 / 会员 0.95 / 会员且原价≥100 → 0.90。
               优惠金额 = ROUND(原价 × (1 − 折扣率), 2)，成交金额 = 原价 − 优惠金额。
     异常路径：会员不存在、分类不存在 → 51002；金额为空 → 51001；
               金额为负 → 51003；金额超出 DECIMAL(10,2) 类型上限
               99999999.99 → 8114（参数转换时类型转换失败；部分版本为
               8115 算术溢出，类型保护先于业务校验触发）；以上业务错误码
               均由 sp_discount_quote 抛出，函数本身对非法输入返回 NULL
              （标量函数禁止 THROW，见交接记录）。
     边界    ：99.99 与 100.00 阈值两侧折扣率不同。
     副作用  ：全部用例不写 orders/order_item 等业务表。
     汇总行  ：符合 = 总数，否则脚本抛 50050（配合 sqlcmd -b 非零退出）。
   ------------------------------------------------------------
   【输出格式】编号 | 演示 | 预期 | 实际 | 判定
   ============================================================ */

SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

DECLARE @R TABLE (编号 NVARCHAR(4), 演示 NVARCHAR(60), 预期 NVARCHAR(40),
                  实际 NVARCHAR(60), 判定 NVARCHAR(4));
DECLARE @case NVARCHAR(4);
DECLARE @rate DECIMAL(4,2);
DECLARE @disc DECIMAL(10,2);
DECLARE @rate2 DECIMAL(4,2);
DECLARE @disc2 DECIMAL(10,2);
DECLARE @orders_before BIGINT;

SET @orders_before = (SELECT COUNT_BIG(*) FROM dbo.orders);

/* ---------- 正常路径：fn_discount_rate 直接调用 ---------- */

/* 01 非会员（member_id NULL） */
SET @case=N'01';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(NULL, 99.99, 1);
    INSERT INTO @R VALUES (@case,N'非会员 金额99.99',N'1.00',CAST(@rate AS NVARCHAR(10)),
        CASE WHEN @rate=1.00 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'非会员 金额99.99',N'1.00',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 02 会员 金额 99.99 → 0.95（阈值下界） */
SET @case=N'02';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(1, 99.99, 1);
    INSERT INTO @R VALUES (@case,N'会员 金额99.99（<100）',N'0.95',CAST(@rate AS NVARCHAR(10)),
        CASE WHEN @rate=0.95 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'会员 金额99.99（<100）',N'0.95',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 03 会员 金额 100.00 → 0.90（阈值上界） */
SET @case=N'03';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(1, 100.00, 1);
    INSERT INTO @R VALUES (@case,N'会员 金额100.00（≥100）',N'0.90',CAST(@rate AS NVARCHAR(10)),
        CASE WHEN @rate=0.90 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'会员 金额100.00（≥100）',N'0.90',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 04 会员 金额 151.00 → 0.90（高于阈值） */
SET @case=N'04';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(1, 151.00, 1);
    INSERT INTO @R VALUES (@case,N'会员 金额151.00',N'0.90',CAST(@rate AS NVARCHAR(10)),
        CASE WHEN @rate=0.90 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'会员 金额151.00',N'0.90',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 05 会员 金额 0 → 0.95，优惠 0 */
SET @case=N'05';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(1, 0, 1);
    SET @disc = dbo.fn_discount_amount(1, 0, 1);
    INSERT INTO @R VALUES (@case,N'会员 金额0',N'0.95 / 0.00',
        CONCAT(CAST(@rate AS NVARCHAR(10)),N' / ',CAST(@disc AS NVARCHAR(10))),
        CASE WHEN @rate=0.95 AND @disc=0.00 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'会员 金额0',N'0.95 / 0.00',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 06 分类 NULL 允许（只做会员规则，不影响折扣率） */
SET @case=N'06';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(1, 99.99, NULL);
    INSERT INTO @R VALUES (@case,N'分类 NULL + 会员99.99',N'0.95',CAST(@rate AS NVARCHAR(10)),
        CASE WHEN @rate=0.95 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'分类 NULL + 会员99.99',N'0.95',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* ---------- 对拍：优惠金额与成交价 ---------- */

/* 07 优惠金额对拍（三档） */
SET @case=N'07';
BEGIN TRY
    SET @disc = dbo.fn_discount_amount(1, 99.99, 1);   -- ROUND(4.9995,2)=5.00
    SET @disc2 = dbo.fn_discount_amount(1, 151.00, 1); -- 15.10
    INSERT INTO @R VALUES (@case,N'会员99.99→5.00 / 151.00→15.10',N'5.00 / 15.10',
        CONCAT(CAST(@disc AS NVARCHAR(10)),N' / ',CAST(@disc2 AS NVARCHAR(10))),
        CASE WHEN @disc=5.00 AND @disc2=15.10 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'会员99.99→5.00 / 151.00→15.10',N'5.00 / 15.10',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 08 半分钱边界：先舍入优惠金额，再从原价扣除。 */
SET @case=N'08';
BEGIN TRY
    DECLARE @amount DECIMAL(10,2) = 18.10;
    EXEC dbo.sp_discount_quote @member_id=1, @order_amount=@amount, @category_id=1,
         @rate=@rate OUTPUT, @discount_amount=@disc OUTPUT;
    INSERT INTO @R VALUES (@case,N'半分边界：先舍入优惠再扣减',N'优惠0.91 / 实收17.19',
        CONCAT(N'优惠', @disc, N' / 实收', @amount - @disc),
        CASE WHEN @rate=0.95 AND @disc=0.91
              AND dbo.fn_discount_amount(1, @amount, 1)=@disc
              AND @amount - @disc=17.19 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'半分边界：先舍入优惠再扣减',N'优惠0.91 / 实收17.19',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* ---------- 存储过程正常路径 ---------- */

/* 09 sp_discount_quote：会员 99.99 */
SET @case=N'09';
BEGIN TRY
    EXEC dbo.sp_discount_quote @member_id=1, @order_amount=99.99, @category_id=1,
         @rate=@rate OUTPUT, @discount_amount=@disc OUTPUT;
    INSERT INTO @R VALUES (@case,N'sp 会员99.99',N'0.95 / 5.00',
        CONCAT(CAST(@rate AS NVARCHAR(10)),N' / ',CAST(@disc AS NVARCHAR(10))),
        CASE WHEN @rate=0.95 AND @disc=5.00 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'sp 会员99.99',N'0.95 / 5.00',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 10 sp_discount_quote：非会员（member_id NULL） */
SET @case=N'10';
BEGIN TRY
    EXEC dbo.sp_discount_quote @member_id=NULL, @order_amount=151.00, @category_id=NULL,
         @rate=@rate OUTPUT, @discount_amount=@disc OUTPUT;
    INSERT INTO @R VALUES (@case,N'sp 非会员151.00',N'1.00 / 0.00',
        CONCAT(CAST(@rate AS NVARCHAR(10)),N' / ',CAST(@disc AS NVARCHAR(10))),
        CASE WHEN @rate=1.00 AND @disc=0.00 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'sp 非会员151.00',N'1.00 / 0.00',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* ---------- 异常路径：sp_discount_quote 错误码 ---------- */

/* 11 会员不存在 → 51002 */
SET @case=N'11';
BEGIN TRY
    EXEC dbo.sp_discount_quote @member_id=999999, @order_amount=50.00, @category_id=1,
         @rate=@rate OUTPUT, @discount_amount=@disc OUTPUT;
    INSERT INTO @R VALUES (@case,N'会员999999不存在',N'51002',N'意外成功',N'不符合');
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'会员999999不存在',N'51002',CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER()=51002 THEN N'符合' ELSE N'不符合' END);
END CATCH

/* 12 分类不存在 → 51002 */
SET @case=N'12';
BEGIN TRY
    EXEC dbo.sp_discount_quote @member_id=1, @order_amount=50.00, @category_id=999999,
         @rate=@rate OUTPUT, @discount_amount=@disc OUTPUT;
    INSERT INTO @R VALUES (@case,N'分类999999不存在',N'51002',N'意外成功',N'不符合');
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'分类999999不存在',N'51002',CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER()=51002 THEN N'符合' ELSE N'不符合' END);
END CATCH

/* 13 金额 NULL → 51001 */
SET @case=N'13';
BEGIN TRY
    EXEC dbo.sp_discount_quote @member_id=1, @order_amount=NULL, @category_id=1,
         @rate=@rate OUTPUT, @discount_amount=@disc OUTPUT;
    INSERT INTO @R VALUES (@case,N'金额NULL',N'51001',N'意外成功',N'不符合');
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'金额NULL',N'51001',CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER()=51001 THEN N'符合' ELSE N'不符合' END);
END CATCH

/* 14 金额为负 → 51003 */
SET @case=N'14';
BEGIN TRY
    EXEC dbo.sp_discount_quote @member_id=1, @order_amount=-1.00, @category_id=1,
         @rate=@rate OUTPUT, @discount_amount=@disc OUTPUT;
    INSERT INTO @R VALUES (@case,N'金额-1.00',N'51003',N'意外成功',N'不符合');
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'金额-1.00',N'51003',CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER()=51003 THEN N'符合' ELSE N'不符合' END);
END CATCH

/* 15 金额越界 → 8114（参数 DECIMAL(10,2) 上限 99999999.99，
      100000000.00 在参数转换时即报类型转换错误 8114，实测于
      SQL Server 2025 Express；部分版本可能报 8115 算术溢出，
      两者同属类型上限保护。过程内 >99999999.99 分支为防御性检查，
      类型上限先于业务校验触发） */
SET @case=N'15';
BEGIN TRY
    EXEC dbo.sp_discount_quote @member_id=1, @order_amount=100000000.00, @category_id=1,
         @rate=@rate OUTPUT, @discount_amount=@disc OUTPUT;
    INSERT INTO @R VALUES (@case,N'金额100000000.00（类型上限）',N'8114（或 8115）',N'意外成功',N'不符合');
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'金额100000000.00（类型上限）',N'8114（或 8115）',CONCAT(N'错误 ',ERROR_NUMBER()),
        CASE WHEN ERROR_NUMBER() IN (8114,8115) THEN N'符合' ELSE N'不符合' END);
END CATCH

/* ---------- 异常路径：函数返回 NULL（标量函数禁止 THROW，见交接记录） ---------- */

/* 16 会员不存在 → fn 返回 NULL */
SET @case=N'16';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(999999, 50.00, 1);
    INSERT INTO @R VALUES (@case,N'fn 会员不存在→NULL',N'NULL',ISNULL(CAST(@rate AS NVARCHAR(10)),N'NULL'),
        CASE WHEN @rate IS NULL THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'fn 会员不存在→NULL',N'NULL',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 17 分类不存在 → fn 返回 NULL */
SET @case=N'17';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(1, 50.00, 999999);
    INSERT INTO @R VALUES (@case,N'fn 分类不存在→NULL',N'NULL',ISNULL(CAST(@rate AS NVARCHAR(10)),N'NULL'),
        CASE WHEN @rate IS NULL THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'fn 分类不存在→NULL',N'NULL',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 18 金额 NULL → fn 返回 NULL */
SET @case=N'18';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(1, NULL, 1);
    INSERT INTO @R VALUES (@case,N'fn 金额NULL→NULL',N'NULL',ISNULL(CAST(@rate AS NVARCHAR(10)),N'NULL'),
        CASE WHEN @rate IS NULL THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'fn 金额NULL→NULL',N'NULL',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 19 金额为负 → fn 返回 NULL */
SET @case=N'19';
BEGIN TRY
    SET @rate = dbo.fn_discount_rate(1, -1.00, 1);
    INSERT INTO @R VALUES (@case,N'fn 金额-1.00→NULL',N'NULL',ISNULL(CAST(@rate AS NVARCHAR(10)),N'NULL'),
        CASE WHEN @rate IS NULL THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'fn 金额-1.00→NULL',N'NULL',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* ---------- 重复调用与无副作用 ---------- */

/* 20 重复调用结果一致（fn 与 sp 各两次） */
SET @case=N'20';
BEGIN TRY
    DECLARE @r1 DECIMAL(4,2), @r2 DECIMAL(4,2), @d1 DECIMAL(10,2), @d2 DECIMAL(10,2);
    SET @r1 = dbo.fn_discount_rate(2, 88.88, 1);
    SET @r2 = dbo.fn_discount_rate(2, 88.88, 1);
    EXEC dbo.sp_discount_quote @member_id=2, @order_amount=88.88, @category_id=1,
         @rate=@rate OUTPUT, @discount_amount=@disc OUTPUT;
    SET @d1=@disc;
    EXEC dbo.sp_discount_quote @member_id=2, @order_amount=88.88, @category_id=1,
         @rate=@rate2 OUTPUT, @discount_amount=@disc2 OUTPUT;
    INSERT INTO @R VALUES (@case,N'同输入重复调用（fn×2 / sp×2）',N'0.95 / 4.44 一致',
        CONCAT(@r1,N',',@r2,N',',@d1,N',',@disc2),
        CASE WHEN @r1=@r2 AND @r1=0.95 AND @d1=@disc2 AND @d1=4.44 THEN N'符合' ELSE N'不符合' END);
END TRY BEGIN CATCH
    INSERT INTO @R VALUES (@case,N'同输入重复调用（fn×2 / sp×2）',N'0.95 / 4.44 一致',CONCAT(N'错误 ',ERROR_NUMBER()),N'不符合');
END CATCH

/* 21 无副作用：调用前后 orders 行数不变 */
SET @case=N'21';
INSERT INTO @R VALUES (@case,N'全部用例不写业务表',N'行数不变',
    CONCAT(CAST(@orders_before AS NVARCHAR(20)),N' → ',
           CAST((SELECT COUNT_BIG(*) FROM dbo.orders) AS NVARCHAR(20))),
    CASE WHEN (SELECT COUNT_BIG(*) FROM dbo.orders)=@orders_before THEN N'符合' ELSE N'不符合' END);

/* ---------- 汇总输出 ---------- */
SELECT * FROM @R ORDER BY 编号;
SELECT (SELECT COUNT(*) FROM @R WHERE 判定=N'符合') AS 符合, COUNT(*) AS 总数 FROM @R;

IF EXISTS (SELECT 1 FROM @R WHERE 判定=N'不符合')
    THROW 50050, N'test_discount.sql：存在不符合预期的用例', 1;
GO

PRINT N'test_discount.sql 全部用例通过。';
GO
