-- 查询当前库存低于安全库存的原料编码、名称、当前库存和安全库存
SELECT
    m.material_code,
    m.material_name,
    i.quantity AS current_stock,
    i.safety_stock
FROM
    material m
LEFT JOIN
    inventory i ON m.material_id = i.material_id
WHERE
    i.quantity < i.safety_stock