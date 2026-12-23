from __future__ import annotations

from functools import wraps
from typing import Any, Callable, TypeVar
from urllib.parse import urlparse

from flask import abort, g, redirect, request, session, url_for

from .services.auth_service import User

View = TypeVar("View", bound=Callable[..., Any])


def current_user() -> User | None:
    if "current_user" not in g:
        g.current_user = User.from_session(session.get("user"))
    return g.current_user


def session_identity_valid() -> bool:
    """复查会话绑定的数据库身份（第 3 棒）。

    员工须仍在职、角色未变且状态为「正常」；顾客须仍是有效会员。
    数据库暂不可用时返回 True 放行，由具体路由统一报 E5001。
    """
    user = current_user()
    if user is None:
        return True
    try:
        from . import db

        if user.role == "customer":
            if user.member_id is None:
                return False
            return db.query_one(
                "SELECT member_id FROM dbo.member WHERE member_id=?", (user.member_id,)
            ) is not None
        role = {"clerk": "店员", "manager": "店长", "stockkeeper": "库管员"}.get(user.role)
        if role is None or user.employee_id is None:
            return False
        return db.query_one(
            "SELECT employee_id FROM dbo.employee WHERE employee_id=? AND role=? AND account_status=N'正常'",
            (user.employee_id, role),
        ) is not None
    except Exception:
        return True


def is_safe_next(target: str | None) -> bool:
    if not target or "\\" in target:
        return False
    parsed = urlparse(target)
    return (
        parsed.scheme == ""
        and parsed.netloc == ""
        and parsed.path.startswith("/")
        and not parsed.path.startswith("//")
    )


def _login_target() -> str:
    return request.full_path if request.query_string else request.path


def login_required(view: View) -> View:
    @wraps(view)
    def wrapped(*args: Any, **kwargs: Any) -> Any:
        if current_user() is None:
            return redirect(url_for("auth.login", next=_login_target()))
        return view(*args, **kwargs)

    return wrapped  # type: ignore[return-value]


def role_required(*roles: str) -> Callable[[View], View]:
    def decorator(view: View) -> View:
        @wraps(view)
        def wrapped(*args: Any, **kwargs: Any) -> Any:
            user = current_user()
            if user is None:
                return redirect(url_for("auth.login", next=_login_target()))
            if user.role not in roles:
                abort(403)
            return view(*args, **kwargs)

        return wrapped  # type: ignore[return-value]

    return decorator
