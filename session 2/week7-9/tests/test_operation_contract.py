from contextlib import contextmanager

import pyodbc
import pytest

from app import db
from app.services import order_service, inventory_service
from app.services.operation_error import OperationError


def test_restricted_database_user_can_complete_operations(stock,actors,monkeypatch):
    # Temporary WITHOUT LOGIN user tests real SQL permissions; it is not a deployable login.
    db.execute('CREATE USER W2_restricted WITHOUT LOGIN')
    tables=('product','recipe','option','spec','product_spec_price','member','employee','material',
            'inventory','material_batch','orders','order_item','inventory_log')
    try:
        for table in tables:db.execute('GRANT SELECT ON dbo.['+table+'] TO W2_restricted')
        for table in ('orders','order_item','inventory_log'):db.execute('GRANT INSERT ON dbo.['+table+'] TO W2_restricted')
        for table in ('orders','order_item','inventory','material_batch'):db.execute('GRANT UPDATE ON dbo.['+table+'] TO W2_restricted')
        # week10：下单链路调用折扣对象；与 role_app 的实际授权一致（表访问走所有权链）。
        db.execute('GRANT EXECUTE ON dbo.sp_discount_quote TO W2_restricted')
        db.execute('GRANT EXECUTE ON dbo.fn_discount_rate TO W2_restricted')
        db.execute('GRANT EXECUTE ON dbo.fn_discount_amount TO W2_restricted')
        db.execute('GRANT EXECUTE ON dbo.sp_inventory_adjust TO W2_restricted')
        db.execute('GRANT EXECUTE ON dbo.fn_replenishment_qty TO W2_restricted')
        original=db.connect
        class RestrictedConnection:
            def __init__(self):
                self.connection=original()
                cursor=self.connection.cursor()
                cursor.execute("EXECUTE AS USER=N'W2_restricted'")
                cursor.close()
            def cursor(self):return self.connection.cursor()
            def commit(self):return self.connection.commit()
            def rollback(self):return self.connection.rollback()
            def close(self):
                try:
                    cursor=self.connection.cursor()
                    cursor.execute('REVERT')
                    cursor.close()
                    self.connection.commit()
                finally:
                    self.connection.close()
        with monkeypatch.context() as patch:
            patch.setattr(db,'connect',RestrictedConnection)
            result=order_service.create_order(actors['clerk'],{'items':[{'product_id':stock['batch_product'],'quantity':1}]})
            order_service.cancel_order(actors['manager'],result['order_id'],'权限验证')
            inventory_service.adjust_inventory(actors['stockkeeper'],stock['plain'],{'delta':1,'reason':'权限验证'})
            assert inventory_service.get_inventory_detail(stock['plain'])['item']['gap'] >= 0
            for sql in ('CREATE TABLE dbo.W2_forbidden(id int)','DELETE FROM dbo.orders WHERE order_id=-1'):
                with pytest.raises(pyodbc.Error) as error:db.execute(sql)
                assert any(code in str(error.value) for code in ('229','262'))
    finally:
        db.execute('DROP USER W2_restricted')


@pytest.mark.parametrize('point',['batch','log','status'])
def test_cancel_partial_restore_rolls_back(stock,actors,snapshot,monkeypatch,point):
    from app.repositories import transaction_repo as tx
    result=order_service.create_order(actors['clerk'],{'items':[{'product_id':stock['batch_product'],'quantity':1}]})
    before=snapshot()
    name={'batch':'change_batch','log':'log','status':'write'}[point]
    original=getattr(tx,name)
    def fail(*args,**kwargs):
        value=original(*args,**kwargs)
        if point!='status' or 'UPDATE dbo.orders SET status' in args[1]:
            raise OperationError('E5001','取消故障注入',503)
        return value
    monkeypatch.setattr(tx,name,fail)
    with pytest.raises(OperationError):order_service.cancel_order(actors['clerk'],result['order_id'],'回滚验证')
    assert snapshot()==before


def test_transaction_preserves_failure_and_releases_resources(monkeypatch):
    calls=[]
    class Cursor:
        def execute(self,*args):calls.append('execute')
        def close(self):calls.append('cursor.close');raise pyodbc.OperationalError('08S01','lost')
    class Connection:
        def cursor(self):return Cursor()
        def rollback(self):calls.append('rollback');raise pyodbc.OperationalError('08S01','lost')
        def close(self):calls.append('connection.close')
    monkeypatch.setattr(db,'connect',Connection)
    original=OperationError('E4001','original')
    with pytest.raises(OperationError) as error:
        with db.transaction():raise original
    assert error.value is original
    assert calls==['execute','rollback','cursor.close','connection.close']


def test_bad_login_disabled_account_and_role_paths(client,login):
    assert '账号或密码不正确' in login('E001','wrong').get_data(as_text=True)
    assert '账号已停用' in login('E005').get_data(as_text=True)
    login('E002')
    assert client.get('/orders/new').status_code==200
    assert client.get('/my/order').status_code==403
    login('13800000001')
    assert client.get('/my/order').status_code==200
    assert client.get('/orders/new').status_code==403
