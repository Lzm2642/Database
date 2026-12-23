from __future__ import annotations

from decimal import Decimal
from typing import Any

from .. import db

_PRODUCT_SELECT = """
SELECT p.product_id, p.product_code, p.product_name, p.category_id,
       c.category_name, p.price, p.status, p.description
FROM dbo.product p
JOIN dbo.category c ON c.category_id = p.category_id
"""


def list_products(
    category_id: int | None = None,
    status: str | None = None,
    keyword: str | None = None,
) -> list[dict[str, Any]]:
    where: list[str] = []
    params: list[Any] = []

    if category_id is not None:
        where.append("p.category_id = ?")
        params.append(category_id)
    if status:
        where.append("p.status = ?")
        params.append(status)
    if keyword:
        like = f"%{keyword}%"
        where.append("(p.product_code LIKE ? OR p.product_name LIKE ? OR p.description LIKE ?)")
        params.extend([like, like, like])

    sql = _PRODUCT_SELECT
    if where:
        sql += " WHERE " + " AND ".join(where)
    sql += " ORDER BY p.product_code"
    return db.query_all(sql, params)


def get_product(product_id: int) -> dict[str, Any] | None:
    return db.query_one(_PRODUCT_SELECT + " WHERE p.product_id = ?", (product_id,))


def list_categories() -> list[dict[str, Any]]:
    return db.query_all(
        "SELECT category_id, category_name FROM dbo.category ORDER BY category_id"
    )


def category_exists(category_id: int) -> bool:
    row = db.query_one(
        "SELECT 1 AS found FROM dbo.category WHERE category_id = ?",
        (category_id,),
    )
    return row is not None


def code_exists(product_code: str, exclude_product_id: int = 0) -> bool:
    row = db.query_one(
        "SELECT 1 AS found FROM dbo.product WHERE product_code = ? AND product_id <> ?",
        (product_code, exclude_product_id),
    )
    return row is not None


def create_product(
    product_code: str,
    product_name: str,
    category_id: int,
    price: Decimal,
    status: str,
    description: str,
) -> int:
    with db.transaction() as cursor:
        cursor.execute(
            """
            INSERT INTO dbo.product
                (product_code, product_name, category_id, price, status, description)
            OUTPUT INSERTED.product_id
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (product_code, product_name, category_id, price, status, description),
        )
        row = cursor.fetchone()
        return int(row[0])


def update_product(
    product_id: int,
    product_name: str,
    category_id: int,
    price: Decimal,
    status: str,
    description: str,
) -> bool:
    with db.transaction() as cursor:
        cursor.execute(
            """
            UPDATE dbo.product
            SET product_name = ?, category_id = ?, price = ?, status = ?, description = ?
            WHERE product_id = ?
            """,
            (product_name, category_id, price, status, description, product_id),
        )
        return cursor.rowcount > 0


def set_status(product_id: int, status: str) -> bool:
    with db.transaction() as cursor:
        cursor.execute(
            "UPDATE dbo.product SET status = ? WHERE product_id = ?",
            (status, product_id),
        )
        return cursor.rowcount > 0


def list_spec_prices(product_id: int) -> list[dict[str, Any]]:
    return db.query_all(
        """
        SELECT s.spec_name, o.option_name, o.price_adjust AS option_adjust,
               psp.price_adjust AS spec_adjust
        FROM dbo.[option] o
        JOIN dbo.spec s ON s.spec_id = o.spec_id
        LEFT JOIN dbo.product_spec_price psp ON psp.option_id=o.option_id AND psp.product_id=?
        ORDER BY s.spec_id, o.option_id
        """,
        (product_id,),
    )


def list_recipe(product_id: int) -> list[dict[str, Any]]:
    return db.query_all(
        """
        SELECT m.material_code, m.material_name, m.unit, r.quantity
        FROM dbo.recipe r
        JOIN dbo.material m ON m.material_id = r.material_id
        WHERE r.product_id = ?
        ORDER BY m.material_code
        """,
        (product_id,),
    )
