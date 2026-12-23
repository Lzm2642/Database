from __future__ import annotations

from typing import Any

from .. import db


# The same availability rule is used by list and detail. Batch-backed stock must
# reconcile before it is presented as usable, matching order_service._stock_plan.
_INVENTORY_SELECT = """
WITH stock AS (
    SELECT m.material_id,m.material_code,m.material_name,m.unit,
           inv.quantity,inv.safety_stock,inv.storage_location,
           COUNT(b.batch_id) AS batch_count,
           ISNULL(SUM(b.remaining_quantity),0) AS batch_remaining,
           ISNULL(SUM(CASE WHEN b.in_time<=GETDATE() AND b.expire_time>GETDATE()
                      AND b.status IN (N'在库',N'已开封') THEN b.remaining_quantity ELSE 0 END),0) AS valid_batch_quantity
    FROM dbo.inventory inv JOIN dbo.material m ON m.material_id=inv.material_id
    LEFT JOIN dbo.material_batch b ON b.material_id=inv.material_id
    GROUP BY m.material_id,m.material_code,m.material_name,m.unit,
             inv.quantity,inv.safety_stock,inv.storage_location
)
SELECT stock.*,usable.available_quantity,
       dbo.fn_replenishment_qty(stock.material_id, stock.safety_stock) AS gap,
       CASE WHEN batch_count>0 AND batch_remaining<>quantity THEN N'待核对'
            WHEN usable.available_quantity<=0 THEN N'缺货'
            WHEN safety_stock=0 THEN N'未设阈值'
            WHEN usable.available_quantity<safety_stock THEN N'预警' ELSE N'正常' END AS stock_status
FROM stock CROSS APPLY (SELECT CASE WHEN batch_count=0 THEN quantity
    WHEN batch_remaining<>quantity THEN 0 ELSE valid_batch_quantity END AS available_quantity) usable
"""


def list_inventory() -> list[dict[str, Any]]:
    return db.query_all(_INVENTORY_SELECT + ' ORDER BY gap DESC,material_code')


def get_inventory(material_id: int) -> dict[str, Any] | None:
    return db.query_one(_INVENTORY_SELECT + ' WHERE material_id=?', (material_id,))


def adjust_inventory(cur, material_id, delta, reason, employee_id, batch_id):
    from .transaction_repo import one

    return one(cur, '''EXEC dbo.sp_inventory_adjust @material_id=?, @adjust_qty=?,
                       @reason=?, @employee_id=?, @batch_id=?''',
               (material_id, delta, reason, employee_id, batch_id))


def list_batches(material_id):
    return db.query_all('''SELECT *, CASE WHEN in_time<=GETDATE() AND expire_time>GETDATE()
        AND status IN (N'在库',N'已开封') THEN remaining_quantity ELSE 0 END AS available_quantity
        FROM dbo.material_batch WHERE material_id=? ORDER BY expire_time,in_time,batch_id''',(material_id,))


def receive_batch(cur, material_id, amount, employee_id, batch_no, expires, request_id=None):
    from .transaction_repo import one
    if request_id is not None:
        return one(cur, '''EXEC dbo.sp_restock_receive @request_id=?, @quantity=?,
            @operator_id=?, @batch_no=?, @expire_time=?, @material_id=?''',
            (request_id,amount,employee_id,batch_no,expires,material_id))
    return one(cur, '''EXEC dbo.sp_receive_batch @material_id=?, @quantity=?,
        @operator_id=?, @batch_no=?, @expire_time=?''',
        (material_id,amount,employee_id,batch_no,expires))


def count_logs(material_id):
    return db.query_one('SELECT COUNT_BIG(*) AS total FROM dbo.inventory_log WHERE material_id=?',(material_id,))['total']


def list_logs(material_id, page=1, page_size=20):
    return db.query_all('''SELECT l.*,e.employee_name FROM dbo.inventory_log l
        LEFT JOIN dbo.employee e ON e.employee_id=l.employee_id WHERE l.material_id=? ORDER BY l.log_id DESC
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY''',(material_id,(page-1)*page_size,page_size))
