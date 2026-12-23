import json
from decimal import Decimal

import pytest

from app import db
from app.services import order_service as service
from app.services.customization_rules import ADDONS
from app.services.operation_error import OperationError


@pytest.fixture()
def catalog_stock(stock):
    inventory=db.query_all('SELECT material_id,quantity FROM dbo.inventory')
    batches=db.query_all('SELECT * FROM dbo.material_batch')
    try:
        with db.transaction() as cur:
            cur.execute('UPDATE dbo.material_batch SET expire_time=DATEADD(day,1,GETDATE())')
            cur.execute("UPDATE i SET quantity=200 FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id WHERE m.material_code IN ('M019','M020','M021','M022')")
        yield {
            'products':{r['product_code']:r['product_id'] for r in db.query_all('SELECT product_id,product_code FROM dbo.product')},
            'options':{r['option_name']:r['option_id'] for r in db.query_all('SELECT option_id,option_name FROM dbo.[option]')},
            'materials':{r['material_code']:r['material_id'] for r in db.query_all('SELECT material_id,material_code FROM dbo.material')},
        }
    finally:
        with db.transaction() as cur:
            for b in batches:
                cur.execute('''UPDATE dbo.material_batch SET remaining_quantity=?,status=?,opened_time=?,expire_time=? WHERE batch_id=?''',
                            (b['remaining_quantity'],b['status'],b['opened_time'],b['expire_time'],b['batch_id']))
            for i in inventory:
                cur.execute('UPDATE dbo.inventory SET quantity=? WHERE material_id=?',(i['quantity'],i['material_id']))


def line(catalog,code='P008',cup='大杯',addons=(),count=1):
    return {'product_id':catalog['products'][code],'quantity':count,'cup_option_id':catalog['options'][cup],
            'addon_option_ids':[catalog['options'][name] for name in addons]}


def quantities(catalog):
    return {code:db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(mid,))['quantity'] for code,mid in catalog['materials'].items()}


@pytest.mark.parametrize('code,expected', [('P001','36.00'),('P002','32.00'),('P005','27.00'),('P008','20.00'),('P009','25.00')])
def test_large_cup_product_override_and_default(catalog_stock,actors,code,expected):
    before=quantities(catalog_stock)
    result=service.create_order(actors['clerk'],{'items':[line(catalog_stock,code)]})
    assert result['amount']==expected
    recipe=db.query_all('SELECT m.material_code,r.quantity FROM dbo.recipe r JOIN dbo.material m ON m.material_id=r.material_id WHERE r.product_id=?',(catalog_stock['products'][code],))
    after=quantities(catalog_stock)
    for ingredient in recipe:
        assert before[ingredient['material_code']]-after[ingredient['material_code']]==ingredient['quantity']*Decimal('1.3')


def test_all_seven_addons_price_stock_and_snapshot(catalog_stock,actors):
    before=quantities(catalog_stock)
    result=service.create_order(actors['customer'],{'amount':'.01','items':[line(catalog_stock,addons=tuple(ADDONS))]})
    assert result['amount']=='44.65'  # 会员 0.95：47 × 0.95
    expected={'M002':Decimal('6.5'),'M007':30,'M016':30,'M019':30,'M020':30,'M021':1,'M022':30,'M017':30}
    after=quantities(catalog_stock)
    for code,amount in expected.items():assert before[code]-after[code]==amount
    detail=service.get_order_detail(result['order_id'])
    snapshot=json.loads(detail['items'][0]['customization'])
    assert snapshot['v']==2 and len(snapshot['addons'])==7
    assert len(detail['items'][0]['customization'])<=100
    assert all(name in detail['items'][0]['customization_label'] for name in ADDONS)


