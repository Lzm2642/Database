from __future__ import annotations

import re
from decimal import Decimal, InvalidOperation
from typing import Any

import pyodbc

from ..repositories import product_repo
from .operation_error import database_errors

PRODUCT_STATUSES = ("在售", "下架")
_CODE_PATTERN = re.compile(r"^[A-Za-z0-9-]{1,20}$")
_MAX_PRICE = Decimal("99999999.99")


class ProductError(Exception):
    pass


@database_errors
def list_products(
    category_id: int | None = None,
    status: str | None = None,
    keyword: str | None = None,
) -> list[dict[str, Any]]:
    return product_repo.list_products(category_id=category_id, status=status, keyword=keyword)


@database_errors
def list_categories() -> list[dict[str, Any]]:
    return product_repo.list_categories()


@database_errors
def get_product_detail(product_id: int) -> dict[str, Any] | None:
    product = product_repo.get_product(product_id)
    if product is None:
        return None
    return {
        "product": product,
        "specs": product_repo.list_spec_prices(product_id),
        "recipe": product_repo.list_recipe(product_id),
    }


@database_errors
def create_from_form(form: Any) -> int:
    data = _parse_form(form, include_code=True)
    if product_repo.code_exists(data["product_code"]):
        raise ProductError("商品编码已存在")
    try:
        return product_repo.create_product(**data)
    except pyodbc.IntegrityError as exc:
        raise ProductError("商品编码已存在或数据不合法") from exc


@database_errors
def update_from_form(product_id: int, form: Any) -> None:
    if product_repo.get_product(product_id) is None:
        raise ProductError("商品不存在")
    data = _parse_form(form, include_code=False)
    try:
        changed = product_repo.update_product(product_id, **data)
    except pyodbc.IntegrityError as exc:
        raise ProductError("数据不合法，请检查分类与价格") from exc
    if not changed:
        raise ProductError("商品不存在")


def change_status(product_id: int, status: str) -> None:
    if status not in PRODUCT_STATUSES:
        raise ProductError("商品状态不合法")
    if not product_repo.set_status(product_id, status):
        raise ProductError("商品不存在")


@database_errors
def toggle_status(product_id: int) -> str:
    product = product_repo.get_product(product_id)
    if product is None:
        raise ProductError("商品不存在")
    new_status = "下架" if product["status"] == "在售" else "在售"
    product_repo.set_status(product_id, new_status)
    return new_status


def _parse_form(form: Any, *, include_code: bool) -> dict[str, Any]:
    data: dict[str, Any] = {}

    if include_code:
        product_code = (form.get("product_code") or "").strip().upper()
        if not product_code:
            raise ProductError("商品编码不能为空")
        if not _CODE_PATTERN.fullmatch(product_code):
            raise ProductError("商品编码只能包含字母、数字和短横线，最长 20 位")
        data["product_code"] = product_code

    product_name = (form.get("product_name") or "").strip()
    if not product_name:
        raise ProductError("商品名称不能为空")
    if len(product_name) > 50:
        raise ProductError("商品名称不能超过 50 个字符")
    data["product_name"] = product_name

    try:
        category_id = int(form.get("category_id") or "")
    except (TypeError, ValueError) as exc:
        raise ProductError("请选择商品分类") from exc
    if not product_repo.category_exists(category_id):
        raise ProductError("商品分类不存在")
    data["category_id"] = category_id

    price_text = (form.get("price") or "").strip()
    try:
        price = Decimal(price_text)
    except (InvalidOperation, ValueError) as exc:
        raise ProductError("价格必须是数字") from exc
    if not price.is_finite():
        raise ProductError("价格必须是有限数字")
    if price <= 0:
        raise ProductError("价格必须大于 0")
    if price > _MAX_PRICE:
        raise ProductError("价格超出允许范围")
    if price.as_tuple().exponent < -2:
        raise ProductError("价格最多保留两位小数")
    data["price"] = price

    status = (form.get("status") or "在售").strip()
    if status not in PRODUCT_STATUSES:
        raise ProductError("商品状态不合法")
    data["status"] = status

    description = (form.get("description") or "").strip()
    if len(description) > 200:
        raise ProductError("商品描述不能超过 200 个字符")
    data["description"] = description

    return data
