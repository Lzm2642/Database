-- 查询2026年9月22日前到期且仍有剩余的原料批次
SELECT
    m.material_code,
    m.material_name,
    mb.batch_no,
    mb.remaining_quantity,
    mb.expire_time
FROM
    material_batch mb
JOIN
    material m ON mb.material_id = m.material_id
WHERE
    mb.expire_time <= '2026-09-22' AND mb.remaining_quantity > 0