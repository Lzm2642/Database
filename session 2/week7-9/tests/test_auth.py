"""第 3 棒 · 认证与角色测试：登录/退出、停用账号、next 校验、
会话失效复查、四角色权限矩阵、顾客本人订单。"""

import pyodbc
import pytest

from app import db


def _fresh_token(client):
    client.get('/login')
    with client.session_transaction() as sess:
        return sess.get('operation_csrf', '')


@pytest.mark.parametrize('username', ['E001', 'E002', 'E003', '13800000001'])
def test_valid_accounts_login_and_reach_home(client, username):
    token = _fresh_token(client)
    response = client.post('/login', data={
        'username': username, 'password': 'Demo@123', 'csrf_token': token,
    })
    assert response.status_code == 302
    assert client.get('/').status_code == 200


def test_wrong_password_and_disabled_account_fail(client):
    token = _fresh_token(client)
    response = client.post('/login', data={
        'username': 'E001', 'password': 'wrong', 'csrf_token': token,
    })
    assert response.status_code == 200
    assert '账号或密码不正确' in response.get_data(as_text=True)
    # E005 数据库状态为「停用」，即使口令正确也登录失败。
    token = _fresh_token(client)
    response = client.post('/login', data={
        'username': 'E005', 'password': 'Demo@123', 'csrf_token': token,
    })
    assert response.status_code == 200
    assert '账号已停用' in response.get_data(as_text=True)


def test_logout_clears_session(client, login):
    login('E001')
    assert client.get('/').status_code == 200
    token = _fresh_token(client)
    response = client.post('/logout', data={'csrf_token': token})
    assert response.status_code == 302
    assert client.get('/').status_code == 302  # 重定向到登录


@pytest.mark.parametrize('target', [
    'https://evil.example/',
    '//evil.example/',
    'javascript:alert(1)',
    '/\\evil.example/',
    'http://127.0.0.1:5000/',
])
def test_login_next_rejects_unsafe_targets(client, target):
    token = _fresh_token(client)
    response = client.post('/login?next=' + target.replace('/', '%2F'), data={
        'username': 'E001', 'password': 'Demo@123', 'csrf_token': token,
    })
    # 非法 next 一律忽略，回到首页，绝不允许外部跳转。
    assert response.status_code == 302
    assert not response.headers['Location'].startswith('http')
    assert response.headers['Location'].startswith('/')


def test_login_next_accepts_relative_target(client):
    token = _fresh_token(client)
    response = client.post('/login?next=%2Fproducts', data={
        'username': 'E001', 'password': 'Demo@123', 'csrf_token': token,
    })
    assert response.status_code == 302
    assert response.headers['Location'] == '/products'


@pytest.mark.parametrize('path', ['/products', '/orders', '/inventory', '/my/order', '/my/orders'])
def test_unauthenticated_pages_redirect_to_login(client, path):
    response = client.get(path)
    assert response.status_code == 302
    assert '/login' in response.headers['Location']


def test_unauthenticated_write_api_returns_401_json(client, login):
    # 不登录直接调写接口：JSON 请求返回统一 401 结构。
    client.get('/login')
    response = client.post('/orders', json={'items': []})
    assert response.status_code == 401
    body = response.get_json()
    assert body['ok'] is False and body['data'] is None
    assert body['error']['code'] == 'E2001'
    assert isinstance(body['request_id'], str) and len(body['request_id']) == 32


