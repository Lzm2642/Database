SELECT material_batch.material_code, material_batch.material_name, material_batch.batch_no, material_batch.remaining_quantity, material_batch.expire_time
FROM material_batch
WHERE material_batch.expire_time <= '2026-09-22' AND material_batch.status = '在库'
ORDER BY material_batch.material_code ASC