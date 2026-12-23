from pathlib import Path
import pyodbc
import pytest
from app import db
from app.services.inventory_service import list_inventory

SQL=(Path(__file__).resolve().parents[1]/'sql/fresh_demo_stock.sql').read_text(encoding='utf-8-sig')
CODES=('M007','M008','M009','M013','M016')

def seed():
    conn=db.connect()
    try:
        conn.autocommit=True
        conn.cursor().execute(SQL)
    finally:conn.close()

@pytest.fixture()
def original_stock():
    rows=db.query_all("SELECT m.material_id,m.shelf_life_days,i.quantity FROM dbo.material m JOIN dbo.inventory i ON i.material_id=m.material_id WHERE m.material_code IN ('M007','M008','M009','M013','M016')")
    old_batches=db.query_all('SELECT * FROM dbo.material_batch ORDER BY batch_id')
    try:yield old_batches
    finally:
        with db.transaction() as cur:
            cur.execute("DELETE FROM dbo.inventory_log WHERE remark LIKE N'DEMO-FRESH-20261102%'")
            cur.execute("DELETE FROM dbo.material_batch WHERE batch_no LIKE 'DEMO-FRESH-20261102-%'")
            for row in rows:
                cur.execute('UPDATE dbo.inventory SET quantity=? WHERE material_id=?',(row['quantity'],row['material_id']))
                cur.execute('UPDATE dbo.material SET shelf_life_days=? WHERE material_id=?',(row['shelf_life_days'],row['material_id']))

def test_new_receipts_preserve_history_and_are_idempotent(original_stock,snapshot):
    before={r['material_code']:r for r in list_inventory()}
    seed()
    after={r['material_code']:r for r in list_inventory()}
    quantities={'M007':1000,'M008':6000,'M009':2000,'M013':1000,'M016':1600}
    for code,q in quantities.items():
        assert after[code]['available_quantity']==before[code]['available_quantity']+q
        assert after[code]['quantity']==before[code]['quantity']+q
    assert db.query_all("SELECT * FROM dbo.material_batch WHERE batch_no NOT LIKE 'DEMO-FRESH-20261102-%' ORDER BY batch_id")==original_stock
    assert db.query_one("SELECT COUNT(*) AS n FROM dbo.inventory_log WHERE remark LIKE N'DEMO-FRESH-20261102%'")['n']==5
    state=snapshot();seed();assert snapshot()==state

def test_missing_shelf_life_rolls_back_whole_receipt(original_stock,snapshot):
    db.execute("UPDATE dbo.material SET shelf_life_days=NULL WHERE material_code='M008'")
    before=snapshot()
    with pytest.raises(pyodbc.Error):seed()
    assert snapshot()==before
