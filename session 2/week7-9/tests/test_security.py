"""第 3 棒 · 安全测试：CSRF（登录/退出/商品）、统一响应与错误码、
信息不外泄、约束冲突映射、结构化日志、数据库受限角色（role_app.sql）。"""

import json
import os
import tempfile

import pyodbc
import pytest

from app import db


def _fresh_token(client):
    client.get('/login')
    with client.session_transaction() as sess:
        return sess.get('operation_csrf', '')


# ---------- CSRF ----------

def test_login_post_without_csrf_rejected(client):
    response = client.post('/login', data={'username': 'E001', 'password': 'Demo@123'})
    assert response.status_code == 403
    assert 'E2002' in response.get_data(as_text=True)


def test_login_post_with_wrong_csrf_rejected(client):
    _fresh_token(client)
    response = client.post('/login', data={
        'username': 'E001', 'password': 'Demo@123', 'csrf_token': 'x' * 64,
    })
    assert response.status_code == 403
    # 未登录成功，无法访问受保护页面。
    assert client.get('/').status_code == 302


def test_logout_post_without_csrf_rejected(client, login):
    login('E001')
    response = client.post('/logout')
    assert response.status_code == 403
    assert client.get('/').status_code == 200  # 会话仍在


def test_product_write_without_csrf_rejected(client, login, snapshot):
    login('E001')
    before = snapshot()
    response = client.post('/products/new', data={
        'product_code': 'TST-CSRF', 'product_name': '越权商品',
        'category_id': '1', 'price': '10',
    })
    assert response.status_code == 403
    assert snapshot() == before
    assert db.query_one("SELECT product_id FROM dbo.product WHERE product_code='TST-CSRF'") is None


def test_product_status_change_requires_csrf(client, login):
    login('E001')
    response = client.post('/products/1/status')
    assert response.status_code == 403


def test_product_write_with_valid_csrf_works(client, login, stock):
    # 走一遍合法写链，确认 CSRF 接入没有误伤正常表单。
    login('E001')
    token = _fresh_token(client)
    response = client.post('/products/new', data={
        'product_code': 'TST-SEC', 'product_name': '安全验证商品',
        'category_id': '1', 'price': '12', 'csrf_token': token,
    })
    assert response.status_code == 302
    row = db.query_one("SELECT product_id FROM dbo.product WHERE product_code='TST-SEC'")
    assert row is not None
    with db.transaction() as cur:
        cur.execute("DELETE FROM dbo.product WHERE product_code='TST-SEC'")


# ---------- 统一响应结构与错误码 ----------

def test_error_json_has_unified_shape(client, login, stock):
    login('E002')
    token = _fresh_token(client)
    response = client.post('/orders', json={'items': [{'product_id': stock['plain_product'],
                                                       'quantity': 0}]},
                           headers={'X-CSRF-Token': token})
    assert response.status_code == 400
    body = response.get_json()
    assert body['ok'] is False
    assert body['data'] is None
    assert body['error']['code'] == 'E1001'
    assert isinstance(body['error']['message'], str) and body['error']['message']
    assert isinstance(body['request_id'], str) and len(body['request_id']) == 32


def test_success_json_includes_request_id_and_null_error(client, login, stock):
    login('E002')
    token = _fresh_token(client)
    response = client.post('/orders', json={'items': [{'product_id': stock['plain_product'],
                                                       'quantity': 1}]},
                           headers={'X-CSRF-Token': token})
    assert response.status_code == 201
    body = response.get_json()
    assert body['ok'] is True and body['error'] is None
    assert isinstance(body['request_id'], str) and len(body['request_id']) == 32


def test_duplicate_product_code_shows_friendly_error_no_leak(client, login):
    # 商品重复编码在表单层拦截（友好提示），不暴露 SQL 细节；
    # 数据库唯一约束 2627 → E5002 的映射由 orders 域用例覆盖（tests/test_recheck.py）。
    login('E001')
    token = _fresh_token(client)
    payload = {'product_code': 'TST-DUP', 'product_name': '重复编码',
               'category_id': '1', 'price': '10', 'csrf_token': token}
    assert client.post('/products/new', data=payload).status_code == 302
    response = client.post('/products/new', data=payload)
    assert response.status_code == 200
    text = response.get_data(as_text=True)
    assert '商品编码已存在' in text
    for secret in ('2627', 'SQL', 'pyodbc', 'Traceback'):
        assert secret not in text
    with db.transaction() as cur:
        cur.execute("DELETE FROM dbo.product WHERE product_code='TST-DUP'")


def test_connection_failure_is_friendly_and_logged(client, login, monkeypatch, tmp_path):
    login('E001')
    def outage():
        raise pyodbc.OperationalError('08001', 'sensitive-connection-string')
    monkeypatch.setattr(db, 'connect', outage)
    response = client.get('/products')
    assert response.status_code == 503
    text = response.get_data(as_text=True)
    assert 'E5001' in text
    # 连接串、驱动名、内部细节一律不出现在前端。
    for secret in ('sensitive-connection-string', 'pyodbc', 'ODBC Driver'):
        assert secret not in text


def test_unexpected_exception_returns_generic_e5003_page(app, client, login, monkeypatch):
    # 未捕获异常：统一 500 + 通用文案，堆栈只进日志。
    app.config['PROPAGATE_EXCEPTIONS'] = False
    login('E001')
    def boom():
        raise RuntimeError('secret-internal-stack-trace')
    monkeypatch.setattr(db, 'connect', boom)
    response = client.get('/products')
    assert response.status_code == 500
    text = response.get_data(as_text=True)
    assert 'E5003' in text
    assert 'secret-internal-stack-trace' not in text
    assert 'RuntimeError' not in text


