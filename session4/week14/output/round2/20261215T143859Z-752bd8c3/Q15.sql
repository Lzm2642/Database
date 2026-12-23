-- 查询每个分类及其父分类名称，根分类的父分类显示为“(根分类)”，并统计直接商品数量
SELECT
    c.category_name AS '分类名称',
    COALESCE(p.category_name, '(根分类)') AS '父分类名称',
    COUNT(DISTINCT p.product_id) AS '直接商品数量'
FROM
    category c
LEFT JOIN
    category p ON c.parent_id = p.category_id
LEFT JOIN
    product p ON c.category_id = p.category_id
GROUP BY
    c.category_name, COALESCE(p.category_name, '(根分类)')