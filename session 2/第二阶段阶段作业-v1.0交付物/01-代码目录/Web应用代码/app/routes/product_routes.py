from __future__ import annotations

from flask import Blueprint, abort, flash, redirect, render_template, request, url_for

from ..auth import login_required, role_required, current_user
from ..services import product_service
from ..services.product_service import ProductError
from .operation_helpers import check_csrf, write_operation
from .operation_helpers import payload, success
from ..services import recipe_service

bp = Blueprint("product", __name__, url_prefix="/products")


@bp.get("")
@login_required
def index():
    category_id = request.args.get("category_id", type=int)
    status = (request.args.get("status") or "").strip()
    keyword = (request.args.get("keyword") or "").strip()
    if status not in product_service.PRODUCT_STATUSES:
        status = ""

    products = product_service.list_products(
        category_id=category_id,
        status=status or None,
        keyword=keyword or None,
    )
    return render_template(
        "product_list.html",
        products=products,
        categories=product_service.list_categories(),
        statuses=product_service.PRODUCT_STATUSES,
        current_category=category_id,
        current_status=status,
        current_keyword=keyword,
    )


@bp.get("/<int:product_id>")
@login_required
def detail(product_id: int):
    detail_data = product_service.get_product_detail(product_id)
    if detail_data is None:
        abort(404)
    return render_template("product_detail.html", **detail_data)


@bp.route("/new", methods=["GET", "POST"])
@role_required("manager")
def new():
    categories = product_service.list_categories()
    if request.method == "POST":
        check_csrf()  # 第 3 棒：商品写操作统一接入 CSRF
        try:
            product_id = product_service.create_from_form(request.form)
        except ProductError as exc:
            return render_template(
                "product_form.html",
                mode="new",
                error=str(exc),
                form=request.form,
                product=None,
                categories=categories,
                statuses=product_service.PRODUCT_STATUSES,
            )
        flash("商品已创建", "success")
        return redirect(url_for("product.detail", product_id=product_id))

    return render_template(
        "product_form.html",
        mode="new",
        error=None,
        form={},
        product=None,
        categories=categories,
        statuses=product_service.PRODUCT_STATUSES,
    )


@bp.route("/<int:product_id>/edit", methods=["GET", "POST"])
@role_required("manager")
def edit(product_id: int):
    detail_data = product_service.get_product_detail(product_id)
    if detail_data is None:
        abort(404)
    product = detail_data["product"]
    categories = product_service.list_categories()
    recipe_editor = recipe_service.editor(product_id)

    if request.method == "POST":
        check_csrf()  # 第 3 棒：商品写操作统一接入 CSRF
        try:
            product_service.update_from_form(product_id, request.form)
        except ProductError as exc:
            return render_template(
                "product_form.html",
                mode="edit",
                **recipe_editor,
                error=str(exc),
                form=request.form,
                product=product,
                categories=categories,
                statuses=product_service.PRODUCT_STATUSES,
            )
        flash("商品已更新", "success")
        return redirect(url_for("product.detail", product_id=product_id))

    return render_template(
        "product_form.html",
        mode="edit",
        **recipe_editor,
        error=None,
        form=product,
        product=product,
        categories=categories,
        statuses=product_service.PRODUCT_STATUSES,
    )


def recipe_payload():
    if request.is_json:return payload()
    from ..services.operation_error import OperationError
    mids=request.form.getlist('material_id')
    amounts=request.form.getlist('quantity')
    if len(mids)!=len(amounts):raise OperationError('E1001','配方行格式不完整')
    return {'version':request.form.get('version'),'items':[{'material_id':m,'quantity':q} for m,q in zip(mids,amounts)]}


@bp.post('/<int:product_id>/recipe/preview')
@write_operation('manager')
def recipe_preview(product_id):
    result=recipe_service.change(current_user(),product_id,recipe_payload())
    return render_template('recipe_review.html',**result)


@bp.post('/<int:product_id>/recipe')
@write_operation('manager')
def recipe_save(product_id):
    result=recipe_service.change(current_user(),product_id,recipe_payload(),save=True)
    return success({'product_id':product_id,'changed':result['changed']},url_for('product.detail',product_id=product_id))


@bp.post("/<int:product_id>/status")
@write_operation("manager")
def change_status(product_id: int):
    try:
        new_status = product_service.toggle_status(product_id)
    except ProductError as exc:
        flash(str(exc), "error")
        return redirect(url_for("product.index"))
    flash("商品已下架" if new_status == "下架" else "商品已上架", "success")
    return redirect(url_for("product.detail", product_id=product_id))
