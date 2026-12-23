from concurrent.futures import ThreadPoolExecutor
from dataclasses import replace
from decimal import Decimal
from threading import Barrier
import json

import pyodbc
import pytest

from app import db
from app.repositories import transaction_repo as tx
from app.services import order_service as service
from app.services.operation_error import OperationError


def cart(stock, batch=False, count=1, **extra):
    return {'items':[{'product_id':stock['batch_product' if batch else 'plain_product'],'quantity':count}],**extra}


def test_nonbatch_aggregation_snapshot(stock,actors):
    product=stock['plain_product']
    # Both lines share one stock row, total demand exactly five.
    db.execute('UPDATE dbo.recipe SET quantity=2.5 WHERE product_id=?',(product,))
    result=service.create_order(actors['clerk'],{'amount':'.01','items':[
        {'product_id':product,'quantity':1,'unit_price':'.01'}, {'product_id':product,'quantity':1}]})
    assert result['amount']=='36.00'
    assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(stock['plain'],))['quantity']==0
    db.execute('UPDATE dbo.product SET price=1 WHERE product_id=?',(product,))
    detail=service.get_order_detail(result['order_id'])
    assert detail['item_total']==Decimal('36')
    assert len(detail['items'])==2


def test_batch_split_cancel_original_recipe_and_idempotence(stock,actors):
    before={mid:db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(mid,))['quantity'] for mid in (stock['tea'],stock['cheese'])}
    result=service.create_order(actors['clerk'],cart(stock,True,3))
    assert result['amount']=='75.00'
    holds=db.query_all("SELECT * FROM dbo.inventory_log WHERE order_id=? AND change_type=N'预扣' ORDER BY material_id,batch_id",(result['order_id'],))
    assert [h['quantity'] for h in holds]==[Decimal('-4'),Decimal('-14'),Decimal('-20'),Decimal('-70')]
    assert all(h['batch_id'] for h in holds)
    db.execute('UPDATE dbo.recipe SET quantity=1 WHERE product_id=?',(stock['batch_product'],))
    assert service.cancel_order(actors['clerk'],result['order_id'],'测试取消')['already_cancelled'] is False
    assert service.cancel_order(actors['clerk'],result['order_id'],'重复请求')['already_cancelled'] is True
    logs=db.query_all('SELECT * FROM dbo.inventory_log WHERE order_id=?',(result['order_id'],))
    assert len(logs)==8
    for mid in before:
        assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(mid,))['quantity']==before[mid]
    assert sum(l['quantity'] for l in logs)==0


@pytest.mark.parametrize('count',[0,-1,1.5,True,'1e0',2147483648])
def test_invalid_quantities_no_write(stock,actors,snapshot,count):
    before=snapshot()
    with pytest.raises(OperationError):service.create_order(actors['clerk'],cart(stock,count=count))
    assert snapshot()==before


@pytest.mark.parametrize('kind',['empty','unknown','off','no_recipe','precision','shortage','expired','future','spent'])
def test_invalid_product_and_stock_no_write(stock,actors,snapshot,kind):
    data=cart(stock,batch=kind in ('expired','future','spent'),count=2 if kind=='shortage' else 1)
    if kind=='empty':data['items']=[]
    if kind=='unknown':data['items'][0]['product_id']=2147483647
    if kind=='off':db.execute("UPDATE dbo.product SET status=N'下架' WHERE product_id=?",(stock['plain_product'],))
    if kind=='no_recipe':db.execute('DELETE FROM dbo.recipe WHERE product_id=?',(stock['plain_product'],))
    if kind=='precision':db.execute('UPDATE dbo.recipe SET quantity=.001 WHERE product_id=?',(stock['plain_product'],))
    if kind=='expired':db.execute('UPDATE dbo.material_batch SET in_time=DATEADD(day,-2,GETDATE()),expire_time=DATEADD(day,-1,GETDATE()) WHERE material_id=?',(stock['tea'],))
    if kind=='future':db.execute('UPDATE dbo.material_batch SET in_time=DATEADD(day,1,GETDATE()),expire_time=DATEADD(day,2,GETDATE()) WHERE material_id=?',(stock['tea'],))
    if kind=='spent':db.execute("UPDATE dbo.material_batch SET status=N'已报损' WHERE material_id=?",(stock['tea'],))
    before=snapshot()
    with pytest.raises(OperationError):service.create_order(actors['clerk'],data)
    assert snapshot()==before


