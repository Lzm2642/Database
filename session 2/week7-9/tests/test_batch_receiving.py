from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from datetime import timedelta
import uuid
import pytest
from app import db
from app.config import Config
from app.repositories import transaction_repo as tx
from app.repositories import inventory_repo
from app.services import inventory_service as service
from app.services.operation_error import OperationError


def receipt(**changes):
    now=db.query_one('SELECT GETDATE() AS now')['now']
    data={'batch_no':'RCV-'+uuid.uuid4().hex[:12],'quantity':'12.50',
          'expire_time':(now+timedelta(days=2)).strftime('%Y-%m-%dT%H:%M')}
    return {**data,**changes}


def test_restricted_web_receipt_and_duplicate(stock,client,login,csrf,monkeypatch):
    mid=stock['tea'];data=receipt()
    with monkeypatch.context() as context:
        context.setattr(Config,'DB_EXECUTION_USER','app_user')
        login('E003')
        response=client.post(f'/inventory/{mid}/batches',json=data,headers=csrf())
        assert response.status_code==201,response.get_json()
        batch_id=response.get_json()['data']['batch_id']
        stored=db.query_one('SELECT * FROM dbo.material_batch WHERE batch_id=?',(batch_id,))
        assert stored['in_quantity']==stored['remaining_quantity']==12.5
        assert stored['status']=='在库' and stored['opened_time'] is None
        assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(mid,))['quantity']==32.5
        before=db.query_one('SELECT COUNT(*) AS n FROM dbo.inventory_log WHERE material_id=?',(mid,))['n']
        response=client.post(f'/inventory/{mid}/batches',json=data,headers=csrf())
        assert response.status_code==200 and response.get_json()['data']['already_received']
        assert db.query_one('SELECT COUNT(*) AS n FROM dbo.inventory_log WHERE material_id=?',(mid,))['n']==before
        assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(mid,))['quantity']==32.5
        page=client.get(f'/inventory/{mid}').get_data(as_text=True)
        assert '新批次入库' in page and '<details>' not in page
        assert page.index('账面与批次记录')<page.index('id="inventory-logs"')


@pytest.mark.parametrize('username',['E002','13800000001'])
def test_receipt_role_denied(stock,client,login,csrf,username,snapshot):
    login(username);before=snapshot()
    assert client.post(f"/inventory/{stock['tea']}/batches",json=receipt(),headers=csrf()).status_code==403
    assert snapshot()==before


def test_receipt_login_csrf_form_and_missing(stock,client,login,csrf):
    path=f"/inventory/{stock['tea']}/batches"
    assert client.post(path,json={}).status_code==401
    login('E003')
    assert client.post(path,json=receipt()).status_code==403
    assert client.post('/inventory/2147483647/batches',json=receipt(),headers=csrf()).status_code==404
    assert client.post(path,data={**receipt(),'csrf_token':csrf()['X-CSRF-Token']}).status_code==303


@pytest.mark.parametrize('changes',[
    {'quantity':0},{'quantity':-1},{'quantity':True},{'quantity':'1.001'},
    {'expire_time':'2020-01-01T00:00'},{'expire_time':'2026-02-30T10:00'},
    {'expire_time':'2027-01-01T00:00+08:00'}, {'batch_no':'无效编号'}, {'batch_no':'x'*31},
])
def test_bad_receipt_rolls_back(stock,actors,snapshot,changes):
    before=snapshot()
    with pytest.raises(OperationError):service.receive_batch(actors['stockkeeper'],stock['tea'],receipt(**changes))
    assert snapshot()==before


def test_unbatched_balance_requires_reconciliation(stock,actors,snapshot):
    before=snapshot()
    with pytest.raises(OperationError) as error:
        service.receive_batch(actors['stockkeeper'],stock['plain'],receipt())
    assert error.value.status==409 and snapshot()==before
    db.execute('UPDATE dbo.inventory SET quantity=0 WHERE material_id=?',(stock['plain'],))
    service.receive_batch(actors['stockkeeper'],stock['plain'],receipt())
    assert service.get_inventory_detail(stock['plain'])['item']['available_quantity']==12.5


def test_batch_conflict_and_transaction_failure(stock,actors,snapshot,monkeypatch):
    data=receipt();mid=stock['tea'];actor=actors['stockkeeper']
    service.receive_batch(actor,mid,data)
    before=snapshot()
    with pytest.raises(OperationError):service.receive_batch(actor,mid,{**data,'quantity':1})
    assert snapshot()==before
    receive=inventory_repo.receive_batch
    def fail(*args,**kwargs):
        receive(*args,**kwargs)
        raise OperationError('E5003','数据库入库后调用链故障',500)
    monkeypatch.setattr(inventory_repo,'receive_batch',fail)
    with pytest.raises(OperationError):service.receive_batch(actor,mid,receipt())
    assert snapshot()==before


def test_simultaneous_duplicate_receipt_adds_stock_once(stock,actors):
    data=receipt();barrier=Barrier(2)
    def submit(_):
        barrier.wait(timeout=10)
        return service.receive_batch(actors['stockkeeper'],stock['tea'],data)
    with ThreadPoolExecutor(max_workers=2) as pool:results=list(pool.map(submit,range(2)))
    assert sorted(r['already_received'] for r in results)==[False,True]
    assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(stock['tea'],))['quantity']==32.5


def test_log_pages_are_complete_and_bounded(stock,actors,client,login):
    mid=stock['plain']
    with db.transaction() as cur:
        for i in range(45):tx.log(cur,mid,None,'盘点调整',1,actors['stockkeeper'],remark='分页测试'+str(i))
    pages=[service.get_inventory_detail(mid,p) for p in (1,2,3,999)]
    assert [len(p['logs']) for p in pages]==[20,20,5,5]
    ids=[r['log_id'] for p in pages[:3] for r in p['logs']]
    assert len(set(ids))==45 and ids==sorted(ids,reverse=True)
    assert pages[-1]['pagination']=={'page':3,'pages':3,'total':45,'page_size':20}
    login('E003')
    page=client.get(f'/inventory/{mid}?page=2').get_data(as_text=True)
    assert '上一页' in page and '下一页' in page and '每页 20 条' in page
    for value in ('0','-1','abc'):
        assert client.get(f'/inventory/{mid}?page={value}').status_code==400
