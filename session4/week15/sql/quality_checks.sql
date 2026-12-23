/* 第 15 周（陈建宇）C3 质量检查 SQL —— 交付物 D7。
   前置：同一会话中已由 tools/run_quality_checks.py 按 data/feature_dataset.csv 建好
   临时表 #w15_feature（12 列，与导出一致），并已连到装载历史数据的测试库。
   输出：每个检查一行 check_id / check_name / expected / actual / pass / detail，
   pass = 1 表示通过。只读，不修改业务表。

   检查覆盖：行数、唯一性、日期跨度与连续性、每日商品数、商品范围、零销量补齐、
   仅已完成口径、已取消排除、数量/订单数/金额一致性、周末与节假日标记、
   空值/负数、商品属性一致、按日期先后划分（train 75 天 / test 15 天，无交叉）。 */
;WITH f AS (
    SELECT * FROM #w15_feature
),
dates AS (
    SELECT DISTINCT sale_date FROM f
),
date_stats AS (
    SELECT COUNT(*) AS n_dates,
           MIN(sale_date) AS min_d,
           MAX(sale_date) AS max_d
    FROM dates
),
seq AS (
    SELECT sale_date,
           ROW_NUMBER() OVER (ORDER BY sale_date) AS rn,
           COUNT(*) OVER () AS total
    FROM dates
),
gaps AS (
    SELECT COUNT(*) AS n_gaps
    FROM seq AS a
    INNER JOIN seq AS b ON b.rn = a.rn + 1
    WHERE DATEDIFF(DAY, a.sale_date, b.sale_date) <> 1
),
per_day AS (
    SELECT sale_date, COUNT(*) AS n_rows, COUNT(DISTINCT product_id) AS n_products
    FROM f
    GROUP BY sale_date
),
per_day_stats AS (
    SELECT MIN(n_rows) AS min_rows, MAX(n_rows) AS max_rows,
           MIN(n_products) AS min_products, MAX(n_products) AS max_products,
           SUM(CASE WHEN n_rows <> 10 OR n_products <> 10 THEN 1 ELSE 0 END) AS bad_days
    FROM per_day
),
dup_pairs AS (
    SELECT COUNT(*) AS n_dups
    FROM (
        SELECT sale_date, product_id
        FROM f
        GROUP BY sale_date, product_id
        HAVING COUNT(*) > 1
    ) AS d
),
scope AS (
    SELECT COUNT(DISTINCT product_code) AS n_codes,
           SUM(CASE WHEN product_code NOT IN ('P001', 'P002', 'P003', 'P004', 'P005',
                                              'P006', 'P007', 'P008', 'P009', 'P010')
                    THEN 1 ELSE 0 END) AS out_of_scope,
           COUNT(DISTINCT product_id) AS n_ids
    FROM f
),
zero_stats AS (
    SELECT SUM(CASE WHEN sales_qty = 0 THEN 1 ELSE 0 END) AS n_zero_rows,
           SUM(CASE WHEN sales_qty = 0 AND (order_count <> 0 OR sales_amount <> 0)
                    THEN 1 ELSE 0 END) AS bad_zero_rows
    FROM f
),
comp AS (
    SELECT CONVERT(date, o.order_time) AS sale_date,
           oi.product_id,
           SUM(oi.quantity) AS qty,
           COUNT(DISTINCT o.order_id) AS cnt,
           SUM(oi.quantity * oi.unit_price) AS amt
    FROM dbo.orders AS o
    INNER JOIN dbo.order_item AS oi ON oi.order_id = o.order_id
    WHERE o.status = N'已完成'
    GROUP BY CONVERT(date, o.order_time), oi.product_id
),
allst AS (
    SELECT CONVERT(date, o.order_time) AS sale_date,
           oi.product_id,
           SUM(oi.quantity) AS qty
    FROM dbo.orders AS o
    INNER JOIN dbo.order_item AS oi ON oi.order_id = o.order_id
    GROUP BY CONVERT(date, o.order_time), oi.product_id
),
completed_diff AS (
    SELECT COUNT(*) AS n_diff
    FROM f
    LEFT JOIN comp AS c ON c.sale_date = f.sale_date AND c.product_id = f.product_id
    WHERE f.sales_qty <> COALESCE(c.qty, 0)
       OR f.order_count <> COALESCE(c.cnt, 0)
       OR f.sales_amount <> COALESCE(c.amt, 0)
),
cancel_stats AS (
    SELECT
        (SELECT COUNT(*) FROM dbo.orders WHERE status = N'已取消') AS n_cancelled_orders,
        (SELECT COUNT(*) FROM dbo.orders AS o
         INNER JOIN dbo.order_item AS oi ON oi.order_id = o.order_id
         WHERE o.status = N'已取消') AS n_cancelled_items,
        (SELECT COALESCE(SUM(oi.quantity), 0) FROM dbo.orders AS o
         INNER JOIN dbo.order_item AS oi ON oi.order_id = o.order_id
         WHERE o.status = N'已取消') AS cancelled_qty,
        (SELECT COUNT(*) FROM f
         INNER JOIN allst AS a ON a.sale_date = f.sale_date AND a.product_id = f.product_id
         WHERE a.qty > f.sales_qty) AS n_rows_affected
),
weekday_bad AS (
    SELECT COUNT(*) AS n_bad
    FROM f
    WHERE f.is_weekend <> CASE
            WHEN DATEDIFF(DAY, CONVERT(date, '1900-01-01'), f.sale_date) % 7 IN (5, 6) THEN 1
            ELSE 0 END
),
holidays AS (
    SELECT v.holiday_date, v.holiday_name
    FROM (VALUES
        (CONVERT(date, '2026-09-25'), N'中秋节'),
        (CONVERT(date, '2026-10-01'), N'国庆节'),
        (CONVERT(date, '2026-10-02'), N'国庆节'),
        (CONVERT(date, '2026-10-03'), N'国庆节'),
        (CONVERT(date, '2026-10-04'), N'国庆节'),
        (CONVERT(date, '2026-10-05'), N'国庆节'),
        (CONVERT(date, '2026-10-06'), N'国庆节'),
        (CONVERT(date, '2026-10-07'), N'国庆节')
    ) AS v(holiday_date, holiday_name)
),
holiday_bad AS (
    SELECT COUNT(*) AS n_bad
    FROM f
    LEFT JOIN holidays AS h ON h.holiday_date = f.sale_date
    WHERE f.is_holiday <> CASE WHEN h.holiday_name IS NULL THEN 0 ELSE 1 END
       OR ISNULL(f.holiday_name, N'') <> ISNULL(h.holiday_name, N'')
),
holiday_found AS (
    SELECT COUNT(*) AS n_holiday_rows,
           COUNT(DISTINCT f.holiday_name) AS n_names
    FROM f
    WHERE f.is_holiday = 1
),
shape AS (
    SELECT
        SUM(CASE WHEN f.sales_qty < 0 OR f.order_count < 0 OR f.sales_amount < 0 OR f.price < 0
                 THEN 1 ELSE 0 END) AS n_negative,
        SUM(CASE WHEN f.sales_qty = 0 AND f.order_count <> 0 THEN 1 ELSE 0 END) AS n_zero_bad_order,
        SUM(CASE WHEN f.sales_qty > 0 AND f.order_count < 1 THEN 1 ELSE 0 END) AS n_pos_no_order,
        SUM(CASE WHEN f.sales_qty > 0 AND f.sales_amount <= 0 THEN 1 ELSE 0 END) AS n_pos_no_amount
    FROM f
),
null_bad AS (
    SELECT
        SUM(CASE WHEN sale_date IS NULL OR product_id IS NULL OR product_code IS NULL
                   OR product_name IS NULL OR category_id IS NULL OR price IS NULL
                   OR sales_qty IS NULL OR order_count IS NULL OR sales_amount IS NULL
                   OR is_weekend IS NULL OR is_holiday IS NULL THEN 1 ELSE 0 END) AS n_null_mandatory,
        SUM(CASE WHEN (is_holiday = 1 AND ISNULL(holiday_name, N'') = N'')
                   OR (is_holiday = 0 AND holiday_name IS NOT NULL AND holiday_name <> N'') THEN 1 ELSE 0 END) AS n_null_holiday_bad
    FROM f
),
attr_bad AS (
    SELECT COUNT(*) AS n_bad
    FROM (
        SELECT product_id
        FROM f
        GROUP BY product_id
        HAVING COUNT(DISTINCT product_code) > 1 OR COUNT(DISTINCT product_name) > 1
            OR COUNT(DISTINCT category_id) > 1 OR COUNT(DISTINCT price) > 1
    ) AS x
),
split_dates AS (
    SELECT sale_date, rn, total,
           CASE WHEN rn <= total - 15 THEN 0 ELSE 1 END AS is_test
    FROM seq
),
split_stats AS (
    SELECT
        SUM(CASE WHEN is_test = 0 THEN 1 ELSE 0 END) AS n_train_days,
        SUM(CASE WHEN is_test = 1 THEN 1 ELSE 0 END) AS n_test_days,
        MIN(CASE WHEN is_test = 0 THEN sale_date END) AS train_min,
        MAX(CASE WHEN is_test = 0 THEN sale_date END) AS train_max,
        MIN(CASE WHEN is_test = 1 THEN sale_date END) AS test_min,
        MAX(CASE WHEN is_test = 1 THEN sale_date END) AS test_max
    FROM split_dates
),
split_rows AS (
    SELECT
        SUM(CASE WHEN s.is_test = 0 THEN 1 ELSE 0 END) AS n_train_rows,
        SUM(CASE WHEN s.is_test = 1 THEN 1 ELSE 0 END) AS n_test_rows
    FROM f
    INNER JOIN split_dates AS s ON s.sale_date = f.sale_date
),
split_overlap AS (
    SELECT COUNT(*) AS n_overlap
    FROM split_dates AS a
    INNER JOIN split_dates AS b ON a.sale_date = b.sale_date
    WHERE a.is_test = 0 AND b.is_test = 1
)
SELECT check_id, check_name, expected, actual,
       CAST(pass AS BIT) AS pass, detail