def test_customer_binding_result_and_permissions(stock,actors,client,login,csrf):
    login('13800000001')
    headers=csrf()
    data=cart(stock,member_id=2,source='外卖',platform='美团',amount='.01',pickup_no='FORGED',role='manager')
    response=client.post('/orders',json=data,headers=headers)
    assert response.status_code==201,response.get_json()
    order=response.get_json()['data']
    stored=db.query_one('SELECT * FROM dbo.orders WHERE order_id=?',(order['order_id'],))
    assert stored['member_id']==actors['customer'].member_id
    assert stored['source']=='到店' and stored['platform'] is None
    assert stored['amount']==Decimal('17.10') and stored['pickup_no']!='FORGED'
    # 会员订单折扣快照（week10）：原价 18 → 0.95 → 优惠 0.90
    assert stored['original_amount']==Decimal('18.00')
    assert stored['discount_rate']==Decimal('0.95') and stored['discount_amount']==Decimal('0.90')
    assert client.get('/my/order/result/'+str(order['order_id'])).status_code==200
    other=db.query_one('SELECT TOP (1) order_id FROM dbo.orders WHERE member_id<>? OR member_id IS NULL ORDER BY order_id',(actors['customer'].member_id,))['order_id']
    assert client.get('/my/order/result/'+str(other)).status_code==404
    assert client.get('/my/order/result/2147483647').status_code==404
    assert client.get('/orders').status_code==403
    assert client.post(f"/orders/{order['order_id']}/cancel",json={'reason':'取消'},headers=headers).status_code==403
    assert client.post('/inventory/1/adjust',json={'delta':1,'reason':'伪造'},headers=headers).status_code==403


def test_stale_customer_session(stock,actors,snapshot):
    before=snapshot()
    for member_id in (None,2147483647):
        with pytest.raises(OperationError) as error:service.create_order(replace(actors['customer'],member_id=member_id),cart(stock))
        assert error.value.status==401
    assert snapshot()==before


def test_remark_and_temperature_update(stock,actors,snapshot):
    result=service.create_order(actors['clerk'],cart(stock))
    oid=result['order_id']
    item=db.query_one('SELECT * FROM dbo.order_item WHERE order_id=?',(oid,))
    temp=db.query_one("SELECT option_id FROM dbo.[option] WHERE option_name=N'热'")['option_id']
    before=snapshot()
    service.update_order_remark(actors['clerk'],oid,"少等一会儿 ' OR 1=1 --")
    service.update_item_customization(actors['clerk'],oid,item['order_item_id'],temp)
    stored=db.query_one('SELECT * FROM dbo.order_item WHERE order_item_id=?',(item['order_item_id'],))
    assert json.loads(stored['customization'])['temperature']==temp
    assert stored['unit_price']==item['unit_price'] and stored['quantity']==item['quantity']
    after=snapshot()
    for table in ('inventory','material_batch','inventory_log'):assert before[table]==after[table]
    with pytest.raises(OperationError) as error:service.update_item_customization(actors['clerk'],oid,1,temp)
    assert error.value.status==404


@pytest.mark.parametrize('state',['制作中','已完成','missing_hold','missing_batch','partial_hold','legacy','front'])
def test_cancel_refuses_unsafe_records(stock,actors,snapshot,state):
    result=service.create_order(actors['clerk'],cart(stock,True))
    oid=result['order_id']
    if state in ('制作中','已完成'):db.execute('UPDATE dbo.orders SET status=? WHERE order_id=?',(state,oid))
    if state=='missing_hold':db.execute('DELETE FROM dbo.inventory_log WHERE order_id=?',(oid,))
    if state=='missing_batch':db.execute('UPDATE dbo.inventory_log SET batch_id=NULL WHERE order_id=?',(oid,))
    if state=='partial_hold':db.execute('DELETE FROM dbo.inventory_log WHERE log_id=(SELECT MIN(log_id) FROM dbo.inventory_log WHERE order_id=?)',(oid,))
    if state=='legacy':oid=41
    if state=='front':db.execute("UPDATE dbo.orders SET order_time='20000101' WHERE order_id=?",(oid,))
    before=snapshot()
    with pytest.raises(OperationError):service.cancel_order(actors['manager'],oid,'测试拒绝')
    assert snapshot()==before


@pytest.mark.parametrize('point',['header','item','batch','stock','log','commit'])
def test_real_transaction_rolls_back_injected_failures(stock,actors,snapshot,monkeypatch,point):
    before=snapshot()
    if point=='commit':
        original=db.connect
        class Connection:
            def __init__(self):self.conn=original()
            def cursor(self):return self.conn.cursor()
            def commit(self):raise pyodbc.OperationalError('08S01','simulated commit failure')
            def rollback(self):return self.conn.rollback()
            def close(self):return self.conn.close()
        monkeypatch.setattr(db,'connect',Connection)
    else:
        name={'header':'one','item':'write','batch':'change_batch','stock':'change_stock','log':'log'}[point]
        original=getattr(tx,name)
        def fault(*args,**kwargs):
            result=original(*args,**kwargs)
            sql=args[1] if name in ('one','write') else ''
            matches=(point=='header' and 'INSERT dbo.orders' in sql) or (point=='item' and 'INSERT dbo.order_item' in sql) or point in ('batch','stock','log')
            if matches:raise OperationError('E5001','故障注入',503)
            return result
        monkeypatch.setattr(tx,name,fault)
    with pytest.raises(OperationError):service.create_order(actors['clerk'],cart(stock,True))
    assert snapshot()==before


