"""Independent checks added after comparing the implementation with the handoff contract."""
from datetime import timedelta
import json

import pyodbc
import pytest

from app import db
from app.repositories import transaction_repo as tx
from app.services import order_service
from app.services.operation_error import OperationError, database_errors


@pytest.mark.parametrize('native',['2627','2601','547','50001','50003'])
def test_constraint_errors_follow_shared_error_code(native):
    @database_errors
    def operation():
        raise pyodbc.IntegrityError('23000',f'[SQL Server]constraint error ({native})')
    with pytest.raises(OperationError) as error:operation()
    assert (error.value.code,error.value.status)==('E5002',409)


def test_nonconnection_database_failure_is_not_reported_as_outage():
    @database_errors
    def operation():raise pyodbc.ProgrammingError('42000','[SQL Server]unexpected transaction error (50099)')
    with pytest.raises(OperationError) as error:operation()
    assert (error.value.code,error.value.status)==('E5003',500)


def test_batch_expiry_is_checked_after_all_inventory_locks(stock,actors,snapshot,monkeypatch):
    # Simulate waiting for a later material while the first material's batches expire.
    # Database writes still use real transactions; only the clock/lock-delay signal is controlled.
    now=db.query_one('SELECT GETDATE() AS now')['now']
    db.execute('UPDATE dbo.material_batch SET expire_time=? WHERE material_id=?',(now+timedelta(minutes=1),stock['tea']))
    db.execute('UPDATE dbo.material_batch SET expire_time=? WHERE material_id=?',(now+timedelta(hours=6),stock['cheese']))
    locked_all=False
    original=tx.lock_batches
    def lock_batches(cur,material_id):
        nonlocal locked_all
        batches=original(cur,material_id)
        if material_id==stock['cheese']:locked_all=True
        return batches
    monkeypatch.setattr(tx,'lock_batches',lock_batches)
    monkeypatch.setattr(tx,'now',lambda cur:now+timedelta(minutes=2) if locked_all else now)
    before=snapshot()
    with pytest.raises(OperationError) as error:
        order_service.create_order(actors['clerk'],{'items':[{'product_id':stock['batch_product'],'quantity':1}]})
    assert error.value.code=='E4001'
    assert snapshot()==before


def test_temperature_update_requires_explicit_option(stock,actors,snapshot):
    result=order_service.create_order(actors['clerk'],{'items':[{'product_id':stock['plain_product'],'quantity':1}]})
    item=db.query_one('SELECT order_item_id FROM dbo.order_item WHERE order_id=?',(result['order_id'],))
    before=snapshot()
    with pytest.raises(OperationError) as error:
        order_service.update_item_customization(actors['clerk'],result['order_id'],item['order_item_id'],None)
    assert error.value.code=='E1001'
    assert snapshot()==before


def test_duplicate_delivery_number_has_contract_error_and_no_partial_order(stock,actors,client,login,csrf,snapshot):
    login('E002');headers=csrf()
    data={'items':[{'product_id':stock['plain_product'],'quantity':1}],
          'source':'外卖','platform':'美团','platform_order_no':'W2-AUDIT-DUPLICATE'}
    assert client.post('/orders',json=data,headers=headers).status_code==201
    # Refill the consumed plain ingredient so duplicate detection is the only failure.
    db.execute('UPDATE dbo.inventory SET quantity=5 WHERE material_id=?',(stock['plain'],))
    before=snapshot()
    response=client.post('/orders',json=data,headers=headers)
    assert response.status_code==409
    assert response.get_json()['error']['code']=='E5002'
    assert snapshot()==before


def test_malformed_unicode_is_a_validation_error(stock,client,login,csrf,snapshot):
    login('E002');headers=csrf();before=snapshot()
    raw=json.dumps({'items':[{'product_id':stock['plain_product'],'quantity':1}],'remark':'\ud800'},ensure_ascii=True)
    response=client.post('/orders',data=raw,content_type='application/json',headers=headers)
    assert response.status_code==400
    assert response.get_json()['error']['code']=='E1001'
    assert snapshot()==before


@pytest.mark.parametrize('method,path,username',[
    ('get','/orders/{id}','E002'),('get','/inventory/{id}','E002'),
    ('get','/my/order/result/{id}','13800000001'),
    ('post','/orders/{id}/cancel','E002'),('post','/inventory/{id}/adjust','E003')])
def test_oversized_resource_ids_are_not_server_errors(client,login,csrf,method,path,username):
    login(username);headers=csrf()
    url=path.format(id='9'*50)
    if method=='get':response=client.get(url)
    else:response=client.post(url,json={'reason':'测试','delta':1},headers=headers)
    assert response.status_code==404


def test_test_runner_does_not_require_existing_formal_database(monkeypatch):
    from tools import verify_second_relay
    statements=[]
    class Connection:
        def cursor(self):return self
        def execute(self,sql):statements.append(sql);return self
        def fetchone(self):return [None]
        def close(self):statements.append('closed')
    monkeypatch.setattr(verify_second_relay.pyodbc,'connect',lambda *args,**kwargs:Connection())
    assert verify_second_relay.formal_snapshot('.') is None
    assert statements==["SELECT DB_ID(N'HeyTeaStoreDB')",'closed']
