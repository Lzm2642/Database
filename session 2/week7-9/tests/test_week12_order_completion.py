"""完成入口回归：清单完整性、岗位、历史补扣和真实网页拒绝。"""
import os
import re
import uuid
from decimal import Decimal
import pyodbc
import pytest
from app import db
from app.config import Config
from app.repositories import transaction_repo as tx
from app.services import order_service as service

pytestmark=pytest.mark.skipif(os.environ.get('W12_VERIFY_RESTOCK')!='1',reason='需第12周安装入口')


def state():
    return {t:db.query_all('SELECT * FROM dbo.['+t+'] ORDER BY 1') for t in
            ('orders','order_item','inventory','material_batch','inventory_log','inventory_audit')}


def legacy(stock, customization=None, mixed=False):
    amount=43 if mixed else 18
    with db.transaction() as cur:
        oid=tx.one(cur,"""INSERT dbo.orders(order_no,pickup_no,source,amount,original_amount,
            discount_rate,discount_amount,status,make_start_time) OUTPUT inserted.order_id
            VALUES(?,?,N'到店',?,?,1,0,N'制作中',GETDATE())""",
            ('RV'+uuid.uuid4().hex[:12],'RV'+uuid.uuid4().hex[:8],amount,amount))['order_id']
        cur.execute('INSERT dbo.order_item(order_id,product_id,quantity,unit_price,customization) VALUES(?,?,1,18,?)',
                    oid,stock['plain_product'],customization)
        if mixed:
            cur.execute('INSERT dbo.order_item(order_id,product_id,quantity,unit_price) VALUES(?,?,1,25)',oid,stock['batch_product'])
    return oid


def complete(oid, operator):
    with db.transaction() as cur:
        return tx.complete_order(cur,oid,operator)


def rejected(oid,operator,number):
    before=state()
    with pytest.raises(pyodbc.Error) as exc:complete(oid,operator)
    assert number in re.findall(r'\((\d+)\)',' '.join(map(str,exc.value.args)))
    assert state()==before


@pytest.mark.parametrize('mixed',[False,True])
def test_missing_recipe_rejects_whole_order(stock,actors,mixed):
    oid=legacy(stock,mixed=mixed)
    pid=stock['batch_product'] if mixed else stock['plain_product']
    db.execute('DELETE dbo.recipe WHERE product_id=?',(pid,))
    rejected(oid,actors['clerk'].employee_id,'54004')


@pytest.mark.parametrize('operator',[None,'stockkeeper','customer'])
def test_database_role_guard(stock,actors,operator):
    oid=legacy(stock)
    employee=None if operator is None or operator=='customer' else actors[operator].employee_id
    if operator=='customer':employee=2147483647
    rejected(oid,employee,'54001')


def test_partial_legacy_hold_rejects_without_double_deduction(stock,actors):
    oid=legacy(stock,mixed=True)
    with db.transaction() as cur:
        cur.execute('UPDATE dbo.inventory SET quantity=quantity-1 WHERE material_id=?',stock['plain'])
        tx.log(cur,stock['plain'],None,'预扣',-1,actors['clerk'],oid)
    rejected(oid,actors['clerk'].employee_id,'54004')


@pytest.mark.parametrize('snapshot',['{"v":1,"cup":1,"temperature":2,"sweetness":3}',
                                    '{"v":3,"o":"1.2.3"}'])
def test_unsigned_structured_customization_requires_review(stock,actors,snapshot):
    oid=legacy(stock,snapshot)
    rejected(oid,actors['clerk'].employee_id,'54004')


def test_legacy_large_cup_uses_130_percent(stock,actors):
    db.execute('UPDATE dbo.inventory SET quantity=20 WHERE material_id=?',(stock['plain'],))
    oid=legacy(stock,'大杯·正常冰·全糖')
    complete(oid,actors['clerk'].employee_id)
    assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(stock['plain'],))['quantity']==Decimal('13.50')
    assert db.query_one('SELECT SUM(quantity) AS q FROM dbo.inventory_log WHERE order_id=?',(oid,))['q']==Decimal('-6.50')


def created(stock,actors):
    oid=service.create_order(actors['clerk'],{'items':[{'product_id':stock['batch_product'],'quantity':1}]})['order_id']
    service.advance_order(actors['clerk'],oid,'start')
    return oid


def test_original_signed_holds_survive_recipe_change(stock,actors):
    oid=created(stock,actors)
    db.execute('UPDATE dbo.recipe SET quantity=1 WHERE product_id=?',(stock['batch_product'],))
    before=state()
    service.advance_order(actors['clerk'],oid,'complete')
    after=state()
    for t in ('inventory','material_batch','inventory_log','inventory_audit'):assert after[t]==before[t]


@pytest.mark.parametrize('kind',['one_deleted','all_deleted','quantity_changed'])
def test_damaged_signed_manifest_rejects(stock,actors,kind):
    oid=created(stock,actors)
    if kind=='all_deleted':db.execute('DELETE dbo.inventory_log WHERE order_id=?',(oid,))
    elif kind=='one_deleted':
        db.execute('DELETE dbo.inventory_log WHERE log_id=(SELECT MIN(log_id) FROM dbo.inventory_log WHERE order_id=?)',(oid,))
    else:
        db.execute('UPDATE dbo.inventory_log SET quantity=quantity-1 WHERE log_id=(SELECT MIN(log_id) FROM dbo.inventory_log WHERE order_id=?)',(oid,))
    rejected(oid,actors['clerk'].employee_id,'54004')


def test_web_completion_uses_procedure_and_maps_error(stock,actors,client,login,csrf,monkeypatch):
    oid=created(stock,actors)
    # 原网页直接UPDATE不会检查此清单；新过程必须拒绝且以友好409返回。
    db.execute("UPDATE dbo.inventory_log SET remark=N'已损坏' WHERE order_id=?",(oid,))
    before=state()
    monkeypatch.setattr(Config,'DB_EXECUTION_USER','app_user')
    login('E002')
    response=client.post(f'/orders/{oid}/complete',json={},headers=csrf())
    assert response.status_code==409,response.get_json()
    assert 'E4001' in response.get_data(as_text=True)
    assert '54004' not in response.get_data(as_text=True)
    monkeypatch.setattr(Config,'DB_EXECUTION_USER','')
    assert state()==before


def test_completed_procedure_can_be_rolled_back_by_caller(stock,actors):
    oid=legacy(stock)
    before=state()
    with pytest.raises(RuntimeError,match='调用方失败'):
        with db.transaction() as cur:
            tx.complete_order(cur,oid,actors['clerk'].employee_id)
            raise RuntimeError('调用方失败')
    assert state()==before
