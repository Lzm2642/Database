"""补货事务真实数据库测试：七表逐字段快照、真实提交、注错和并发重复。"""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
import os
import re
import uuid

import pyodbc
import pytest

from app import db
from app.config import Config
from app.services import inventory_service as service

pytestmark = pytest.mark.skipif(os.environ.get('W12_VERIFY_RESTOCK') != '1',
                                reason='通过第12周一次性库验证入口安装对象后运行')
TABLES = ('inventory','material_batch','inventory_log','restock_request',
          'restock_record','inventory_audit','material')


def capture():
    # 真正逐字段比对，不用校验和代替回滚验证。
    return {t: db.query_all('SELECT * FROM dbo.['+t+'] ORDER BY 1') for t in TABLES}


@pytest.fixture()
def restock_request(stock, actors):
    with db.transaction() as cur:
        cur.execute('''INSERT dbo.restock_request(material_id,quantity,applicant_id,
                       reviewer_id,status,review_time) OUTPUT INSERTED.request_id
                       VALUES(?,12.50,?,?,N'已通过',GETDATE())''',
                    (stock['tea'],actors['stockkeeper'].employee_id,actors['manager'].employee_id))
        rid=cur.fetchone()[0]
    yield rid
    with db.transaction() as cur:
        cur.execute('DELETE dbo.restock_record WHERE request_id=?',(rid,))
        cur.execute('DELETE dbo.restock_request WHERE request_id=?',(rid,))


def params(restock_request, actors):
    return dict(request_id=restock_request,quantity='12.50',operator_id=actors['stockkeeper'].employee_id,
                batch_no='W12-'+uuid.uuid4().hex[:14],
                expire_time=db.query_one('SELECT DATEADD(day,30,GETDATE()) AS t')['t'],
                simulate_failure=False)


def call(data):
    with db.transaction() as cur:
        cur.execute('''EXEC dbo.sp_restock_receive @request_id=?,@quantity=?,@operator_id=?,
            @batch_no=?,@expire_time=?,@simulate_failure=?''',tuple(data.values()))
        columns=[d[0] for d in cur.description]
        return dict(zip(columns,cur.fetchone()))


def error_number(exc):
    return set(re.findall(r'\((\d+)\)',' '.join(map(str,exc.value.args))))


def test_committed_once_audit_and_repeat(stock,actors,restock_request):
    data=params(restock_request,actors)
    result=call(data)
    # 每次 db.query 都另开连接，证明已经真实提交而非只在外层测试事务中可见。
    assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(stock['tea'],))['quantity']==32.50
    record=db.query_one('SELECT * FROM dbo.restock_record WHERE request_id=?',(restock_request,))
    batch=db.query_one('SELECT * FROM dbo.material_batch WHERE batch_id=?',(result['batch_id'],))
    document=db.query_one('SELECT * FROM dbo.restock_request WHERE request_id=?',(restock_request,))
    assert record['batch_id']==batch['batch_id'] and record['in_time']==document['received_time']==batch['in_time']
    assert document['status']=='已入库' and record['quantity']==batch['in_quantity']==12.5
    audit=db.query_one('SELECT TOP(1) * FROM dbo.inventory_audit WHERE material_id=? ORDER BY audit_id DESC',(stock['tea'],))
    assert (audit['quantity_before'],audit['quantity_after'],audit['delta'])==(20,32.5,12.5)
    assert audit['employee_id']==actors['stockkeeper'].employee_id and audit['source']=='sp_restock_receive'
    before=capture()
    with pytest.raises(pyodbc.Error) as exc:call(data)
    assert '54006' in error_number(exc) and capture()==before


def test_partial_write_failure_restores_all_seven_tables(stock,actors,restock_request):
    before=capture()
    data=params(restock_request,actors);data['simulate_failure']=True
    with pytest.raises(pyodbc.Error) as exc:call(data)
    assert '54007' in error_number(exc)
    assert capture()==before
    # 失败后同一单可正常重试，证明单据和批次没有被半写入占用。
    data['simulate_failure']=False
    call(data)


@pytest.mark.parametrize('field,value,number',[
    ('request_id',2147483647,'54005'),('quantity',0,'54006'),
    ('quantity',-1,'54006'),('quantity','1.00','54006'),
    ('operator_id',2147483647,'54005'),('operator_id',2,'54005'),
    ('batch_no','bad batch','54006'),('batch_no','x'*31,'54006'),
    ('expire_time','2020-01-01','54006'),
])
def test_invalid_inputs_restore_all_tables(stock,actors,restock_request,field,value,number):
    data=params(restock_request,actors);data[field]=value
    before=capture()
    with pytest.raises(pyodbc.Error) as exc:call(data)
    assert number in error_number(exc) and capture()==before


