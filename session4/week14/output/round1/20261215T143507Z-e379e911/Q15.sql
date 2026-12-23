-- 查询每个分类及其父分类名称，以及直接商品数量，根分类的父分类显示为“(根分类)”
SELECT
    c.category_name AS '分类名称',
    p.parent_id AS '父分类编号',
    p.category_name AS '父分类名称',
    COUNT(DISTINCT o.product_id) AS '直接商品数量'
FROM
    category c
LEFT JOIN
    product p ON c.category_id = p.category_id
LEFT JOIN
    orders o ON p.product_id = o.product_id
WHERE
    c.category_id = p.category_id
GROUP BY
    c.category_name, p.parent_id, p.category_name
HAVING
    p.parent_id IS NOT NULL OR c.category_id = (SELECT category_id FROM category WHERE parent_id IS NULL)