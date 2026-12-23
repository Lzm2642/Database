from pathlib import Path
import pytest
import pyodbc
from app import db
from app.services import inventory_service

STAGE=Path(__file__).resolve().parents[1]
SQL=(STAGE/'sql/addon_batch_registration.sql').read_text(encoding='utf-8-sig')


def run(sql=SQL):
    conn=db.connect()
    try:
        conn.autocommit=True
        conn.cursor().execute(sql)
    finally:conn.close()


@pytest.fixture()
def teaching_stock():
    original=db.query_all("SELECT i.* FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id WHERE m.material_code IN ('M019','M020','M021','M022')")
    last_log=db.query_one('SELECT MAX(log_id) AS n FROM dbo.inventory_log')['n']
    last_batch=db.query_one('SELECT MAX(batch_id) AS n FROM dbo.material_batch')['n']
    try:
        run((STAGE/'sql/addon_demo_stock.sql').read_text(encoding='utf-8-sig'))
        yield
    finally:
        with db.transaction() as cur:
            cur.execute('DELETE FROM dbo.inventory_log WHERE log_id>?',(last_log,))
            cur.execute('DELETE FROM dbo.material_batch WHERE batch_id>?',(last_batch,))
            for r in original:
                cur.execute('UPDATE dbo.inventory SET quantity=?,safety_stock=?,storage_location=? WHERE material_id=?',(r['quantity'],r['safety_stock'],r['storage_location'],r['material_id']))


def test_registration_preserves_stock_logs_and_does_not_refill(teaching_stock,actors,snapshot):
    before=db.query_all('SELECT material_id,quantity,safety_stock FROM dbo.inventory ORDER BY material_id')
    logs=db.query_all('SELECT * FROM dbo.inventory_log ORDER BY log_id')
    run()
    assert db.query_all('SELECT material_id,quantity,safety_stock FROM dbo.inventory ORDER BY material_id')==before
    assert db.query_all('SELECT * FROM dbo.inventory_log ORDER BY log_id')==logs
    batches=db.query_all("SELECT * FROM dbo.material_batch WHERE batch_no LIKE 'DEMO-SPLIT-20261102-%' ORDER BY batch_id")
    assert len(batches)==2
    for b in batches:
        item=inventory_service.get_inventory_detail(b['material_id'])['item']
        assert item['quantity']==item['available_quantity']==b['remaining_quantity']==900
        assert item['storage_location']=='冷藏柜C'
        assert (b['expire_time']-b['in_time']).days==7
    b=batches[0]
    inventory_service.adjust_inventory(actors['stockkeeper'],b['material_id'],{'batch_id':b['batch_id'],'delta':-30,'reason':'验证重跑不补货'})
    state=snapshot();run();assert snapshot()==state
    assert db.query_all("SELECT expire_time FROM dbo.material_batch WHERE batch_no LIKE 'DEMO-SPLIT-20261102-%' ORDER BY batch_id")==[{'expire_time':b['expire_time']} for b in batches]


def test_registration_conflict_rolls_back_both_materials(teaching_stock,snapshot):
    db.execute("UPDATE i SET quantity=870 FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id WHERE m.material_code='M022'")
    before=snapshot()
    with pytest.raises(pyodbc.Error):run()
    assert snapshot()==before
    assert not db.query_all("SELECT batch_id FROM dbo.material_batch WHERE batch_no LIKE 'DEMO-SPLIT-20261102-%'")
