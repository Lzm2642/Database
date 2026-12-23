from __future__ import annotations

from decimal import Decimal
from typing import Any
from collections import defaultdict
import hashlib
import json
import re
import uuid
import pyodbc

from .. import db
from ..repositories import order_repo
from ..repositories import transaction_repo as tx
from .operation_error import OperationError, database_errors, positive_integer, require_role, resource_id, text
from .customization_rules import ADDONS, ALLOWED, CUP_MULTIPLIERS, addon_ids, decode_snapshot, encode_snapshot

ORDER_STATUSES = ("排队中", "制作中", "已完成", "已取消")


@database_errors
def list_orders(status: str | None = None) -> list[dict[str, Any]]:
    if status and status not in ORDER_STATUSES:
        status = None
    return order_repo.list_orders(status=status)


@database_errors
def get_orders_page(status=None, page=1):
    page=positive_integer(page,'页码')
    if status not in ORDER_STATUSES:status=None
    total=order_repo.count_orders(status)
    pages=max(1,(total+19)//20)
    page=min(page,pages)
    return {'orders':order_repo.list_orders(status,page,20),
            'pagination':{'page':page,'pages':pages,'total':total,'page_size':20}}


@database_errors
def get_order_detail(order_id: int) -> dict[str, Any] | None:
    order_id = resource_id(order_id)
    with db.transaction() as cur:
        return _read_order_detail(cur,order_id)


def _read_order_detail(cur,order_id,member_id=None):
    order = order_repo.get_order(order_id,cur=cur,member_id=member_id)
    if order is None:
        return None
    items = order_repo.list_order_items(order_id,cur=cur)
    option_names = {row['option_id']: row['option_name'] for row in order_repo.list_options(cur=cur)}
    for item in items:
        try:
            snapshot = decode_snapshot(item['customization'])
            item['customization_label'] = ' / '.join(option_names[snapshot[key]] for key in ('cup','temperature','sweetness'))
            if snapshot['addons']:
                item['customization_label'] += ' / 加料：' + '、'.join(option_names[option_id] for option_id in snapshot['addons'])
            item['temperature_option_id'] = snapshot['temperature']
        except (ValueError,TypeError,KeyError):
            item['customization_label'] = item['customization'] or '—'
    item_total = sum(
        (item["quantity"] * item["unit_price"] for item in items),
        Decimal("0.00"),
    )
    logs = order_repo.list_logs(order_id,cur=cur)
    temperatures = [o for o in order_repo.list_preferences(cur=cur) if o['spec_name']=='温度']
    ahead = tx.queue_cups(cur,order) if order['status']=='排队中' else None
    can_cancel = (order['status']=='排队中' and order['make_start_time'] is None
                  and order['finish_time'] is None and ahead>3)
    return {"order": order, "items": items, "item_total": item_total, 'logs': logs,
            'temperatures': temperatures, 'queue_cups_ahead':ahead, 'can_cancel_transaction':can_cancel}


@database_errors
def get_order_form():
    options = [o for o in order_repo.list_preferences() if o['spec_name'] in ALLOWED and o['option_name'] in ALLOWED[o['spec_name']]]
    return {
        'products': order_repo.orderable_products(),
        'options': options,
        'price_overrides': order_repo.list_price_overrides(),
    }


def _manifest(order_no, allocations):
    content = sorted((m, b or 0, str(q.quantize(Decimal('.01')))) for m, b, q in allocations)
    return 'W2:' + hashlib.sha256((order_no + json.dumps(content)).encode()).hexdigest()[:40]


def _choice(cur, product_id, option_id, spec_name, default):
    if option_id is None or option_id == '':
        option_id = None
    else:
        option_id = positive_integer(option_id, '选项ID')
    row = tx.option(cur,product_id,spec_name,option_id,default)
    if not row or row['option_name'] not in ALLOWED[spec_name]:
        raise OperationError('E1001', '规格选项不存在或不属于对应维度')
    row['effective_adjust'] = row['override'] if row['override'] is not None else row['price_adjust']
    return row


def _stock_plan(cur, needs):
    allocations = []
    locked = []
    for material_id, need in sorted(needs.items()):
        if need <= 0 or need != need.quantize(Decimal('.01')) or need > Decimal('99999999.99'):
            raise OperationError('E1001', '配方总用量超出库存精度或范围')
        inv = tx.lock_inventory(cur, material_id)
        batches = tx.lock_batches(cur, material_id)
        if not inv or inv['quantity'] < need:
            raise OperationError('E4001', '原料库存不足', 409)
        if batches and sum(b['remaining_quantity'] for b in batches) != inv['quantity']:
            raise OperationError('E4001', '库存与批次数量不一致，请先核对', 409)
        locked.append((material_id,need,batches))
    # Waiting on a later material can outlast an earlier batch's shelf life.
    # Sample the database clock only after every required inventory/batch lock is held.
    now = tx.now(cur)
    for material_id, need, batches in locked:
        if batches:
            remaining = need
            for batch in batches:
                if batch['status'] in ('在库','已开封') and batch['in_time'] <= now < batch['expire_time']:
                    take = min(remaining, batch['remaining_quantity'])
                    if take > 0:
                        allocations.append((material_id, batch, take))
                        remaining -= take
            if remaining:
                raise OperationError('E4001', '有效批次库存不足（过期或未入库批次不可使用）', 409)
        else:
            allocations.append((material_id, None, need))
    return allocations


@database_errors
def create_order(actor, payload):
    require_role(actor, 'clerk', 'manager', 'customer')
    if not isinstance(payload, dict):
        raise OperationError('E1001', '请求格式不正确')
    lines = payload.get('items')
    if not isinstance(lines, list) or not 1 <= len(lines) <= 50 or any(not isinstance(i, dict) for i in lines):
        raise OperationError('E1001', '请选择1至50行商品')
    remark = text(payload.get('remark'), '备注', 100)
    payment = text(payload.get('payment_method', '微信'), '支付方式', 10, True)
    if payment not in ('微信','支付宝','现金'):
        raise OperationError('E1001', '支付方式不正确')
    member_id = actor.member_id if actor.role == 'customer' else payload.get('member_id')
    if actor.role!='customer' and member_id not in (None, ''):
        member_id = positive_integer(member_id, '会员ID')
    elif actor.role!='customer':
        member_id = None
    source = '到店' if actor.role == 'customer' else payload.get('source', '到店')
    platform = platform_no = delivery = None
    if source == '外卖':
        platform = text(payload.get('platform'), '平台', 10, True)
        platform_no = text(payload.get('platform_order_no'), '平台订单号', 40, True)
        if platform not in ('美团', '饿了么') or not platform_no.isascii() or any(ord(c)<32 or ord(c)==127 for c in platform_no):
            raise OperationError('E1001', '平台或平台订单号不正确')
        delivery = '待配送'
    elif source != '到店':
        raise OperationError('E1001', '订单来源不正确')
    needs = defaultdict(Decimal)
    prepared = []
    amount = Decimal('0.00')
    first_category_id = None
    with db.transaction() as cur:
        tx.validate_actor(cur, actor)
        if actor.role=='customer':
            member_id=positive_integer(actor.member_id,'会员ID')
        if member_id and not tx.member_exists(cur,member_id):
            raise OperationError('E1001', '会员不存在')
        # Stable product lock order avoids reversed multi-line carts locking each other.
        normalized = [(positive_integer(i.get('product_id'), '商品ID'), i) for i in lines]
        for product_id, line in sorted(normalized, key=lambda pair: pair[0]):
            count = positive_integer(line.get('quantity'), '数量')
            product = tx.product(cur,product_id)
            recipe = tx.recipe(cur,product_id)
            if not product or product['status'] != '在售' or not recipe:
                raise OperationError('E1001', '商品不存在、已下架或尚无配方')
            if first_category_id is None:
                first_category_id = product['category_id']
            count = positive_integer(line.get('quantity'), '数量')
            product = tx.product(cur,product_id)
            recipe = tx.recipe(cur,product_id)
            if not product or product['status'] != '在售' or not recipe:
                raise OperationError('E1001', '商品不存在、已下架或尚无配方')
            if line.get('customization'):
                raise OperationError('E1001', '请通过规格和加料选项提交定制，不接受自由快照')
            cup = _choice(cur, product_id, line.get('cup_option_id'), '杯型', '中杯')
            temp = _choice(cur, product_id, line.get('temperature_option_id'), '温度', '正常冰')
            sweet = _choice(cur, product_id, line.get('sweetness_option_id'), '甜度', '全糖')
            additions = [_choice(cur,product_id,option_id,'加料',None) for option_id in addon_ids(line.get('addon_option_ids'))]
            snapshot = encode_snapshot(cup['option_id'],temp['option_id'],sweet['option_id'],[o['option_id'] for o in additions])
            unit_price = product['price'] + sum(o['effective_adjust'] for o in [cup,temp,sweet,*additions])
            amount += unit_price * count
            if amount > Decimal('99999999.99'):
                raise OperationError('E1001', '订单金额超出范围')
            prepared.append((product_id, count, unit_price, snapshot))
            for ingredient in recipe:
                needs[ingredient['material_id']] += ingredient['quantity'] * CUP_MULTIPLIERS[cup['option_name']] * count
            for addition in additions:
                code, unit, per_cup = ADDONS[addition['option_name']]
                material = tx.material_by_code(cur,code)
                if not material or material['unit'] != unit:
                    raise OperationError('E4001','加料原料档案缺失或单位不符，请联系库管员核对',409)
                needs[material['material_id']] += per_cup * count
        allocations = _stock_plan(cur, needs)
        # 折扣下沉到数据库：页面只传会员/原价/分类，规则只存在于
        # sp_discount_quote/fn_discount_rate（week10），页面不重复计算。
        quote = tx.discount_quote(cur, member_id, amount, first_category_id)
        if not quote or quote['rate'] is None or quote['discount_amount'] is None:
            raise OperationError('E4001', '折扣计算失败，请稍后重试', 409)
        final_amount = amount - quote['discount_amount']
        order_no = 'W2' + uuid.uuid4().hex[:18].upper()
        pickup = uuid.uuid4().hex[:10].upper() if source == '到店' else None
        order_id = tx.insert_order(cur,(order_no,pickup,member_id,source,platform,platform_no,delivery,
                                        final_amount,payment,remark,amount,quote['rate'],quote['discount_amount']))
        for product_id, count, price, snapshot in prepared:
            tx.insert_item(cur,order_id,product_id,count,price,snapshot)
        marker = _manifest(order_no, [(m, b['batch_id'] if b else None, q) for m,b,q in allocations])
        # All batch writes for one material precede that material's inventory write.
        for material_id, need in sorted(needs.items()):
            for m, batch, take in allocations:
                if m == material_id and batch:
                    tx.change_batch(cur, batch, -take)
            tx.change_stock(cur, material_id, -need)
            for m, batch, take in allocations:
                if m == material_id:
                    tx.log(cur, m, batch['batch_id'] if batch else None, '预扣', -take, actor, order_id, marker)
    return {'order_id': order_id, 'order_no': order_no, 'pickup_no': pickup,
            'amount': str(final_amount), 'status': '排队中',
            'transaction_status':'已完成', 'production_status':'排队中',
            'original_amount': str(amount), 'discount_rate': str(quote['rate']),
            'discount_amount': str(quote['discount_amount'])}


@database_errors
def advance_order(actor, order_id, action):
    """Serialize production with cancellation; database procedure owns completion writes."""
    require_role(actor, 'clerk', 'manager')
    order_id = resource_id(order_id)
    if action not in ('start', 'complete'):
        raise OperationError('E1001', '订单操作不正确')
    target = '制作中' if action == 'start' else '已完成'
    with db.transaction() as cur:
        tx.validate_actor(cur, actor)
        order = tx.lock_order(cur, order_id)
        if not order:
            raise OperationError('E3001', '订单不存在', 404)
        if order['status'] == target:
            if order['make_start_time'] is None or (action == 'complete' and order['finish_time'] is None) or (action == 'start' and order['finish_time'] is not None):
                raise OperationError('E4001', '订单状态与制作时间不一致，请人工核查', 409)
            return {'order_id': order_id, 'status': target, 'already_applied': True}
        if action == 'start':
            if order['status'] != '排队中' or order['make_start_time'] is not None or order['finish_time'] is not None:
                raise OperationError('E4001', '只有尚未开始制作的排队订单可以开始制作', 409)
            tx.start_order(cur, order_id)
        else:
            if order['status'] != '制作中' or order['make_start_time'] is None or order['finish_time'] is not None or order['make_start_time'] > tx.now(cur):
                raise OperationError('E4001', '只有已开始制作且时间记录正常的订单可以完成', 409)
            try:
                tx.complete_order(cur, order_id, actor.employee_id)
            except pyodbc.Error as exc:
                numbers=set(re.findall(r'\((\d+)\)', ' '.join(map(str,exc.args))))
                if numbers & {'54001','54002','54003','54004','52001','52002','52003','52004','52005'}:
                    raise OperationError('E4001','订单明细、金额或耗料记录未通过核验，请核查后重试',409) from exc
                raise
    return {'order_id': order_id, 'status': target, 'already_applied': False}


def _editable(order):
    if not order:
        raise OperationError('E3001', '订单不存在', 404)
    if (order['status'] != '排队中' or order['make_start_time'] is not None
            or order['finish_time'] is not None):
        raise OperationError('E4001', '只有未开始制作的排队订单可以修改或取消', 409)


@database_errors
def cancel_order(actor, order_id, reason):
    require_role(actor, 'clerk','manager')
    order_id = resource_id(order_id)
    reason = text(reason, '取消原因', 50, True)
    with db.transaction() as cur:
        tx.validate_actor(cur, actor)
        order = tx.lock_order(cur, order_id)
        if order and order['status'] == '已取消':
            return {'order_id': order_id, 'status': '已取消', 'already_cancelled': True,
                    'transaction_status':'已撤销','production_status':'已取消'}
        _editable(order)
        ahead = tx.queue_cups(cur,order)
        if ahead <= 3:
            raise OperationError('E4001', '前方超过三杯且尚未开始制作时才可取消', 409)
        holds = tx.lock_hold_logs(cur,order_id)
        allocations = [(h['material_id'],h['batch_id'],-h['quantity']) for h in holds]
        keys = [(m,b) for m,b,q in allocations]
        if (not re.fullmatch(r'W2[0-9A-F]{18}', order['order_no']) or not holds
            or any(h['change_type'] != '预扣' or h['quantity'] >= 0 for h in holds)
            or len(keys) != len(set(keys))
            or any(h['remark'] != _manifest(order['order_no'], allocations) for h in holds)):
            raise OperationError('E4001', '该订单缺少可核对的完整预扣记录，请人工核查', 409)
        by_material = defaultdict(list)
        for m,b,q in allocations:
            by_material[m].append((b,q))
        for material_id, entries in sorted(by_material.items()):
            inv = tx.lock_inventory(cur, material_id)
            batches = tx.lock_batches(cur, material_id)
            batch_map = {b['batch_id']: b for b in batches}
            if not inv or (batches and sum(b['remaining_quantity'] for b in batches) != inv['quantity']):
                raise OperationError('E4001', '库存记录不一致，请人工核查', 409)
            for batch_id, restore in sorted(entries, key=lambda pair: pair[0] or 0):
                if batch_id is None:
                    if batches:
                        raise OperationError('E4001', '批次预扣信息缺失，请人工核查', 409)
                else:
                    batch = batch_map.get(batch_id)
                    if not batch or batch['status'] == '已报损' or batch['remaining_quantity'] + restore > batch['in_quantity']:
                        raise OperationError('E4001', '原批次无法安全恢复，请人工核查', 409)
                    tx.change_batch(cur, batch, restore)
            tx.change_stock(cur, material_id, sum(q for b,q in entries))
            for batch_id, restore in entries:
                tx.log(cur, material_id,batch_id,'恢复',restore,actor,order_id,reason)
        tx.cancel(cur,order_id,reason)
    return {'order_id': order_id, 'status': '已取消', 'already_cancelled': False,
            'transaction_status':'已撤销','production_status':'已取消'}


@database_errors
def update_order_remark(actor, order_id, remark):
    require_role(actor, 'clerk','manager')
    order_id = resource_id(order_id)
    remark = text(remark, '备注', 100)
    with db.transaction() as cur:
        tx.validate_actor(cur, actor)
        _editable(tx.lock_order(cur, order_id))
        tx.update_remark(cur,order_id,remark)
    return {'order_id': order_id, 'remark': remark}


@database_errors
def update_item_customization(actor, order_id, item_id, option_id):
    require_role(actor, 'clerk', 'manager')
    order_id, item_id = resource_id(order_id), resource_id(item_id)
    option_id = positive_integer(option_id,'温度选项ID')
    with db.transaction() as cur:
        tx.validate_actor(cur, actor)
        _editable(tx.lock_order(cur, order_id))
        item = tx.lock_item(cur,order_id,item_id)
        if not item:
            raise OperationError('E3001', '订单明细不存在', 404)
        try:
            snapshot = decode_snapshot(item['customization'])
            _choice(cur,item['product_id'],snapshot['cup'],'杯型','中杯')
            _choice(cur,item['product_id'],snapshot['sweetness'],'甜度','全糖')
            old_temperature = _choice(cur,item['product_id'],snapshot['temperature'],'温度','正常冰')
            for addon in snapshot['addons']:
                _choice(cur,item['product_id'],addon,'加料',None)
        except (ValueError,TypeError):
            raise OperationError('E4001', '旧定制快照无法识别，请人工核查', 409)
        new_temperature = _choice(cur,item['product_id'],option_id,'温度','正常冰')
        if new_temperature['effective_adjust'] != old_temperature['effective_adjust']:
            raise OperationError('E4001','此修改会改变价格，请按取消后重新下单处理',409)
        customization = encode_snapshot(snapshot['cup'],new_temperature['option_id'],snapshot['sweetness'],snapshot['addons'])
        tx.update_customization(cur,order_id,item_id,customization)
    return {'order_item_id': item_id, 'customization': customization}


@database_errors
def get_customer_result(actor, order_id):
    require_role(actor, 'customer')
    order_id = resource_id(order_id)
    with db.transaction() as cur:
        tx.validate_actor(cur, actor)
        # Keep the ownership lock and all detail reads in this same transaction.
        data = _read_order_detail(cur,order_id,member_id=actor.member_id)
        if not data:
            raise OperationError('E3001', '订单不存在', 404)
        return data


@database_errors
def list_customer_orders(actor):
    """顾客本人订单历史（第 3 棒 /my/orders）：SQL 层按会话 member_id 过滤。"""
    require_role(actor, 'customer')
    with db.transaction() as cur:
        tx.validate_actor(cur, actor)
        return order_repo.list_orders_by_member(actor.member_id, cur=cur)
