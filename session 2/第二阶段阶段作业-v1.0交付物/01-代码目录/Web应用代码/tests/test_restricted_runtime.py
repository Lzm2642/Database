"""Business requests use the real restricted connection; fixtures stay administrative."""
import json
import uuid

import pyodbc
import pytest

from app import db
from app.config import Config


def cart(stock, batch=False):
    return {'items': [{'product_id': stock['batch_product' if batch else 'plain_product'], 'quantity': 1}]}


def test_runtime_identity_and_no_revert(monkeypatch, record_property):
    with monkeypatch.context() as context:
        context.setattr(Config, 'DB_EXECUTION_USER', 'app_user')
        conn = db.connect()
        try:
            cur = conn.cursor()
            cur.execute("SELECT USER_NAME(),IS_MEMBER('role_app'),IS_MEMBER('db_owner'),HAS_PERMS_BY_NAME('dbo.product','OBJECT','INSERT')")
            identity = list(cur.fetchone())
            assert identity == ['app_user', 1, 0, 1]
            with pytest.raises(pyodbc.Error):
                cur.execute('REVERT')
            cur.execute('SELECT USER_NAME()')
            assert cur.fetchone()[0] == 'app_user'
            conn.rollback()
            cur.execute('SELECT USER_NAME()')
            assert cur.fetchone()[0] == 'app_user'
            record_property('actual_runtime_identity', json.dumps(identity))
        finally:
            conn.close()
    # Restricted connections never contaminate administrative cleanup connections.
    assert db.query_one('SELECT USER_NAME() AS name')['name'] != 'app_user'


@pytest.mark.parametrize('sql', [
    'DELETE FROM dbo.orders WHERE order_id=-1',
    'DELETE FROM dbo.order_item WHERE order_id=-1',
    "UPDATE dbo.employee SET account_status=N'正常' WHERE employee_id=-1",
    'CREATE TABLE dbo.W2RuntimeForbidden(id int)',
    "ALTER ROLE db_owner ADD MEMBER app_user",
    "EXECUTE AS USER='dbo'",
])
def test_actual_runtime_denies_forbidden_sql(monkeypatch, sql):
    with monkeypatch.context() as context:
        context.setattr(Config, 'DB_EXECUTION_USER', 'app_user')
        with pytest.raises(pyodbc.Error):
            db.execute(sql)


@pytest.mark.parametrize('user', ['W2_missing_principal', 'dbo'])
def test_bad_runtime_identity_fails_closed(monkeypatch, user):
    with monkeypatch.context() as context:
        context.setattr(Config, 'DB_EXECUTION_USER', user)
        with pytest.raises(pyodbc.Error):
            db.connect()
    assert db.query_one('SELECT 1 AS n')['n'] == 1


def test_self_grant_cannot_elevate(monkeypatch):
    with monkeypatch.context() as context:
        context.setattr(Config, 'DB_EXECUTION_USER', 'app_user')
        with db.transaction() as cur:
            # SQL Server can warn instead of raising for a grant with no grant option.
            cur.execute('GRANT CONTROL TO app_user')
            cur.execute("SELECT HAS_PERMS_BY_NAME(DB_NAME(),'DATABASE','CONTROL')")
            assert cur.fetchone()[0] == 0


def test_manager_product_maintenance_restricted(client, login, csrf, monkeypatch):
    code = 'W2R-' + uuid.uuid4().hex[:8]
    try:
        with monkeypatch.context() as context:
            context.setattr(Config, 'DB_EXECUTION_USER', 'app_user')
            login('E001')
            data = dict(product_code=code, product_name='受限身份商品', category_id='1', price='12.50', status='在售', description='')
            assert client.post('/products/new', data={**data, 'csrf_token': csrf()['X-CSRF-Token']}).status_code == 302
            pid = db.query_one('SELECT product_id FROM dbo.product WHERE product_code=?', (code,))['product_id']
            data['price'] = '13.50'
            assert client.post(f'/products/{pid}/edit', data={**data, 'csrf_token': csrf()['X-CSRF-Token']}).status_code == 302
            assert client.post(f'/products/{pid}/status', data={'status': '下架', 'csrf_token': csrf()['X-CSRF-Token']}).status_code == 302
            assert db.query_one('SELECT status FROM dbo.product WHERE product_id=?', (pid,))['status'] == '下架'
    finally:
        db.execute('DELETE FROM dbo.product WHERE product_code=?', (code,))


def test_customer_clerk_stockkeeper_full_chain_restricted(stock, client, login, csrf, monkeypatch, record_property):
    with monkeypatch.context() as context:
        context.setattr(Config, 'DB_EXECUTION_USER', 'app_user')
        login('13800000001')
        response = client.post('/orders', json=cart(stock, True), headers=csrf())
        assert response.status_code == 201, response.get_json()
        oid = response.get_json()['data']['order_id']
        assert client.get('/my/orders').status_code == 200
        assert client.get(f'/my/order/result/{oid}').status_code == 200
        assert client.get('/inventory').status_code == 403
        login('E002')
        assert client.get(f'/orders/{oid}').status_code == 200
        assert client.post(f'/orders/{oid}/start', json={}, headers=csrf()).status_code == 200
        assert client.post(f'/orders/{oid}/complete', json={}, headers=csrf()).status_code == 200
        assert client.get('/products/new').status_code == 403
        # A second order exercises cancellation and exact batch restoration.
        response = client.post('/orders', json=cart(stock, True), headers=csrf())
        cancel_id = response.get_json()['data']['order_id']
        assert client.post(f'/orders/{cancel_id}/cancel', json={'reason': '受限身份取消'}, headers=csrf()).status_code == 200
        login('E003')
        assert client.get(f"/inventory/{stock['tea']}").status_code == 200
        assert client.post(f"/inventory/{stock['plain']}/adjust", json={'delta': 1, 'reason': '受限身份盘点'}, headers=csrf()).status_code == 200
        assert client.get('/orders').status_code == 403
        assert db.query_one('SELECT status FROM dbo.orders WHERE order_id=?', (oid,))['status'] == '已完成'
        record_property('restricted_business_chain', 'customer order -> clerk start/complete/cancel -> stockkeeper adjust; manager separate test')


def test_restricted_order_failure_rolls_back(stock, client, login, csrf, monkeypatch, snapshot):
    with monkeypatch.context() as context:
        context.setattr(Config, 'DB_EXECUTION_USER', 'app_user')
        login('E002')
        data = cart(stock)
        data['items'][0]['quantity'] = 2
        before = snapshot()
        response = client.post('/orders', json=data, headers=csrf())
        assert response.status_code == 409
        assert snapshot() == before
