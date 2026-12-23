SELECT material.material_code, material.material_name, inventory.quantity, inventory.safety_stock
FROM material
JOIN inventory ON material.material_id = inventory.material_id
WHERE inventory.quantity < inventory.safety_stock