def test_failed_request_logged_with_request_id_and_error_code(client, login, monkeypatch):
    # 失败请求的日志行：request_id、时间、操作、角色、错误码、结果。
    login('E001')
    log_path = os.path.join(tempfile.gettempdir(), 'w2-test-app.log')
    before = os.path.getsize(log_path) if os.path.exists(log_path) else 0

    def outage():
        raise pyodbc.OperationalError('08001', 'sensitive-connection-string')
    monkeypatch.setattr(db, 'connect', outage)
    response = client.get('/products')
    assert response.status_code == 503
    import re
    match = re.search(r'请求标识：([0-9a-f]{32})', response.get_data(as_text=True))
    assert match, '错误页应展示 request_id'
    page_request_id = match.group(1)

    with open(log_path, encoding='utf-8') as fh:
        fh.seek(before)
        lines = []
        for line in fh:
            start = line.find('{')
            if start >= 0:
                lines.append(json.loads(line[start:]))
    failure = [entry for entry in lines
               if entry.get('status', 0) >= 400 and entry.get('path') == '/products']
    assert failure, '失败请求应写入结构化日志'
    entry = failure[-1]
    assert entry['request_id'] == page_request_id
    assert entry['error_code'] == 'E5001'
    assert entry['result'] == 'failed'
    assert entry['operation'] == 'product.index'
    assert entry['role'] == 'manager'
    assert 'time' in entry and 'method' in entry


# ---------- 数据库受限角色（role_app.sql） ----------

def test_role_app_restricted_user_permissions():
    # 测试库已执行 sql/role_app.sql；用 EXECUTE AS 复现最小权限。
    rows = db.query_all(
        "SELECT name FROM sys.database_principals WHERE name IN (N'app_user',N'customer_user')")
    assert len(rows) == 2

    def as_user(user, sql, params=()):
        connection = db.connect()
        try:
            cursor = connection.cursor()
            cursor.execute("DECLARE @u sysname = ?; EXECUTE AS USER = @u;", (user,))
            try:
                cursor.execute(sql, tuple(params))
                value = cursor.fetchall()
                return ('ok', value)
            except pyodbc.Error as error:
                return ('error', str(error))
            finally:
                cursor.execute('REVERT')
        finally:
            connection.close()

    # customer_user：可读商品，不可读订单。
    status, _ = as_user('customer_user', 'SELECT COUNT(*) FROM dbo.product')
    assert status == 'ok'
    status, message = as_user('customer_user', 'SELECT COUNT(*) FROM dbo.orders')
    assert status == 'error' and '229' in message

    # app_user：可读、可下单、禁 DELETE 订单、禁 DDL、禁写员工表。
    status, _ = as_user('app_user', 'SELECT COUNT(*) FROM dbo.product')
    assert status == 'ok'
    with db.transaction() as cur:
        cur.execute("INSERT INTO dbo.orders(order_no,pickup_no,source) VALUES(?,?,N'到店')",
                    ('W2R-SEC-APP', 'R9-002'))
    status, message = as_user('app_user', "DELETE FROM dbo.orders WHERE order_no='W2R-SEC-APP'")
    assert status == 'error' and '229' in message
    status, message = as_user('app_user', 'CREATE TABLE dbo.W2R_sec_forbidden(id INT)')
    assert status == 'error' and ('262' in message or '229' in message)
    status, message = as_user('app_user',
                              "UPDATE dbo.employee SET account_status=N'正常' WHERE employee_id=-1")
    assert status == 'error' and '229' in message


# ---------- 参数化与输入边界 ----------

@pytest.mark.parametrize('field,value', [
    ('quantity', '0'), ('quantity', '-3'), ('quantity', 'abc'), ('quantity', '2.5'),
    ('product_id', '99999999'), ('product_id', 'x" OR 1=1 --'),
])
def test_invalid_order_payload_rejected_without_sql_error(client, login, stock, field, value):
    login('E002')
    token = _fresh_token(client)
    items = [{'product_id': stock['plain_product'], 'quantity': 1}]
    if field == 'quantity':
        items[0]['quantity'] = value
    else:
        items[0]['product_id'] = value
    response = client.post('/orders', json={'items': items}, headers={'X-CSRF-Token': token})
    assert response.status_code in (400, 409)
    body = response.get_json()
    assert body['error']['code'] in ('E1001', 'E3001', 'E4001')
    # 注入串与数据库内部信息不得出现在响应里。
    text = response.get_data(as_text=True)
    assert 'OR 1=1' not in text and 'SQL' not in text and 'Traceback' not in text


def test_customer_cannot_forge_member_id(client, login, stock):
    # 顾客下单的 member_id 永远取会话本人，忽略客户端提交值。
    login('13800000001')
    token = _fresh_token(client)
    response = client.post('/orders', json={
        'items': [{'product_id': stock['plain_product'], 'quantity': 1}],
        'member_id': 2,
    }, headers={'X-CSRF-Token': token})
    assert response.status_code == 201
    order_id = response.get_json()['data']['order_id']
    row = db.query_one('SELECT member_id FROM dbo.orders WHERE order_id=?', (order_id,))
    assert row['member_id'] == 1


def test_clerk_cannot_access_customer_history(client, login):
    login('E002')
    assert client.get('/my/orders').status_code == 403
