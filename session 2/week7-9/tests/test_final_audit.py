"""Cross-check interface boundaries, ownership reads and reproducible setup."""
from concurrent.futures import ThreadPoolExecutor
from dataclasses import replace
import json
from pathlib import Path
import subprocess
import sys

import pyodbc
import pytest

from app import db
from app.config import Config
from app.repositories import order_repo
from app.services import order_service
from app.services.customization_rules import decode_snapshot,encode_snapshot
from app.services.operation_error import OperationError


@pytest.mark.parametrize('token',['é','x'*64,'','x'*1000])
def test_invalid_csrf_is_forbidden_instead_of_server_error(stock,client,login,snapshot,token):
    login('E002');before=snapshot()
    response=client.post('/orders',json={'items':[{'product_id':stock['plain_product'],'quantity':1}]},headers={'X-CSRF-Token':token})
    assert response.status_code==403 and snapshot()==before


@pytest.mark.parametrize('path',['/orders','/inventory'])
def test_readonly_domain_pages_report_connection_failure(client,login,monkeypatch,path):
    login('E002')
    def outage():raise pyodbc.OperationalError('08001','sensitive-connection-string')
    monkeypatch.setattr(db,'connect',outage)
    response=client.get(path)
    assert response.status_code==503
    assert 'E5001' in response.get_data(as_text=True)
    assert 'sensitive-connection-string' not in response.get_data(as_text=True)


@pytest.mark.parametrize('role,field,value',[
    ('customer','member_id',True),('customer','member_id',[]),('customer','member_id',10**50),
    ('clerk','employee_id',True),('clerk','employee_id',{}),('clerk','employee_id',10**50)])
def test_invalid_bound_identity_returns_unauthorized(stock,actors,snapshot,role,field,value):
    actor=replace(actors[role],**{field:value});before=snapshot()
    with pytest.raises(OperationError) as error:
        order_service.create_order(actor,{'items':[{'product_id':stock['plain_product'],'quantity':1}]})
    assert error.value.status==401 and snapshot()==before


def test_customer_detail_uses_one_connection(stock,actors,monkeypatch):
    result=order_service.create_order(actors['customer'],{'items':[{'product_id':stock['plain_product'],'quantity':1}]})
    original=db.connect;connections=[]
    def connect():
        connection=original();connections.append(connection);return connection
    monkeypatch.setattr(db,'connect',connect)
    detail=order_service.get_customer_result(actors['customer'],result['order_id'])
    assert detail['order']['member_id']==actors['customer'].member_id
    assert len(connections)==1


def test_customer_owner_cannot_change_during_result_read(stock,actors,monkeypatch,record_property):
    result=order_service.create_order(actors['customer'],{'items':[{'product_id':stock['plain_product'],'quantity':1}]})
    original=order_repo.list_order_items;attempts=[]
    def transfer_owner():
        connection=db.connect()
        try:
            cur=connection.cursor();cur.execute('SET LOCK_TIMEOUT 300')
            try:
                cur.execute('UPDATE dbo.orders SET member_id=2 WHERE order_id=?',(result['order_id'],))
                connection.commit();return 'changed'
            except pyodbc.Error as error:
                connection.rollback();return str(error)
        finally:connection.close()
    def read_items(order_id,cur=None):
        with ThreadPoolExecutor(max_workers=1) as pool:attempts.append(pool.submit(transfer_owner).result(timeout=5))
        return original(order_id,cur=cur)
    monkeypatch.setattr(order_repo,'list_order_items',read_items)
    detail=order_service.get_customer_result(actors['customer'],result['order_id'])
    assert '1222' in attempts[0] and detail['order']['member_id']==actors['customer'].member_id
    assert db.query_one('SELECT member_id FROM dbo.orders WHERE order_id=?',(result['order_id'],))['member_id']==actors['customer'].member_id
    record_property('ownership_read_lock',attempts[0])


@pytest.mark.parametrize('number',['A\x00B','A\x01B','A\x7fB'])
def test_platform_number_control_characters_rejected(stock,actors,snapshot,number):
    before=snapshot()
    with pytest.raises(OperationError) as error:
        order_service.create_order(actors['clerk'],{'items':[{'product_id':stock['plain_product'],'quantity':1}],
            'source':'外卖','platform':'美团','platform_order_no':number})
    assert error.value.code=='E1001' and snapshot()==before


def test_high_option_ids_and_all_addons_fit_existing_snapshot_column():
    values=list(range(2147483647,2147483637,-1))
    raw=encode_snapshot(*values[:3],values[3:])
    assert len(raw.encode('utf-16-le'))//2<=100 and json.loads(raw)['v']==3
    decoded=decode_snapshot(raw)
    assert [decoded[key] for key in ('cup','temperature','sweetness')]+decoded['addons']==values


@pytest.mark.parametrize('cup,addons',[
    (-1,list(range(2147483647,2147483641,-1))),
    (0,[]),(True,[]),(2147483648,[]),(1,[4,4])])
def test_snapshot_encoder_rejects_invalid_ids_before_compaction(cup,addons):
    with pytest.raises(OperationError) as error:encode_snapshot(cup,2,3,addons)
    assert error.value.code=='E1001'


@pytest.mark.parametrize('packed',['0.1.2','zik0zk.1.2','1.2.3.4.4','1.2','1.2.3.BAD','1.2.3.4.5.6.7.8.9.a.b'])
def test_invalid_compact_snapshots_rejected(packed):
    with pytest.raises(ValueError):decode_snapshot(json.dumps({'v':3,'o':packed}))


def test_material_installer_can_repair_partial_setup_and_repeat(stock,tmp_path,record_property):
    stage=Path(__file__).resolve().parents[1]
    with db.transaction() as cur:
        cur.execute("DELETE i FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id WHERE m.material_code='M022'")
        cur.execute("DELETE FROM dbo.material WHERE material_code='M022'")
    additions=[]
    for iteration in range(2):
        output=tmp_path/str(iteration)
        process=subprocess.run([sys.executable,str(stage/'tools/install_customization_materials.py'),
            '--server',Config.DB_SERVER,'--database',Config.DB_NAME,'--output',str(output)],capture_output=True,timeout=60)
        assert process.returncode==0,(process.stdout+process.stderr).decode(errors='replace')
        report=json.loads((output/'summary.json').read_text(encoding='utf-8'))
        assert report['passed'] and report['historical_and_other_tables_unchanged']
        additions.append(report['added_materials'])
    assert additions==[1,0]
    record_property('partial_material_install_added',str(additions))
