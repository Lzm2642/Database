from pathlib import Path

import pyodbc
import pytest

from app import db
from app.services import inventory_service, order_service

MARKER = 'DEMO-ADDON-INITIAL-v1：教学样例入库，非真实采购；未提供效期，不建立批次'
SQL = (Path(__file__).resolve().parents[1]/'sql/addon_demo_stock.sql').read_text(encoding='utf-8-sig')


def seed():
    conn = db.connect()
    try:
        conn.autocommit = True
        conn.cursor().execute(SQL)
    finally:
        conn.close()


@pytest.fixture()
def original_addons():
    rows = db.query_all("""SELECT i.* FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id
        WHERE m.material_code IN ('M019','M020','M021','M022')""")
    assert len(rows) == 4
    try:
        yield rows
    finally:
        with db.transaction() as cur:
            cur.execute('DELETE FROM dbo.inventory_log WHERE remark=?', (MARKER,))
            for row in rows:
                cur.execute('UPDATE dbo.inventory SET quantity=?,safety_stock=? WHERE material_id=?',
                            (row['quantity'],row['safety_stock'],row['material_id']))


@pytest.mark.parametrize('quantity,safety,status', [(0,0,'缺货'),(0,10,'缺货'),(5,0,'未设阈值'),(5,10,'预警'),(10,10,'正常')])
def test_inventory_status_contract(stock, quantity, safety, status):
    db.execute('UPDATE dbo.inventory SET quantity=?,safety_stock=? WHERE material_id=?', (quantity,safety,stock['plain']))
    row = next(r for r in inventory_service.list_inventory() if r['material_id']==stock['plain'])
    assert row['stock_status'] == status
    assert row['available_quantity'] == quantity
    assert row['gap'] == max(0,safety-quantity)


@pytest.mark.parametrize('kind',['expired','future','已用完','已报损'])
def test_list_and_detail_use_only_usable_batches(stock,kind):
    batch=stock['batches'][0]
    assert batch['material_id'] == stock['tea'] and batch['remaining_quantity'] == 4
    if kind == 'expired':
        db.execute('UPDATE dbo.material_batch SET in_time=DATEADD(day,-2,GETDATE()),expire_time=DATEADD(day,-1,GETDATE()) WHERE batch_id=?',(batch['batch_id'],))
    elif kind == 'future':
        db.execute('UPDATE dbo.material_batch SET in_time=DATEADD(day,1,GETDATE()),expire_time=DATEADD(day,2,GETDATE()) WHERE batch_id=?',(batch['batch_id'],))
    else:
        db.execute('UPDATE dbo.material_batch SET status=? WHERE batch_id=?',(kind,batch['batch_id']))
    db.execute('UPDATE dbo.inventory SET safety_stock=18 WHERE material_id=?',(stock['tea'],))
    row=next(r for r in inventory_service.list_inventory() if r['material_id']==stock['tea'])
    detail=inventory_service.get_inventory_detail(stock['tea'])
    assert row['quantity']==20 and row['batch_remaining']==20
    assert row['available_quantity']==detail['item']['available_quantity']==16
    assert row['gap']==2 and row['stock_status']=='预警'
    assert sum(b['available_quantity'] for b in detail['batches'])==16


def test_inventory_distinguishes_no_batches_from_expired_batches(stock, client, login):
    db.execute('UPDATE dbo.material_batch SET in_time=DATEADD(day,-2,GETDATE()),expire_time=DATEADD(day,-1,GETDATE()) WHERE material_id=?', (stock['tea'],))
    rows = {r['material_id']:r for r in inventory_service.list_inventory()}
    assert rows[stock['plain']]['batch_count'] == 0
    assert rows[stock['tea']]['batch_count'] == 2
    assert rows[stock['tea']]['batch_remaining'] == 20
    assert sum(b['available_quantity'] for b in inventory_service.get_inventory_detail(stock['tea'])['batches']) == 0
    login('E002')
    page = client.get('/inventory').get_data(as_text=True)
    assert '当前可用库存' in page and '不含过期' in page
    assert rows[stock['tea']]['available_quantity'] == 0
    assert rows[stock['tea']]['stock_status'] == '缺货'


def test_demo_receipts_enable_addons_and_never_refill_on_rerun(stock, actors, original_addons):
    seed()
    rows = {r['material_code']:r for r in inventory_service.list_inventory()}
    for code in ('M019','M020','M022'):
        assert (rows[code]['quantity'],rows[code]['safety_stock']) == (900,300)
    assert (rows['M021']['quantity'],rows['M021']['safety_stock']) == (30,10)
    ids = db.query_all("SELECT option_id FROM dbo.[option] WHERE option_name IN (N'芋圆',N'芋头泥',N'椰椰雪糕',N'桂花冻')")
    assert len(ids) == 4
    order_service.create_order(actors['clerk'], {'items':[{'product_id':stock['plain_product'],'quantity':1,'addon_option_ids':[r['option_id'] for r in ids]}]})
    before = {r['material_id']:(r['quantity'],r['safety_stock']) for r in inventory_service.list_inventory()}
    seed()
    after = {r['material_id']:(r['quantity'],r['safety_stock']) for r in inventory_service.list_inventory()}
    assert before == after
    assert db.query_one('SELECT COUNT(*) AS n FROM dbo.inventory_log WHERE remark=?', (MARKER,))['n'] == 4
    for code in ('M019','M020','M022'):
        assert after[rows[code]['material_id']] == (870,300)
    assert after[rows['M021']['material_id']] == (29,10)


def test_seed_conflict_rolls_back_all_materials(original_addons, snapshot):
    db.execute('UPDATE dbo.inventory SET safety_stock=1 WHERE material_id=?', (original_addons[0]['material_id'],))
    before = snapshot()
    with pytest.raises(pyodbc.Error):
        seed()
    assert snapshot() == before