FROM (
    SELECT N'C01' AS check_id, N'行数 = 10 个商品 × 90 天 = 900' AS check_name,
           N'900' AS expected,
           CAST((SELECT COUNT(*) FROM f) AS NVARCHAR(100)) AS actual,
           CASE WHEN (SELECT COUNT(*) FROM f) = 900 THEN 1 ELSE 0 END AS pass,
           N'COUNT(*) FROM feature_dataset' AS detail
    UNION ALL
    SELECT N'C02', N'(sale_date, product_id) 唯一，无重复',
           N'重复组=0',
           CONCAT(N'重复组=', (SELECT n_dups FROM dup_pairs)),
           CASE WHEN (SELECT n_dups FROM dup_pairs) = 0 THEN 1 ELSE 0 END,
           N'GROUP BY sale_date, product_id HAVING COUNT(*)>1'
    UNION ALL
    SELECT N'C03', N'日期跨度 90 天：2026-09-14 ~ 2026-12-12',
           N'90 天：2026-09-14 ~ 2026-12-12',
           CONCAT((SELECT n_dates FROM date_stats), N' 天：',
                  CONVERT(varchar(10), (SELECT min_d FROM date_stats), 23), N' ~ ',
                  CONVERT(varchar(10), (SELECT max_d FROM date_stats), 23)),
           CASE WHEN (SELECT n_dates FROM date_stats) = 90
                 AND (SELECT min_d FROM date_stats) = CONVERT(date, '2026-09-14')
                 AND (SELECT max_d FROM date_stats) = CONVERT(date, '2026-12-12')
                 AND DATEDIFF(DAY, (SELECT min_d FROM date_stats), (SELECT max_d FROM date_stats)) = 89
                THEN 1 ELSE 0 END,
           N'COUNT(DISTINCT sale_date)、MIN/MAX(sale_date)'
    UNION ALL
    SELECT N'C04', N'日期连续，90 天无缺口',
           N'相邻日期差均为 1 天，缺口=0',
           CONCAT(N'缺口=', (SELECT n_gaps FROM gaps)),
           CASE WHEN (SELECT n_gaps FROM gaps) = 0
                 AND (SELECT n_dates FROM date_stats) =
                     DATEDIFF(DAY, (SELECT min_d FROM date_stats), (SELECT max_d FROM date_stats)) + 1
                THEN 1 ELSE 0 END,
           N'ROW_NUMBER() 相邻日期 DATEDIFF=1'
    UNION ALL
    SELECT N'C05', N'每天都有 10 个商品（10 行 / 10 个不同 product_id）',
           N'每天 10 行、10 个商品，异常天=0',
           CONCAT(N'行数 min=', (SELECT min_rows FROM per_day_stats),
                  N', max=', (SELECT max_rows FROM per_day_stats),
                  N'；商品 min=', (SELECT min_products FROM per_day_stats),
                  N', max=', (SELECT max_products FROM per_day_stats)),
           CASE WHEN (SELECT bad_days FROM per_day_stats) = 0 THEN 1 ELSE 0 END,
           N'按 sale_date 分组检查行数与 DISTINCT product_id'
    UNION ALL
    SELECT N'C06', N'商品范围恰为在售 10 个：P001—P010',
           N'10 个编码，越界行=0',
           CONCAT(N'编码数=', (SELECT n_codes FROM scope),
                  N'，product_id 数=', (SELECT n_ids FROM scope),
                  N'，越界行=', (SELECT out_of_scope FROM scope)),
           CASE WHEN (SELECT n_codes FROM scope) = 10
                 AND (SELECT n_ids FROM scope) = 10
                 AND (SELECT out_of_scope FROM scope) = 0 THEN 1 ELSE 0 END,
           N'product_code NOT IN (P001..P010) 计 0；P011 不应出现'
    UNION ALL
    SELECT N'C07', N'无销售日期保留并补 0（零销量行存在且三指标全 0）',
           N'零销量行>0 且其中非 0 行=0',
           CONCAT(N'零销量行=', (SELECT n_zero_rows FROM zero_stats),
                  N'，其中非 0=', (SELECT bad_zero_rows FROM zero_stats)),
           CASE WHEN (SELECT n_zero_rows FROM zero_stats) > 0
                 AND (SELECT bad_zero_rows FROM zero_stats) = 0 THEN 1 ELSE 0 END,
           N'sales_qty=0 的行数（不能缺行）；同时要求 order_count=0、sales_amount=0'
    UNION ALL
    SELECT N'C08', N'销量/订单数/金额与已完成订单明细重算一致',
           N'差异行=0',
           CONCAT(N'差异行=', (SELECT n_diff FROM completed_diff)),
           CASE WHEN (SELECT n_diff FROM completed_diff) = 0 THEN 1 ELSE 0 END,
           N'对 orders(status=已完成) JOIN order_item 按日/商品重算 qty、COUNT(DISTINCT order_id)、SUM(qty*unit_price)'
    UNION ALL
    SELECT N'C09', N'已取消订单存在且未计入销量',
           N'已取消明细>0 且受影响网格行>0',
           CONCAT(N'已取消订单=', (SELECT n_cancelled_orders FROM cancel_stats),
                  N'，已取消明细行=', (SELECT n_cancelled_items FROM cancel_stats),
                  N'，取消数量=', (SELECT cancelled_qty FROM cancel_stats),
                  N'，受影响网格行=', (SELECT n_rows_affected FROM cancel_stats)),
           CASE WHEN (SELECT n_cancelled_items FROM cancel_stats) > 0
                 AND (SELECT cancelled_qty FROM cancel_stats) > 0
                 AND (SELECT n_rows_affected FROM cancel_stats) > 0 THEN 1 ELSE 0 END,
           N'全状态口径 SUM(qty) > feature.sales_qty 的行数；若为 0 则无法证明过滤生效'
    UNION ALL
    SELECT N'C10', N'零销量与正销量的内部关系自洽',
           N'零销量: order_count=0、sales_amount=0；正销量: order_count>=1、sales_amount>0',
           CONCAT(N'零销量但订单数非0=', (SELECT n_zero_bad_order FROM shape),
                  N'，正销量但无订单=', (SELECT n_pos_no_order FROM shape),
                  N'，正销量但金额<=0=', (SELECT n_pos_no_amount FROM shape)),
           CASE WHEN (SELECT n_zero_bad_order FROM shape) = 0
                 AND (SELECT n_pos_no_order FROM shape) = 0
                 AND (SELECT n_pos_no_amount FROM shape) = 0 THEN 1 ELSE 0 END,
           N'逐行 CASE 统计不满足行数'
    UNION ALL
    SELECT N'C11', N'无负数指标',
           N'负数行=0',
           CONCAT(N'负数行=', (SELECT n_negative FROM shape)),
           CASE WHEN (SELECT n_negative FROM shape) = 0 THEN 1 ELSE 0 END,
           N'sales_qty/order_count/sales_amount/price < 0 的行数'
    UNION ALL
    SELECT N'C12', N'必填列无 NULL；holiday_name 仅在节假日非空',
           N'必填 NULL=0，holiday_name 规则不符=0',
           CONCAT(N'必填 NULL=', (SELECT n_null_mandatory FROM null_bad),
                  N'，holiday_name 不符=', (SELECT n_null_holiday_bad FROM null_bad)),
           CASE WHEN (SELECT n_null_mandatory FROM null_bad) = 0
                 AND (SELECT n_null_holiday_bad FROM null_bad) = 0 THEN 1 ELSE 0 END,
           N'11 个必填列 IS NULL 计数；is_holiday=1 时 holiday_name 非空，=0 时为空（NULL 或空串）'
    UNION ALL
    SELECT N'C13', N'is_weekend 与真实周末一致',
           N'不符行=0',
           CONCAT(N'不符行=', (SELECT n_bad FROM weekday_bad)),
           CASE WHEN (SELECT n_bad FROM weekday_bad) = 0 THEN 1 ELSE 0 END,
           N'1900-01-01（周一）起 DATEDIFF % 7 IN (5,6) 判定周六/周日，不依赖 DATEFIRST'
    UNION ALL
    SELECT N'C14', N'is_holiday / holiday_name 与固定节假日映射一致，且至少含 2 个节日',
           N'不符行=0，节日行>0，节日名称>=2',
           CONCAT(N'不符行=', (SELECT n_bad FROM holiday_bad),
                  N'，节假日网格行=', (SELECT n_holiday_rows FROM holiday_found),
                  N'，节日名称数=', (SELECT n_names FROM holiday_found)),
           CASE WHEN (SELECT n_bad FROM holiday_bad) = 0
                 AND (SELECT n_holiday_rows FROM holiday_found) > 0
                 AND (SELECT n_names FROM holiday_found) >= 2 THEN 1 ELSE 0 END,
           N'手工映射：2026-09-25 中秋节；2026-10-01 ~ 10-07 国庆节'
    UNION ALL
    SELECT N'C15', N'同一商品各行的编码/名称/分类/价格一致',
           N'属性冲突商品=0',
           CONCAT(N'属性冲突商品=', (SELECT n_bad FROM attr_bad)),
           CASE WHEN (SELECT n_bad FROM attr_bad) = 0 THEN 1 ELSE 0 END,
           N'按 product_id 分组检查 COUNT(DISTINCT product_code/name/category_id/price) 均 <=1'
    UNION ALL
    SELECT N'C16', N'按日期先后划分：train 75 天 / test 15 天，MAX(train) < MIN(test)',
           N'75 天 / 15 天，且 MAX(train) < MIN(test)',
           CONCAT(N'train=', (SELECT n_train_days FROM split_stats), N' 天（',
                  CONVERT(varchar(10), (SELECT train_min FROM split_stats), 23), N' ~ ',
                  CONVERT(varchar(10), (SELECT train_max FROM split_stats), 23), N'）；test=',
                  (SELECT n_test_days FROM split_stats), N' 天（',
                  CONVERT(varchar(10), (SELECT test_min FROM split_stats), 23), N' ~ ',
                  CONVERT(varchar(10), (SELECT test_max FROM split_stats), 23), N'）'),
           CASE WHEN (SELECT n_train_days FROM split_stats) = 75
                 AND (SELECT n_test_days FROM split_stats) = 15
                 AND (SELECT train_max FROM split_stats) < (SELECT test_min FROM split_stats)
                 AND (SELECT train_min FROM split_stats) = (SELECT min_d FROM date_stats)
                 AND (SELECT test_max FROM split_stats) = (SELECT max_d FROM date_stats)
                THEN 1 ELSE 0 END,
           N'按 sale_date 升序 ROW_NUMBER()，前 total-15 天为 train，其余为 test（无随机）'
    UNION ALL
    SELECT N'C17', N'划分后行数：train 750 / test 150',
           N'train=750，test=150',
           CONCAT(N'train=', (SELECT n_train_rows FROM split_rows),
                  N'，test=', (SELECT n_test_rows FROM split_rows)),
           CASE WHEN (SELECT n_train_rows FROM split_rows) = 750
                 AND (SELECT n_test_rows FROM split_rows) = 150 THEN 1 ELSE 0 END,
           N'train 行数 = 75×10，test 行数 = 15×10'
    UNION ALL
    SELECT N'C18', N'训练集与测试集日期不交叉、无重叠',
           N'交叉日期=0',
           CONCAT(N'交叉日期=', (SELECT n_overlap FROM split_overlap)),
           CASE WHEN (SELECT n_overlap FROM split_overlap) = 0 THEN 1 ELSE 0 END,
           N'train 日期集合与 test 日期集合交集'
) AS checks
ORDER BY check_id;
