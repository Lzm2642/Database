/* 第11周窗口验收：直接执行原交付window_query.sql，验证其三个实际结果。
   从session3/week11运行sqlcmd；不复制另一套窗口查询替代交付文件。
   原文件保留临时结果供当前连接断言，重放时自动重建，不写业务表。 */
:On Error exit
:r window_query.sql
SET NOCOUNT ON;
IF OBJECT_ID('tempdb..#w11_window_rank') IS NULL
 OR OBJECT_ID('tempdb..#w11_window_cumulative') IS NULL
 OR OBJECT_ID('tempdb..#w11_window_moving') IS NULL
 THROW 53100,N'原查询没有产生完整的三个结果',1;

/* 固定基线总量与真实并列，不把“存在并列输入”当作排名已经算对。 */
IF (SELECT COUNT(*) FROM #w11_window_rank)<>11
 OR (SELECT SUM(销售金额) FROM #w11_window_rank)<>2432.00
 OR (SELECT SUM(销售数量) FROM #w11_window_rank)<>83
 THROW 53101,N'实际商品输出行数/销售额/销量不符',1;
IF NOT EXISTS(SELECT 1 FROM #w11_window_rank WHERE 商品编号='P004' AND 金额名次_RANK=1)
 OR NOT EXISTS(SELECT 1 FROM #w11_window_rank WHERE 商品编号='P001' AND 金额名次_RANK=2)
 OR NOT EXISTS(SELECT 1 FROM #w11_window_rank WHERE 商品编号='P005' AND 金额名次_RANK=2)
 OR NOT EXISTS(SELECT 1 FROM #w11_window_rank WHERE 商品编号='P002' AND 金额名次_RANK=4)
 THROW 53102,N'实际RANK并列或跳号错误',1;
IF EXISTS(
 SELECT 1 FROM #w11_window_rank r
 WHERE r.数量名次_DENSE_RANK<>1+(SELECT COUNT(DISTINCT x.销售数量)
                                      FROM #w11_window_rank x WHERE x.销售数量>r.销售数量)
 OR r.订单数序号<>1+(SELECT COUNT(*) FROM #w11_window_rank x
                   WHERE x.订单数>r.订单数 OR (x.订单数=r.订单数 AND x.商品编号<r.商品编号))
)
 THROW 53103,N'实际DENSE_RANK或ROW_NUMBER结果错误',1;

/* 用独立原始日汇总对拍实际输出，累计期望通过普通聚合而非再写同一窗口求得。 */
IF OBJECT_ID('tempdb..#w11_expected_daily') IS NOT NULL DROP TABLE #w11_expected_daily;
SELECT CAST(o.order_time AS DATE) AS sale_date,
       COUNT(DISTINCT o.order_id) AS order_count,
       SUM(i.quantity) AS qty,
       CAST(SUM(i.quantity*i.unit_price) AS DECIMAL(10,2)) AS amount
INTO #w11_expected_daily
FROM dbo.orders o JOIN dbo.order_item i ON i.order_id=o.order_id
WHERE o.status<>N'已取消' AND o.order_time>='2026-09-01' AND o.order_time<'2026-10-01'
GROUP BY CAST(o.order_time AS DATE);
IF (SELECT COUNT(*) FROM #w11_window_cumulative)<>20
 OR (SELECT COUNT(*) FROM #w11_window_moving)<>20
 THROW 53104,N'实际每日输出行数错误',1;
IF EXISTS(
 SELECT 1 FROM #w11_window_cumulative c FULL JOIN #w11_expected_daily d ON c.订单日期=d.sale_date
 WHERE c.订单日期 IS NULL OR d.sale_date IS NULL
 OR c.当日订单数<>d.order_count OR c.当日销量<>d.qty OR c.当日销售额<>d.amount
 OR c.累计销售额<>(SELECT SUM(x.amount) FROM #w11_expected_daily x WHERE x.sale_date<=d.sale_date)
 OR c.累计销量<>(SELECT SUM(x.qty) FROM #w11_expected_daily x WHERE x.sale_date<=d.sale_date)
)
 THROW 53105,N'实际累计/每日汇总与原始数据不一致',1;

/* 逐行校验最近三个有效销售日，包含首行、第二行与跨无销售日窗口。 */
IF EXISTS(
 SELECT 1 FROM #w11_window_moving m FULL JOIN #w11_expected_daily d ON m.订单日期=d.sale_date
 OUTER APPLY (
  SELECT COUNT(*) AS n,CAST(AVG(t.amount) AS DECIMAL(10,2)) AS mean
  FROM (SELECT TOP(3) x.amount FROM #w11_expected_daily x
        WHERE x.sale_date<=d.sale_date ORDER BY x.sale_date DESC)t
 )e
 WHERE m.订单日期 IS NULL OR d.sale_date IS NULL OR m.当日销售额<>d.amount
 OR m.窗口内订单日数<>e.n OR m.最近3个订单日平均销售额<>e.mean
)
 THROW 53106,N'实际移动平均的值/窗口范围错误',1;
IF NOT EXISTS(SELECT 1 FROM #w11_window_moving WHERE 订单日期='2026-09-07'
              AND 窗口内订单日数=1 AND 最近3个订单日平均销售额=29.00)
 OR NOT EXISTS(SELECT 1 FROM #w11_window_moving WHERE 订单日期='2026-09-08'
              AND 窗口内订单日数=2 AND 最近3个订单日平均销售额=45.00)
 OR NOT EXISTS(SELECT 1 FROM #w11_window_moving WHERE 订单日期='2026-09-25'
              AND 窗口内订单日数=3 AND 最近3个订单日平均销售额=128.00)
 THROW 53107,N'实际窗口边界或跨空日期结果错误',1;
DROP TABLE #w11_expected_daily;
PRINT N'原window_query.sql实际输出验收通过：排名11行、累计20行、移动平均20行。';
GO