# 角色 × 关键页面 权限矩阵（页面层）：200 允许 / 403 拒绝
@pytest.mark.parametrize('role,username,path,expected', [
    ('customer', '13800000001', '/products', 200),
    ('customer', '13800000001', '/my/order', 200),
    ('customer', '13800000001', '/my/orders', 200),
    ('customer', '13800000001', '/orders', 403),
    ('customer', '13800000001', '/inventory', 403),
    ('customer', '13800000001', '/products/new', 403),
    ('clerk', 'E002', '/orders', 200),
    ('clerk', 'E002', '/orders/new', 200),
    ('clerk', 'E002', '/inventory', 200),
    ('clerk', 'E002', '/products/new', 403),
    ('clerk', 'E002', '/my/order', 403),
    ('manager', 'E001', '/orders', 200),
    ('manager', 'E001', '/inventory', 200),
    ('manager', 'E001', '/products/new', 200),
    ('manager', 'E001', '/my/orders', 403),
    ('stockkeeper', 'E003', '/inventory', 200),
    ('stockkeeper', 'E003', '/orders', 403),
    ('stockkeeper', 'E003', '/products/new', 403),
    ('stockkeeper', 'E003', '/my/order', 403),
])
def test_role_matrix_on_pages(client, login, role, username, path, expected):
    login(username)
    assert client.get(path).status_code == expected


def test_customer_my_orders_only_own_orders(client, login, stock):
    # 顾客本人下单 1 笔；订单划到另一会员名下后，不得再出现在列表中。
    login('13800000001')
    csrf = _fresh_token(client)
    order = client.post('/orders', json={
        'items': [{'product_id': stock['plain_product'], 'quantity': 1}],
    }, headers={'X-CSRF-Token': csrf}).get_json()['data']

    with db.transaction() as cur:
        cur.execute("UPDATE dbo.orders SET member_id=2 WHERE order_id=?", (order['order_id'],))
    page = client.get('/my/orders').get_data(as_text=True)
    assert order['order_no'] not in page

    with db.transaction() as cur:
        cur.execute("UPDATE dbo.orders SET member_id=1 WHERE order_id=?", (order['order_id'],))
    page = client.get('/my/orders').get_data(as_text=True)
    assert order['order_no'] in page


def test_customer_result_page_rejects_other_members_order(client, login, stock):
    login('13800000001')
    csrf = _fresh_token(client)
    order = client.post('/orders', json={
        'items': [{'product_id': stock['plain_product'], 'quantity': 1}],
    }, headers={'X-CSRF-Token': csrf}).get_json()['data']
    with db.transaction() as cur:
        cur.execute("UPDATE dbo.orders SET member_id=2 WHERE order_id=?", (order['order_id'],))
    assert client.get(f"/my/order/result/{order['order_id']}").status_code == 404


def test_disabled_employee_session_invalidated_everywhere(client, login):
    # 登录后员工被停用：任何入口（含只读页）都应立即失效并回到登录。
    login('E002')
    assert client.get('/orders').status_code == 200
    with db.transaction() as cur:
        cur.execute("UPDATE dbo.employee SET account_status=N'停用' WHERE employee_id=2")
    try:
        response = client.get('/orders')
        assert response.status_code == 302 and '/login' in response.headers['Location']
        assert client.get('/').status_code == 302
    finally:
        with db.transaction() as cur:
            cur.execute("UPDATE dbo.employee SET account_status=N'正常' WHERE employee_id=2")


def test_deleted_member_session_invalidated(client, login, monkeypatch):
    login('13800000001')
    assert client.get('/my/orders').status_code == 200
    # 顾客的会员记录被删除后，会话同样失效（复查逻辑在只读页也生效）。
    # 用打桩模拟会员行消失，不真正删除共享夹具数据。
    original = db.query_one
    def missing_member(sql, params=()):
        if isinstance(sql, str) and 'FROM dbo.member' in sql:
            return None
        return original(sql, params)
    monkeypatch.setattr(db, 'query_one', missing_member)
    response = client.get('/my/orders')
    assert response.status_code == 302 and '/login' in response.headers['Location']


def test_session_identity_check_survives_db_outage(client, login, monkeypatch):
    # 数据库断连时复查逻辑放行，由具体路由返回 E5001，而不是误清会话。
    login('E001')
    def outage():
        raise pyodbc.OperationalError('08001', 'sensitive-connection-string')
    monkeypatch.setattr(db, 'connect', outage)
    response = client.get('/products')
    assert response.status_code == 503
    assert 'E5001' in response.get_data(as_text=True)