def test_large_base_and_shared_addon_aggregate_before_deduction(catalog_stock,actors):
    before=quantities(catalog_stock)
    result=service.create_order(actors['clerk'],{'items':[line(catalog_stock,'P005',addons=('芝士奶盖',),count=2)]})
    assert result['amount']=='64.00'
    after=quantities(catalog_stock)
    assert before['M001']-after['M001']==Decimal('15.6')
    assert before['M007']-after['M007']==138  # (30*1.3 + extra 30) * 2
    holds=db.query_all("SELECT * FROM dbo.inventory_log WHERE order_id=? AND material_id=? AND change_type=N'预扣'",(result['order_id'],catalog_stock['materials']['M007']))
    assert len(holds)==1 and holds[0]['quantity']==-138


def test_cancel_customized_order_uses_original_holds(catalog_stock,actors,monkeypatch):
    before=quantities(catalog_stock)
    result=service.create_order(actors['clerk'],{'items':[line(catalog_stock,addons=tuple(ADDONS))]})
    monkeypatch.setitem(ADDONS,'芋头泥',('M020','克',Decimal('99')))
    db.execute('UPDATE dbo.product SET price=1 WHERE product_id=?',(catalog_stock['products']['P008'],))
    try:
        service.cancel_order(actors['clerk'],result['order_id'],'规格规则改动后取消')
        service.cancel_order(actors['clerk'],result['order_id'],'重复取消')
        assert quantities(catalog_stock)==before
        logs=db.query_all('SELECT quantity FROM dbo.inventory_log WHERE order_id=?',(result['order_id'],))
        assert len(logs)==16 and sum(r['quantity'] for r in logs)==0
    finally:db.execute('UPDATE dbo.product SET price=18 WHERE product_id=?',(catalog_stock['products']['P008'],))


def test_addon_shortage_rolls_back_everything(catalog_stock,actors,snapshot):
    db.execute('UPDATE dbo.inventory SET quantity=0 WHERE material_id=?',(catalog_stock['materials']['M019'],))
    before=snapshot()
    with pytest.raises(OperationError) as error:service.create_order(actors['clerk'],{'items':[line(catalog_stock,addons=('芋圆',))]})
    assert error.value.code=='E4001' and snapshot()==before


@pytest.mark.parametrize('value',['11',[True],[11,11],[2],[2147483647],[11]*7])
def test_invalid_addons_are_rejected(catalog_stock,actors,snapshot,value):
    item=line(catalog_stock);item['addon_option_ids']=value
    before=snapshot()
    with pytest.raises(OperationError) as error:service.create_order(actors['clerk'],{'items':[item]})
    assert error.value.code=='E1001' and snapshot()==before


def test_addon_price_override_and_client_forgery(catalog_stock,actors):
    pid=catalog_stock['products']['P008'];addon=catalog_stock['options']['芝士奶盖']
    db.execute('INSERT dbo.product_spec_price(product_id,option_id,price_adjust) VALUES(?,?,2)',(pid,addon))
    try:
        item=line(catalog_stock,addons=('芝士奶盖',));item.update(unit_price='.01',cup_multiplier=0,addon_quantity=0)
        result=service.create_order(actors['clerk'],{'amount':'.01','items':[item]})
        assert result['amount']=='22.00'  # 18 + large override 2 + addon override 2
    finally:db.execute('DELETE FROM dbo.product_spec_price WHERE product_id=? AND option_id=?',(pid,addon))


def test_temperature_update_keeps_cup_addons_and_price(catalog_stock,actors,snapshot):
    result=service.create_order(actors['clerk'],{'items':[line(catalog_stock,addons=('芝士奶盖',))]})
    item=db.query_one('SELECT * FROM dbo.order_item WHERE order_id=?',(result['order_id'],))
    original=json.loads(item['customization']);before=snapshot()
    service.update_item_customization(actors['clerk'],result['order_id'],item['order_item_id'],catalog_stock['options']['热'])
    stored=db.query_one('SELECT * FROM dbo.order_item WHERE order_item_id=?',(item['order_item_id'],))
    updated=json.loads(stored['customization'])
    assert updated['cup']==original['cup'] and updated['addons']==original['addons']
    assert stored['unit_price']==item['unit_price']==25
    for table in ('orders','inventory','material_batch','inventory_log'):assert snapshot()[table]==before[table]


