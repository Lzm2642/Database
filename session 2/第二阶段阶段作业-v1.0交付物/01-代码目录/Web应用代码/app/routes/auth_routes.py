from __future__ import annotations

from flask import Blueprint, redirect, render_template, request, session, url_for

from ..auth import current_user, is_safe_next
from ..services.auth_service import AuthError, authenticate
from .operation_helpers import check_csrf, csrf_token

bp = Blueprint("auth", __name__)


@bp.route("/login", methods=["GET", "POST"])
def login():
    if current_user() is not None:
        return redirect(url_for("page.index"))

    error: str | None = None
    username = ""
    next_url = request.values.get("next", "")

    if request.method == "POST":
        # 第 3 棒：登录表单接入 CSRF（跨站请求伪造防护补齐）。
        check_csrf()
        username = (request.form.get("username") or "").strip()
        password = request.form.get("password") or ""
        try:
            user = authenticate(username, password)
        except AuthError as exc:
            error = exc.message
        else:
            session.clear()
            session["user"] = user.to_session()
            csrf_token()  # 登录成功后轮换 CSRF 令牌
            if is_safe_next(next_url):
                return redirect(next_url)
            return redirect(url_for("page.index"))

    return render_template(
        "login.html",
        error=error,
        username=username,
        next_url=next_url if is_safe_next(next_url) else "",
    )


@bp.post("/logout")
def logout():
    # 会话已丢失（如被全局复查清除）时直接放行，正常情况校验 CSRF。
    check_csrf(required=False)
    session.clear()
    return redirect(url_for("auth.login"))
