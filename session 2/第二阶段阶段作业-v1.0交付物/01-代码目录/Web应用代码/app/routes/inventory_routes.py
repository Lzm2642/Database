from __future__ import annotations

from flask import Blueprint, render_template, url_for, request

from ..auth import role_required, current_user
from ..services import inventory_service
from .operation_helpers import payload, success, write_operation

bp = Blueprint("inventory", __name__, url_prefix="/inventory")


@bp.get("")
@role_required("clerk", "manager", "stockkeeper")
def index():
    return render_template("inventory_list.html", rows=inventory_service.list_inventory())


@bp.get('/<int:material_id>')
@role_required('clerk','manager','stockkeeper')
def detail(material_id):
    return render_template('inventory_detail.html',**inventory_service.get_inventory_detail(material_id,request.args.get('page',1)))


@bp.post('/<int:material_id>/batches')
@write_operation('stockkeeper','manager')
def receive(material_id):
    result=inventory_service.receive_batch(current_user(),material_id,payload())
    return success(result,url_for('inventory.detail',material_id=material_id),201 if not result['already_received'] else 200)


@bp.post('/<int:material_id>/adjust')
@write_operation('stockkeeper','manager')
def adjust(material_id):
    result = inventory_service.adjust_inventory(current_user(),material_id,payload())
    return success(result,url_for('inventory.detail',material_id=material_id))
