from __future__ import annotations

from flask import Blueprint, abort, render_template, request, url_for

from ..auth import role_required, current_user
from ..services import order_service
from .operation_helpers import payload, success, write_operation

bp = Blueprint("order", __name__, url_prefix="/orders")


@bp.get("")
@role_required("clerk", "manager")
def index():
    status = (request.args.get("status") or "").strip()
    if status not in order_service.ORDER_STATUSES:
        status = ""
    return render_template(
        "order_list.html",
        **order_service.get_orders_page(status or None,request.args.get("page","1")),
        statuses=order_service.ORDER_STATUSES,
        current_status=status,
    )


@bp.get("/<int:order_id>")
@role_required("clerk", "manager")
def detail(order_id: int):
    detail_data = order_service.get_order_detail(order_id)
    if detail_data is None:
        abort(404)
    return render_template("order_detail.html", **detail_data)


def render_order_form(customer=False):
    return render_template('order_form.html', customer=customer, **order_service.get_order_form())


@bp.get('/new')
@role_required('clerk','manager')
def new():
    return render_order_form()


@bp.post('')
@write_operation('clerk','manager','customer')
def create():
    data = payload()
    if not request.is_json:
        names = ('product_id','quantity','temperature_option_id','sweetness_option_id')
        columns = [request.form.getlist(name) for name in names]
        if len({len(column) for column in columns}) != 1:
            from ..services.operation_error import OperationError
            raise OperationError('E1001','商品行格式不完整')
        data['items'] = [dict(zip(names,line)) for line in zip(*columns)]
        for index,line in enumerate(data['items']):
            line['cup_option_id'] = request.form.get('cup_option_id_'+str(index))
            line['addon_option_ids'] = request.form.getlist('addon_option_ids_'+str(index))
    result = order_service.create_order(current_user(), data)
    endpoint = 'customer_order.result' if current_user().role == 'customer' else 'order.detail'
    return success(result, url_for(endpoint,order_id=result['order_id']), 201)


@bp.post('/<int:order_id>/start')
@write_operation('clerk', 'manager')
def start(order_id):
    result = order_service.advance_order(current_user(), order_id, 'start')
    return success(result, url_for('order.detail', order_id=order_id))


@bp.post('/<int:order_id>/complete')
@write_operation('clerk', 'manager')
def complete(order_id):
    result = order_service.advance_order(current_user(), order_id, 'complete')
    return success(result, url_for('order.detail', order_id=order_id))


@bp.post('/<int:order_id>/cancel')
@write_operation('clerk','manager')
def cancel(order_id):
    result = order_service.cancel_order(current_user(),order_id,payload().get('reason'))
    return success(result,url_for('order.detail',order_id=order_id))


@bp.post('/<int:order_id>/remark')
@write_operation('clerk','manager')
def remark(order_id):
    result = order_service.update_order_remark(current_user(),order_id,payload().get('remark'))
    return success(result,url_for('order.detail',order_id=order_id))


@bp.post('/<int:order_id>/items/<int:item_id>/customization')
@write_operation('clerk','manager')
def customization(order_id,item_id):
    result = order_service.update_item_customization(current_user(),order_id,item_id,payload().get('temperature_option_id'))
    return success(result,url_for('order.detail',order_id=order_id))


customer_bp = Blueprint('customer_order',__name__,url_prefix='/my/order')


@customer_bp.get('')
@role_required('customer')
def customer_new():
    return render_order_form(customer=True)


@customer_bp.get('/result/<int:order_id>')
@role_required('customer')
def result(order_id):
    data = order_service.get_customer_result(current_user(),order_id)
    return render_template('customer_order_result.html',**data)
