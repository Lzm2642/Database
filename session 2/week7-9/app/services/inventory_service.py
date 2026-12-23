from __future__ import annotations

from typing import Any
from datetime import datetime
import re
import pyodbc

from ..repositories import inventory_repo
from .. import db
from ..repositories import transaction_repo as tx
from .operation_error import OperationError, database_errors, positive_integer, quantity, require_role, resource_id, text


@database_errors
def list_inventory() -> list[dict[str, Any]]:
    return inventory_repo.list_inventory()


@database_errors
def get_inventory_detail(material_id, page=1):
    material_id = resource_id(material_id)
    item = inventory_repo.get_inventory(material_id)
    if not item:
        raise OperationError('E3001', '原料库存不存在', 404)
    batches = inventory_repo.list_batches(material_id)
    page = positive_integer(page,'页码')
    total = inventory_repo.count_logs(material_id)
    pages = max(1,(total+19)//20)
    page = min(page,pages)
    logs = inventory_repo.list_logs(material_id,page,20)
    can_receive=db.query_one("SELECT HAS_PERMS_BY_NAME('dbo.sp_receive_batch','OBJECT','EXECUTE') AS allowed")['allowed']==1
    return {'item': item, 'batches': batches, 'logs': logs,
            'can_receive':can_receive,
            'pagination':{'page':page,'pages':pages,'total':total,'page_size':20}}


@database_errors
def receive_batch(actor, material_id, payload):
    require_role(actor,'stockkeeper','manager')
    material_id=resource_id(material_id)
    if not isinstance(payload,dict):
        raise OperationError('E1001','请求格式不正确')
    batch_no=text(payload.get('batch_no'),'批次号',30,True)
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._-]{0,29}',batch_no):
        raise OperationError('E1001','批次号须为1至30位字母、数字、点、横线或下划线，且以字母或数字开头')
    amount=quantity(payload.get('quantity'))
    if amount<=0:
        raise OperationError('E1001','入库数量必须大于0')
    expires=payload.get('expire_time')
    try:
        if not isinstance(expires,str) or not re.fullmatch(r'\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2})?',expires):
            raise ValueError()
        expires=datetime.fromisoformat(expires)
        if expires.year<1753:raise ValueError()
    except ValueError:
        raise OperationError('E1001','请填写有效的本地保质截止时间')
    request_id=payload.get('request_id')
    request_id=positive_integer(request_id,'补货单编号') if request_id not in (None,'') else None
    try:
        with db.transaction() as cur:
            tx.validate_actor(cur,actor)
            result=inventory_repo.receive_batch(cur,material_id,amount,actor.employee_id,
                                                batch_no,expires,request_id)
    except pyodbc.Error as exc:
        numbers=set(re.findall(r'\((\d+)\)', ' '.join(map(str,exc.args))))
        if '54005' in numbers:
            raise OperationError('E3001','补货单、原料或操作人员无效，请核对审核状态与所属原料',404) from exc
        if '54006' in numbers:
            raise OperationError('E4001','数量、批次或库存不符合入库条件，补货单不可重复入库',409) from exc
        raise
    return {**result,'quantity':str(result['quantity']),
            'already_received':bool(result['already_received'])}


@database_errors
def adjust_inventory(actor, material_id, payload):
    require_role(actor, 'stockkeeper', 'manager')
    material_id = resource_id(material_id)
    if not isinstance(payload, dict):
        raise OperationError('E1001', '请求格式不正确')
    delta = quantity(payload.get('delta'))
    reason = text(payload.get('reason'), '调整原因', 100, True)
    batch_id = payload.get('batch_id')
    if batch_id not in (None, ''):
        batch_id = positive_integer(batch_id, '批次ID')
    else:
        batch_id = None
    try:
        with db.transaction() as cur:
            tx.validate_actor(cur, actor)
            result = inventory_repo.adjust_inventory(cur, material_id, delta, reason,
                                                     actor.employee_id, batch_id)
    except pyodbc.Error as exc:
        numbers = set(re.findall(r'\((\d+)\)', ' '.join(map(str, exc.args))))
        if '51001' in numbers:
            raise OperationError('E1001', '请核对调整参数及所选批次') from exc
        if '51002' in numbers:
            raise OperationError('E3001', '原料库存不存在', 404) from exc
        if numbers & {'51003', '51005'}:
            raise OperationError('E4001', '批次或库存无法按该数量调整，请核对库存', 409) from exc
        raise
    return {'material_id': result['material_id'], 'before': str(result['quantity_before']),
            'after': str(result['quantity_after']), 'delta': str(result['delta'])}