def test_v1_snapshot_remains_editable(catalog_stock,actors):
    result=service.create_order(actors['clerk'],{'items':[line(catalog_stock,cup='中杯')]})
    item=db.query_one('SELECT * FROM dbo.order_item WHERE order_id=?',(result['order_id'],))
    old=json.loads(item['customization']);old.pop('addons');old['v']=1
    db.execute('UPDATE dbo.order_item SET customization=? WHERE order_item_id=?',(json.dumps(old,separators=(',',':')),item['order_item_id']))
    service.update_item_customization(actors['clerk'],result['order_id'],item['order_item_id'],catalog_stock['options']['热'])
    stored=db.query_one('SELECT * FROM dbo.order_item WHERE order_item_id=?',(item['order_item_id'],))
    assert json.loads(stored['customization'])['addons']==[] and stored['unit_price']==18


def test_html_multiline_cup_and_addon_binding(catalog_stock,client,login,csrf):
    login('13800000001');token=csrf()['X-CSRF-Token'];options=catalog_stock['options']
    response=client.post('/orders',data={'csrf_token':token,'product_id':[catalog_stock['products']['P008']]*2,
        'quantity':[1,1],'temperature_option_id':['',''],'sweetness_option_id':['',''],
        'cup_option_id_0':options['大杯'],'cup_option_id_1':options['中杯'],
        'addon_option_ids_0':[options['桂花冻']],'addon_option_ids_1':[options['芋头泥']]})
    assert response.status_code==303
    oid=int(response.headers['Location'].rsplit('/',1)[1])
    assert db.query_one('SELECT amount FROM dbo.orders WHERE order_id=?',(oid,))['amount']==Decimal('42.75')  # (20+3 +18+4) × 0.95
    rows=db.query_all('SELECT customization FROM dbo.order_item WHERE order_id=? ORDER BY order_item_id',(oid,))
    assert [json.loads(r['customization'])['cup'] for r in rows]==[options['大杯'],options['中杯']]


def test_crystal_boba_adds_to_existing_recipe(catalog_stock,actors):
    before=quantities(catalog_stock)
    result=service.create_order(actors['clerk'],{'items':[line(catalog_stock,'P002',addons=('脆啵啵',),count=2)]})
    assert result['amount']=='70.00'  # (large 32 + addon 3) * 2
    assert before['M017']-quantities(catalog_stock)['M017']==Decimal('138')  # (30*1.3+30)*2
    holds=db.query_all("SELECT quantity FROM dbo.inventory_log WHERE order_id=? AND material_id=? AND change_type=N'预扣'",(result['order_id'],catalog_stock['materials']['M017']))
    assert len(holds)==1 and holds[0]['quantity']==-138


def test_seven_addons_compact_snapshot_maximum_ids():
    from app.services.customization_rules import encode_snapshot,decode_snapshot
    ids=list(range(2147483638,2147483648))
    raw=encode_snapshot(*ids[:3],ids[3:])
    assert len(raw)<=100
    assert decode_snapshot(raw)['addons']==ids[3:]


def test_crystal_boba_install_can_repeat(snapshot):
    from pathlib import Path
    script=(Path(__file__).resolve().parents[1]/'sql/crystal_boba.sql').read_text(encoding='utf-8-sig')
    before=snapshot()
    for _ in range(2):
        conn=db.connect()
        try:
            conn.autocommit=True
            conn.cursor().execute(script)
        finally:conn.close()
    assert snapshot()==before
    row=db.query_one("SELECT o.price_adjust FROM dbo.[option] o JOIN dbo.spec s ON s.spec_id=o.spec_id WHERE s.spec_name=N'加料' AND o.option_name=N'脆啵啵'")
    assert row['price_adjust']==3