def test_unapproved_request_rejected(stock,actors,restock_request):
    db.execute("UPDATE dbo.restock_request SET status=N'待审核' WHERE request_id=?",(restock_request,))
    before=capture()
    with pytest.raises(pyodbc.Error) as exc:call(params(restock_request,actors))
    assert '54005' in error_number(exc) and capture()==before


def test_concurrent_receipt_rejects_second(stock,actors,restock_request):
    data=params(restock_request,actors);barrier=Barrier(2)
    def submit(_):
        barrier.wait(timeout=10)
        try:
            call(data)
            return 'ok'
        except pyodbc.Error as exc:
            if '(54006)' in str(exc):return 'duplicate'
            raise
    with ThreadPoolExecutor(max_workers=2) as pool:
        assert sorted(pool.map(submit,range(2)))==['duplicate','ok']
    assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(stock['tea'],))['quantity']==32.5
    assert db.query_one('SELECT COUNT(*) AS n FROM dbo.restock_record WHERE request_id=?',(restock_request,))['n']==1


def test_restricted_web_request_receipt(stock,actors,restock_request,client,login,csrf,monkeypatch):
    data=params(restock_request,actors)
    payload={'request_id':restock_request,'quantity':'12.50','batch_no':data['batch_no'],
             'expire_time':data['expire_time'].strftime('%Y-%m-%dT%H:%M')}
    monkeypatch.setattr(Config,'DB_EXECUTION_USER','app_user')
    login('E003')
    response=client.post(f"/inventory/{stock['tea']}/batches",json=payload,headers=csrf())
    assert response.status_code==201,response.get_json()
    assert response.get_json()['data']['request_id']==restock_request
    # SQL过程通过所有权链写单据；未向 app_user 增加单据表直接写权限。
    assert db.query_one("SELECT HAS_PERMS_BY_NAME('dbo.restock_request','OBJECT','UPDATE') AS p")['p']==0
    assert client.post(f"/inventory/{stock['tea']}/batches",json=payload,headers=csrf()).status_code==409


def test_web_cannot_receive_request_for_other_material(stock,actors,restock_request):
    data=params(restock_request,actors)
    before=capture()
    from app.services.operation_error import OperationError
    with pytest.raises(OperationError):
        service.receive_batch(actors['stockkeeper'],stock['cheese'],{
            'request_id':restock_request,'quantity':'12.50','batch_no':data['batch_no'],
            'expire_time':data['expire_time'].strftime('%Y-%m-%dT%H:%M')})
    assert capture()==before


def test_existing_record_blocks_legacy_approved_request(stock,actors,restock_request):
    db.execute('''INSERT dbo.restock_record(request_id,material_id,quantity,operator_id)
                  VALUES(?,?,12.50,?)''',
               (restock_request,stock['tea'],actors['stockkeeper'].employee_id))
    before=capture()
    with pytest.raises(pyodbc.Error) as exc:call(params(restock_request,actors))
    assert '54006' in error_number(exc) and capture()==before


@pytest.mark.parametrize('kind',['batch_conflict','batch_mismatch','overflow'])
def test_inventory_and_batch_guards(stock,actors,restock_request,kind):
    data=params(restock_request,actors)
    if kind=='batch_conflict':
        data['batch_no']=stock['batches'][0]['batch_no']
    elif kind=='batch_mismatch':
        db.execute('UPDATE dbo.material_batch SET remaining_quantity=remaining_quantity-1 WHERE batch_id=?',
                   (stock['batches'][0]['batch_id'],))
    else:
        data['quantity']='99999999.99'
        db.execute('UPDATE dbo.restock_request SET quantity=? WHERE request_id=?',
                   (data['quantity'],restock_request))
    before=capture()
    with pytest.raises(pyodbc.Error) as exc:call(data)
    assert '54006' in error_number(exc) and capture()==before


def test_outer_transaction_keeps_final_commit_control(stock,actors,restock_request):
    before=capture()
    data=params(restock_request,actors)
    with pytest.raises(RuntimeError,match='调用方回滚'):
        with db.transaction() as cur:
            cur.execute('''EXEC dbo.sp_restock_receive @request_id=?,@quantity=?,@operator_id=?,
                @batch_no=?,@expire_time=?,@simulate_failure=?''',tuple(data.values()))
            cur.fetchall()
            raise RuntimeError('调用方回滚')
    assert capture()==before
