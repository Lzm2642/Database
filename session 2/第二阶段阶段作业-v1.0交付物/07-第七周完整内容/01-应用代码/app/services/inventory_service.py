from __future__ import annotations

from typing import Any
from decimal import Decimal
from datetime import datetime
import re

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
    can_receive=db.query_one("SELECT HAS_PERMS_BY_NAME('dbo.material_batch','OBJECT','INSERT') AS allowed")['allowed']==1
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
    marker='WEB-RECEIPT:'+batch_no
    with db.transaction() as cur:
        tx.validate_actor(cur,actor)
        inv=tx.lock_inventory(cur,material_id)
        if not inv:raise OperationError('E3001','原料库存不存在',404)
        batches=tx.lock_batches(cur,material_id)
        existing=tx.lock_batch_number(cur,batch_no)
        if existing:
            receipt=tx.one(cur,"""SELECT log_id FROM dbo.inventory_log
                WHERE material_id=? AND batch_id=? AND change_type=N'入库' AND quantity=? AND remark=?""",
                (material_id,existing['batch_id'],amount,marker))
            if existing['material_id']==material_id and existing['in_quantity']==amount and existing['expire_time']==expires and receipt:
                return {'material_id':material_id,'batch_id':existing['batch_id'],'already_received':True}
            raise OperationError('E4001','批次号已存在，不能用于另一笔入库',409)
        if batches and sum(b['remaining_quantity'] for b in batches)!=inv['quantity']:
            raise OperationError('E4001','账面与批次数量不一致，请先核对',409)
        if not batches and inv['quantity']!=0:
            raise OperationError('E4001','现有库存尚未分批，请先完成原有库存分批建账，不能直接混入新批次',409)
        if inv['quantity']+amount>Decimal('99999999.99'):
            raise OperationError('E1001','入库后库存超出允许范围')
        now=tx.now(cur)
        if expires<=now:
            raise OperationError('E1001','保质截止时间必须晚于当前入库时间')
        batch_id=tx.insert_received_batch(cur,material_id,batch_no,amount,now,expires)
        tx.change_stock(cur,material_id,amount)
        tx.log(cur,material_id,batch_id,'入库',amount,actor,remark=marker)
    return {'material_id':material_id,'batch_id':batch_id,'quantity':str(amount),'already_received':False}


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
    with db.transaction() as cur:
        tx.validate_actor(cur, actor)
        inv = tx.lock_inventory(cur, material_id)
        if not inv:
            raise OperationError('E3001', '原料库存不存在', 404)
        batches = tx.lock_batches(cur, material_id)
        before = inv['quantity']
        if not 0 <= before + delta <= Decimal('99999999.99'):
            raise OperationError('E4001', '调整后库存超出允许范围', 409)
        if batches:
            if sum(b['remaining_quantity'] for b in batches) != before:
                raise OperationError('E4001', '库存与批次数量不一致，请先核对', 409)
            batch = next((b for b in batches if b['batch_id'] == batch_id), None)
            if not batch:
                raise OperationError('E1001', '请指定属于该原料的批次')
            if batch['status'] == '已报损' or not 0 <= batch['remaining_quantity'] + delta <= batch['in_quantity']:
                raise OperationError('E4001', '批次已报损或调整量超过批次允许范围', 409)
            tx.change_batch(cur, batch, delta)
        elif batch_id is not None:
            raise OperationError('E1001', '该原料没有指定批次')
        tx.change_stock(cur,material_id,delta)
        tx.log(cur,material_id,batch_id,'盘点调整',delta,actor,remark=reason)
    return {'material_id':material_id,'before':str(before),'after':str(before+delta),'delta':str(delta)}
