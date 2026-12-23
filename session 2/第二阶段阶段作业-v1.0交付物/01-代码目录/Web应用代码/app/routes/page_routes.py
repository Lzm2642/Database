from __future__ import annotations

from flask import Blueprint, render_template

from .. import db
from ..auth import current_user, login_required, role_required
from ..services import order_service

bp = Blueprint("page", __name__)


@bp.get("/")
@login_required
def index():
    try:
        db_ok = db.ping()
    except Exception:
        db_ok = False
    return render_template("index.html", user=current_user(), db_ok=db_ok)


@bp.get("/my/orders")
@role_required("customer")
def my_orders():
    """顾客本人订单历史（第 3 棒）：只返回会话 member_id 名下的订单。"""
    orders = order_service.list_customer_orders(current_user())
    return render_template("customer_orders.html", orders=orders)
