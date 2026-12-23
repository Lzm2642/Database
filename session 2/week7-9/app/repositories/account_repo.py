from __future__ import annotations

from typing import Any

from .. import db


def get_employee_by_code(employee_code: str) -> dict[str, Any] | None:
    return db.query_one(
        """
        SELECT employee_id, employee_code, employee_name, role, account_status
        FROM dbo.employee
        WHERE employee_code = ?
        """,
        (employee_code,),
    )


def get_member_by_phone(phone: str) -> dict[str, Any] | None:
    return db.query_one(
        """
        SELECT member_id, phone, member_name, points
        FROM dbo.member
        WHERE phone = ?
        """,
        (phone,),
    )
