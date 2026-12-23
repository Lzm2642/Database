from decimal import Decimal

import pyodbc
import pytest

from app import db
from app.services import inventory_service as service
from app.services.operation_error import OperationError, database_errors


def test_nonbatch_adjustments_logs_and_actor(stock,actors):
    mid=stock['plain']
    assert service.adjust_inventory(actors['stockkeeper'],mid,{'delta':'2.25','reason':'盘盈'})['after']=='7.25'
    assert service.adjust_inventory(actors['stockkeeper'],mid,{'delta':'-1.25','reason':'盘亏'})['after']=='6.00'
    logs=db.query_all('SELECT * FROM dbo.inventory_log WHERE material_id=? ORDER BY log_id',(mid,))
    assert [l['quantity'] for l in logs]==[Decimal('2.25'),Decimal('-1.25')]
    assert all(l['employee_id']==actors['stockkeeper'].employee_id and l['change_type']=='盘点调整' for l in logs)


def test_batch_adjust_zero_reopen_and_expiry(stock,actors):
    mid=stock['tea'];batch=stock['batches'][0]
    service.adjust_inventory(actors['stockkeeper'],mid,{'delta':-4,'batch_id':batch['batch_id'],'reason':'盘亏'})
    assert db.query_one('SELECT status FROM dbo.material_batch WHERE batch_id=?',(batch['batch_id'],))['status']=='已用完'
    service.adjust_inventory(actors['stockkeeper'],mid,{'delta':2,'batch_id':batch['batch_id'],'reason':'盘盈'})
    stored=db.query_one('SELECT * FROM dbo.material_batch WHERE batch_id=?',(batch['batch_id'],))
    assert stored['status']=='在库' and stored['remaining_quantity']==2
    assert stored['expire_time']==batch['expire_time']
    detail=service.get_inventory_detail(mid)
    assert sum(b['remaining_quantity'] for b in detail['batches'])==detail['item']['quantity']==18


@pytest.mark.parametrize('value',[0,'0.001','NaN','Infinity',True,'no','-6','100000000'])
def test_invalid_adjustments_rollback(stock,actors,snapshot,value):
    before=snapshot()
    with pytest.raises(OperationError):service.adjust_inventory(actors['stockkeeper'],stock['plain'],{'delta':value,'reason':'测试'})
    assert snapshot()==before


@pytest.mark.parametrize('kind',['missing_batch','wrong_batch','over_in','reported','empty_reason'])
def test_batch_adjustment_validation(stock,actors,snapshot,kind):
    data={'delta':1,'reason':'盘点','batch_id':stock['batches'][0]['batch_id']}
    if kind=='missing_batch':data.pop('batch_id')
    if kind=='wrong_batch':data['batch_id']=stock['batches'][-1]['batch_id']
    if kind=='over_in':data['delta']=10
    if kind=='reported':db.execute("UPDATE dbo.material_batch SET status=N'已报损' WHERE batch_id=?",(data['batch_id'],))
    if kind=='empty_reason':data['reason']=' '
    before=snapshot()
    with pytest.raises(OperationError):service.adjust_inventory(actors['stockkeeper'],stock['tea'],data)
    assert snapshot()==before


def test_http_adjustment_permissions_and_detail(stock,client,login,csrf):
    login('E003');headers=csrf()
    assert client.get('/inventory/'+str(stock['tea'])).status_code==200
    response=client.post(f"/inventory/{stock['plain']}/adjust",json={'delta':'1.20','reason':'实盘'},headers=headers)
    assert response.status_code==200 and response.get_json()['data']['after']=='6.20'
    login('E002');headers=csrf()
    assert client.post(f"/inventory/{stock['plain']}/adjust",json={'delta':1,'reason':'越权'},headers=headers).status_code==403


@pytest.mark.parametrize('kind',['50001','50003','547','2627'])
def test_real_sql_server_errors_are_rolled_back(stock,actors,snapshot,kind,record_property):
    before=snapshot()
    @database_errors
    def invalid_operation():
        with db.transaction() as cur:
            if kind=='50001':cur.execute('UPDATE dbo.inventory SET quantity=quantity+1 WHERE material_id=?',(stock['tea'],))
            if kind=='50003':cur.execute("INSERT dbo.inventory_log(material_id,change_type,quantity,order_id) VALUES(?,N'恢复',1,1)",(stock['plain'],))
            if kind=='547':cur.execute('UPDATE dbo.inventory SET quantity=-1 WHERE material_id=?',(stock['plain'],))
            if kind=='2627':cur.execute('INSERT dbo.inventory(material_id) VALUES(?)',(stock['plain'],))
    with pytest.raises(OperationError) as error:invalid_operation()
    assert error.value.status==409
    assert error.value.code=='E5002'
    assert kind in str(error.value.__cause__)
    record_property('sql_server_error',str(error.value.__cause__))
    assert snapshot()==before


def test_adjust_log_failure_rolls_back(stock,actors,snapshot,monkeypatch):
    from app.repositories import inventory_repo
    original=inventory_repo.adjust_inventory
    def fail(*args,**kwargs):
        original(*args,**kwargs)
        raise OperationError('E5001','故障注入',503)
    before=snapshot()
    monkeypatch.setattr(inventory_repo,'adjust_inventory',fail)
    with pytest.raises(OperationError):service.adjust_inventory(actors['stockkeeper'],stock['tea'],{'delta':-1,'batch_id':stock['batches'][0]['batch_id'],'reason':'测试'})
    assert snapshot()==before


def test_database_errors_do_not_leak_secrets(stock,client,login,csrf,monkeypatch):
    login('E003');headers=csrf()
    def broken():raise pyodbc.OperationalError('08001','password=secret; SQL raw diagnostic')
    monkeypatch.setattr(db,'connect',broken)
    response=client.post(f"/inventory/{stock['plain']}/adjust",json={'delta':1,'reason':'测试'},headers=headers)
    assert response.status_code==503
    assert 'secret' not in response.get_data(as_text=True)
    monkeypatch.undo()
