from __future__ import annotations

from dataclasses import dataclass
from typing import Any

import pyodbc

from ..accounts import get_account, verify_password
from ..repositories.account_repo import get_employee_by_code, get_member_by_phone

ROLE_MAP = {
    "店长": "manager",
    "店员": "clerk",
    "库管员": "stockkeeper",
}

ROLE_LABELS = {
    "manager": "店长",
    "clerk": "店员",
    "stockkeeper": "库管员",
    "customer": "顾客",
}


class AuthError(Exception):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass(frozen=True)
class User:
    username: str
    display_name: str
    role: str
    role_label: str
    employee_id: int | None = None
    member_id: int | None = None

    def to_session(self) -> dict[str, Any]:
        return {
            "username": self.username,
            "display_name": self.display_name,
            "role": self.role,
            "role_label": self.role_label,
            "employee_id": self.employee_id,
            "member_id": self.member_id,
        }

    @classmethod
    def from_session(cls, data: Any) -> User | None:
        if not isinstance(data, dict):
            return None
        username = data.get("username")
        role = data.get("role")
        if not username or not role:
            return None
        return cls(
            username=str(username),
            display_name=str(data.get("display_name", "")),
            role=str(role),
            role_label=str(data.get("role_label", ROLE_LABELS.get(role, role))),
            employee_id=data.get("employee_id"),
            member_id=data.get("member_id"),
        )


def authenticate(username: str, password: str) -> User:
    account = get_account(username)
    if account is None or not verify_password(password, account["password_hash"]):
        raise AuthError("E2001", "账号或密码不正确")

    try:
        if account["kind"] == "employee":
            employee = get_employee_by_code(account["employee_code"])
            if employee is None:
                raise AuthError("E2001", "账号或密码不正确")
            if employee["account_status"] != "正常":
                raise AuthError("E2002", "账号已停用，请联系店长")
            role = ROLE_MAP.get(employee["role"])
            if role is None:
                raise AuthError("E2002", "账号角色未配置")
            return User(
                username=account["username"],
                display_name=employee["employee_name"],
                role=role,
                role_label=ROLE_LABELS[role],
                employee_id=employee["employee_id"],
            )

        member = get_member_by_phone(account["phone"])
        if member is None:
            raise AuthError("E2001", "账号或密码不正确")
        return User(
            username=account["username"],
            display_name=member["member_name"] or account["display_name"],
            role="customer",
            role_label=ROLE_LABELS["customer"],
            member_id=member["member_id"],
        )
    except pyodbc.Error as exc:
        raise AuthError("E5001", "数据库连接失败，请确认 SQL Server 已启动") from exc
