from __future__ import annotations

from typing import Any

from .. import db
from . import transaction_repo as tx

_ORDER_SELECT = """
SELECT o.order_id, o.order_no, o.pickup_no, o.member_id,
       m.member_name, m.phone AS member_phone,
       o.source, o.platform, o.platform_order_no, o.delivery_status,
       o.amount, o.original_amount, o.discount_rate, o.discount_amount,
       o.payment_method, o.pay_time, o.status, o.order_time,
       o.status AS production_status,
       CASE WHEN o.status=N'已取消' THEN N'已撤销'
            WHEN o.pay_time IS NOT NULL OR o.status=N'已完成' THEN N'已完成'
            ELSE N'待核验' END AS transaction_status,
       o.make_start_time, o.finish_time, o.pickup_time,
       o.cancel_reason, o.cancel_time, o.refund_amount, o.remark
FROM dbo.orders o
LEFT JOIN dbo.member m ON m.member_id = o.member_id
"""


def list_orders(status: str | None = None, page=None, page_size=20) -> list[dict[str, Any]]:
    sql = _ORDER_SELECT
    params: list[Any] = []
    if status:
        sql += " WHERE o.status = ?"
        params.append(status)
    sql += " ORDER BY o.order_id DESC"
    if page is not None:
        sql += " OFFSET ? ROWS FETCH NEXT ? ROWS ONLY"
        params.extend([(page-1)*page_size,page_size])
    return db.query_all(sql, params)


def count_orders(status=None):
    sql="SELECT COUNT_BIG(*) AS total FROM dbo.orders"
    params=[]
    if status:
        sql+=" WHERE status=?"
        params.append(status)
    return db.query_one(sql,params)["total"]


def list_orders_by_member(member_id: int, cur=None) -> list[dict[str, Any]]:
    """顾客本人订单（第 3 棒）：SQL 层强制 member_id 过滤，不信任前端。"""
    sql = _ORDER_SELECT + " WHERE o.member_id=? ORDER BY o.order_id DESC"
    params = [member_id]
    return tx.rows(cur, sql, params) if cur is not None else db.query_all(sql, params)


def get_order(order_id: int,cur=None,member_id=None) -> dict[str, Any] | None:
    sql=_ORDER_SELECT
    if cur is not None:
        sql=sql.replace('FROM dbo.orders o','FROM dbo.orders o WITH(HOLDLOCK)')
    sql+=' WHERE o.order_id=?'
    params=[order_id]
    if member_id is not None:
        sql+=' AND o.member_id=?';params.append(member_id)
    return tx.one(cur,sql,params) if cur is not None else db.query_one(sql,params)


def list_order_items(order_id: int,cur=None) -> list[dict[str, Any]]:
    query=(lambda sql,params:tx.rows(cur,sql,params)) if cur is not None else db.query_all
    return query(
        """
        SELECT i.order_item_id, i.product_id, p.product_code, p.product_name,
               i.quantity, i.unit_price, i.customization,
               i.quantity * i.unit_price AS line_amount
        FROM dbo.order_item i
        JOIN dbo.product p ON p.product_id = i.product_id
        WHERE i.order_id = ?
        ORDER BY i.order_item_id
        """,
        (order_id,),
    )


def list_options(cur=None):
    sql='SELECT option_id,option_name FROM dbo.[option]'
    return tx.rows(cur,sql) if cur is not None else db.query_all(sql)


def list_logs(order_id,cur=None):
    sql='SELECT * FROM dbo.inventory_log WHERE order_id=? ORDER BY log_id'
    return tx.rows(cur,sql,(order_id,)) if cur is not None else db.query_all(sql,(order_id,))


def list_preferences(cur=None):
    sql='''SELECT o.option_id,o.option_name,o.price_adjust,s.spec_name FROM dbo.[option] o
        JOIN dbo.spec s ON s.spec_id=o.spec_id ORDER BY o.option_id'''
    return tx.rows(cur,sql) if cur is not None else db.query_all(sql)


def list_price_overrides():
    return db.query_all('SELECT product_id,option_id,price_adjust FROM dbo.product_spec_price')


def orderable_products():
    return db.query_all('''SELECT product_id,product_name,price FROM dbo.product p
        WHERE status=N'在售' AND EXISTS(SELECT 1 FROM dbo.recipe r WHERE r.product_id=p.product_id)
        ORDER BY product_code''')