def test_two_connections_compete_for_last_stock(stock,actors,record_property):
    barrier=Barrier(2)
    def submit():
        barrier.wait(timeout=10)
        try:return service.create_order(actors['clerk'],cart(stock))
        except OperationError as error:return error.code
    with ThreadPoolExecutor(max_workers=2) as pool:results=list(pool.map(lambda _:submit(),range(2)))
    assert sum(isinstance(r,dict) for r in results)==1,results
    assert results.count('E4001')==1,results
    record_property('two_connection_results',json.dumps(results,ensure_ascii=False))
    assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(stock['plain'],))['quantity']==0


def test_concurrent_cancel_restores_once(stock,actors):
    result=service.create_order(actors['clerk'],cart(stock,True))
    barrier=Barrier(2)
    def cancel():
        barrier.wait(timeout=10)
        return service.cancel_order(actors['clerk'],result['order_id'],'并发取消')
    with ThreadPoolExecutor(max_workers=2) as pool:results=list(pool.map(lambda _:cancel(),range(2)))
    assert sorted(r['already_cancelled'] for r in results)==[False,True]
    assert db.query_one("SELECT COUNT(*) AS n FROM dbo.inventory_log WHERE order_id=? AND change_type=N'恢复'",(result['order_id'],))['n']==4


def test_http_csrf_auth_and_form_contract(stock,client,login,csrf,snapshot):
    before=snapshot()
    assert client.post('/orders',json=cart(stock)).status_code==401
    login('E002')
    assert client.post('/orders',json=cart(stock)).status_code==403
    headers=csrf()
    for path in ('/orders/new','/inventory/'+str(stock['plain'])):assert client.get(path).status_code==200
    assert client.post('/orders',data={'csrf_token':headers['X-CSRF-Token'],'product_id':[stock['plain_product']],'quantity':[1],
        'temperature_option_id':[''],'sweetness_option_id':['']}).status_code==303
    oid=db.query_one('SELECT MAX(order_id) AS id FROM dbo.orders')['id']
    assert client.get('/orders/'+str(oid)).status_code==200
    assert before!=snapshot()


def test_price_overrides_and_delivery(stock,actors):
    option=db.query_one("SELECT option_id FROM dbo.[option] WHERE option_name=N'正常冰'")['option_id']
    db.execute('INSERT dbo.product_spec_price(product_id,option_id,price_adjust) VALUES(?,?,1)',(stock['plain_product'],option))
    result=service.create_order(actors['clerk'],cart(stock,source='外卖',platform='美团',platform_order_no='W2-TEST-DELIVERY'))
    assert result['pickup_no'] is None and result['amount']=='19.00'


def test_expired_batch_restore_preserves_expiry(stock,actors):
    result=service.create_order(actors['clerk'],cart(stock,True))
    db.execute('UPDATE dbo.material_batch SET in_time=DATEADD(day,-2,GETDATE()),expire_time=DATEADD(day,-1,GETDATE()) WHERE material_id=?',(stock['tea'],))
    old=db.query_all('SELECT batch_id,expire_time FROM dbo.material_batch WHERE material_id=?',(stock['tea'],))
    service.cancel_order(actors['clerk'],result['order_id'],'过期后取消')
    assert old==db.query_all('SELECT batch_id,expire_time FROM dbo.material_batch WHERE material_id=?',(stock['tea'],))


def test_original_multiline_recipe_matches_independent_expectations(stock,actors):
    products={r['product_code']:r['product_id'] for r in db.query_all("SELECT product_id,product_code FROM dbo.product WHERE product_code IN ('P002','P004')")}
    materials=db.query_all("SELECT i.material_id,m.material_code,i.quantity FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id WHERE m.material_code IN ('M003','M010','M012','M017')")
    try:
        result=service.create_order(actors['clerk'],{'items':[{'product_id':products['P002'],'quantity':2},{'product_id':products['P004'],'quantity':3}]})
        assert result['amount']=='142.00'
        expected={'M003':25,'M010':200,'M012':300,'M017':60}
        for m in materials:
            after=db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(m['material_id'],))['quantity']
            assert m['quantity']-after==expected[m['material_code']]
    finally:
        for m in materials:db.execute('UPDATE dbo.inventory SET quantity=? WHERE material_id=?',(m['quantity'],m['material_id']))
