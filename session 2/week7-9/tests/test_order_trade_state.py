"""交易已提交与制作完成分开；撤销是新的补偿事务，保留原订单与流水。"""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

import pytest

from app import db
from app.services import order_service as service
from app.services.operation_error import OperationError


def quantities(stock):
    return {
        'inventory': db.query_all('SELECT material_id,quantity FROM dbo.inventory WHERE material_id IN (?,?,?) ORDER BY material_id',
                                 (stock['tea'],stock['cheese'],stock['plain'])),
        'batches': db.query_all('SELECT batch_id,remaining_quantity,status FROM dbo.material_batch WHERE material_id IN (?,?) ORDER BY batch_id',
                               (stock['tea'],stock['cheese'])),
    }


@pytest.mark.parametrize('creator',['clerk','customer'])
def test_committed_trade_can_be_revoked_while_production_stays_queued(stock,actors,creator):
    initial=quantities(stock)
    result=service.create_order(actors[creator],{'items':[{'product_id':stock['batch_product'],'quantity':1}]})
    oid=result['order_id']
    assert result['transaction_status']=='已完成' and result['production_status']=='排队中'
    detail=service.get_order_detail(oid)
    order=detail['order']
    assert order['transaction_status']=='已完成' and order['production_status']=='排队中'
    assert order['pay_time'] is not None and order['make_start_time'] is order['finish_time'] is None
    assert detail['can_cancel_transaction'] is True
    paid=order['pay_time'];amount=order['amount']
    holds=db.query_all("SELECT * FROM dbo.inventory_log WHERE order_id=? AND change_type=N'预扣' ORDER BY log_id",(oid,))
    assert holds and quantities(stock)!=initial
    cancelled=service.cancel_order(actors['manager'],oid,'尚未制作，撤销已完成交易')
    assert cancelled['transaction_status']=='已撤销' and cancelled['production_status']=='已取消'
    order=service.get_order_detail(oid)['order']
    assert order['transaction_status']=='已撤销' and order['pay_time']==paid
    assert order['refund_amount']==amount and order['cancel_time'] is not None
    assert order['make_start_time'] is order['finish_time'] is None
    assert quantities(stock)==initial
    assert db.query_all("SELECT * FROM dbo.inventory_log WHERE order_id=? AND change_type=N'预扣' ORDER BY log_id",(oid,))==holds
    assert db.query_one('SELECT COUNT(*) AS n FROM dbo.order_item WHERE order_id=?',(oid,))['n']==1
    logs=db.query_all('SELECT log_id,change_type,quantity FROM dbo.inventory_log WHERE order_id=? ORDER BY log_id',(oid,))
    assert len(logs)==2*len(holds) and sum(r['quantity'] for r in logs)==0
    assert service.cancel_order(actors['clerk'],oid,'重复撤销')['already_cancelled'] is True
    assert db.query_all('SELECT log_id,change_type,quantity FROM dbo.inventory_log WHERE order_id=? ORDER BY log_id',(oid,))==logs


def test_staff_and_customer_pages_separate_trade_from_production(stock,actors,client,login):
    result=service.create_order(actors['customer'],{'items':[{'product_id':stock['plain_product'],'quantity':1}]})
    oid=result['order_id']
    login('E001')
    staff=client.get(f'/orders/{oid}').get_data(as_text=True)
    assert '交易：' in staff and '制作：' in staff and '撤销交易</button>' in staff
    listing=client.get('/orders').get_data(as_text=True)
    assert '交易状态' in listing and '制作进度' in listing
    login('13800000001')
    page=client.get(f'/my/order/result/{oid}').get_data(as_text=True)
    assert '交易状态：已完成' in page and '制作进度：排队中' in page
    service.cancel_order(actors['clerk'],oid,'为顾客撤销')
    page=client.get(f'/my/order/result/{oid}').get_data(as_text=True)
    assert '交易已撤销' in page and '制作进度：已取消' in page


@pytest.mark.parametrize('state',['started','finished','inconsistent_finish'])
def test_revocation_never_restores_consumed_or_inconsistent_orders(stock,actors,snapshot,state):
    oid=service.create_order(actors['clerk'],{'items':[{'product_id':stock['plain_product'],'quantity':1}]})['order_id']
    if state=='inconsistent_finish':
        db.execute('UPDATE dbo.orders SET finish_time=GETDATE() WHERE order_id=?',(oid,))
    else:
        service.advance_order(actors['clerk'],oid,'start')
        if state=='finished':service.advance_order(actors['clerk'],oid,'complete')
    before=snapshot()
    with pytest.raises(OperationError) as error:
        service.cancel_order(actors['manager'],oid,'不允许返还已耗用材料')
    assert error.value.status==409 and snapshot()==before


def test_cancel_and_start_race_allows_only_one_operation(stock,actors):
    oid=service.create_order(actors['clerk'],{'items':[{'product_id':stock['plain_product'],'quantity':1}]})['order_id']
    gate=Barrier(2)
    def act(action):
        gate.wait(timeout=10)
        try:
            if action=='start':service.advance_order(actors['clerk'],oid,'start')
            else:service.cancel_order(actors['manager'],oid,'并发撤销')
            return action,True
        except OperationError as error:
            assert error.status==409
            return action,False
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(act,('start','cancel')))
    assert sum(ok for _,ok in results)==1,results
    order=service.get_order_detail(oid)['order']
    qty=db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(stock['plain'],))['quantity']
    restores=db.query_all("SELECT quantity FROM dbo.inventory_log WHERE order_id=? AND change_type=N'恢复'",(oid,))
    if order['production_status']=='已取消':
        assert order['transaction_status']=='已撤销' and qty==5 and len(restores)==1
        assert order['make_start_time'] is None
    else:
        assert order['production_status']=='制作中' and order['transaction_status']=='已完成'
        assert qty==0 and not restores and order['cancel_time'] is None


def test_existing_queue_threshold_is_still_enforced(stock,actors,snapshot,monkeypatch):
    from app.repositories import transaction_repo as tx
    oid=service.create_order(actors['clerk'],{'items':[{'product_id':stock['plain_product'],'quantity':1}]})['order_id']
    monkeypatch.setattr(tx,'queue_cups',lambda *_:3)
    assert service.get_order_detail(oid)['can_cancel_transaction'] is False
    before=snapshot()
    with pytest.raises(OperationError):service.cancel_order(actors['clerk'],oid,'仍须符合原取消规则')
    assert snapshot()==before
