from __future__ import annotations

import sys
import os
import re
import tempfile
import uuid
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from app import create_app
from app import db
from app.config import Config


@pytest.fixture(scope='session',autouse=True)
def safe_test_database():
    target = os.environ.get('W2_TEST_DATABASE','')
    if not re.fullmatch(r'HeyTeaStoreDB_W2Test_[0-9a-f]{12}',target):
        pytest.exit('拒绝写入：请通过 tools/verify_second_relay.py 创建独立测试库',returncode=2)
    actual = db.query_one('SELECT DB_NAME() AS name')[ 'name' ]
    if actual != target:
        pytest.exit('连接目标与专用测试库不一致',returncode=2)
    audit_enabled = os.environ.get('W11_VERIFY_INVENTORY_AUDIT') == '1'
    # 第 11 周整合验证：trigger.sql 全量（库存审计 + 订单完成）已装入，
    # 表数 20（19 业务表 + inventory_audit），启用触发器 5 个
    # （v1.0 三个 + trg_inventory_audit + trg_orders_complete_guard）。
    week11_final = os.environ.get('W11_VERIFY_WEEK11') == '1'
    expected_tables = 19 + int(audit_enabled or week11_final)
    # 两个入口都安装合并后的 trigger.sql，均包含两个新增触发器。
    expected_triggers = 3 + 2 * int(audit_enabled or week11_final)
    assert db.query_one('SELECT COUNT(*) AS n FROM sys.tables WHERE is_ms_shipped=0')['n'] == expected_tables
    assert db.query_one('SELECT COUNT(*) AS n FROM sys.triggers WHERE is_disabled=0')['n'] == expected_triggers
    if audit_enabled or week11_final:
        assert db.query_one("SELECT OBJECT_ID('dbo.inventory_audit') AS id")['id']
        assert db.query_one("SELECT OBJECT_ID('dbo.trg_inventory_audit') AS id")['id']
    if audit_enabled or week11_final:
        assert db.query_one("SELECT OBJECT_ID('dbo.trg_orders_complete_guard') AS id")['id']


@pytest.fixture()
def stock():
    token = uuid.uuid4().hex[:8]
    start_order = db.query_one('SELECT MAX(order_id) AS n FROM dbo.orders')['n']
    materials, products = [], []
    try:
        with db.transaction() as cur:
            for label in ('tea','cheese','plain'):
                cur.execute('''SET NOCOUNT ON; DECLARE @new TABLE(id int);
                    INSERT dbo.material(material_code,material_name,unit,cost_price)
                    OUTPUT INSERTED.material_id INTO @new VALUES(?,?,N'克',1); SELECT id FROM @new;''', ('W2-'+token+'-'+label,'测试'+label))
                materials.append(cur.fetchone()[0])
            for label,price in [('batch',25),('plain',18)]:
                cur.execute('''INSERT dbo.product(product_code,product_name,category_id,price,status)
                    OUTPUT INSERTED.product_id VALUES(?,?,1,?,N'在售')''', ('W2-'+token+'-'+label,'测试'+label,price))
                products.append(cur.fetchone()[0])
            tea,cheese,plain = materials
            batch_product,plain_product = products
            cur.execute('INSERT dbo.recipe(product_id,material_id,quantity) VALUES(?,?,6),(?,?,30),(?,?,5)',
                        (batch_product,tea,batch_product,cheese,plain_product,plain))
            for mid,label,small,large in [(tea,'tea',4,16),(cheese,'cheese',20,80)]:
                for i,value in enumerate((small,large)):
                    cur.execute('''INSERT dbo.material_batch(material_id,batch_no,in_quantity,remaining_quantity,in_time,expire_time)
                        VALUES(?,?,?,?,DATEADD(minute,-1,GETDATE()),DATEADD(minute,?,GETDATE()))''',
                        (mid,'W2-'+token+'-'+label+str(i),value,value,60+i*60))
                cur.execute('UPDATE dbo.inventory SET quantity=? WHERE material_id=?', (small+large,mid))
            cur.execute('UPDATE dbo.inventory SET quantity=5 WHERE material_id=?', (plain,))
        batches = db.query_all('SELECT * FROM dbo.material_batch WHERE material_id IN (?,?) ORDER BY material_id,expire_time', materials[:2])
        yield {'tea':tea,'cheese':cheese,'plain':plain,'batch_product':batch_product,'plain_product':plain_product,'batches':batches}
    finally:
        # Only freshly created data in the guarded disposable database is removed.
        with db.transaction() as cur:
            cur.execute('DELETE FROM dbo.inventory_log WHERE order_id>?', (start_order,))
            cur.execute('DELETE FROM dbo.order_item WHERE order_id>?', (start_order,))
            cur.execute('DELETE FROM dbo.orders WHERE order_id>?', (start_order,))
            for pid in products:
                cur.execute('DELETE FROM dbo.product_spec_price WHERE product_id=?',(pid,))
                cur.execute('DELETE FROM dbo.recipe WHERE product_id=?',(pid,))
                cur.execute('DELETE FROM dbo.product WHERE product_id=?',(pid,))
            for mid in materials:
                cur.execute('DELETE FROM dbo.inventory_log WHERE material_id=?',(mid,))
                cur.execute('DELETE FROM dbo.material_batch WHERE material_id=?',(mid,))
                cur.execute('DELETE FROM dbo.inventory WHERE material_id=?',(mid,))
                cur.execute('DELETE FROM dbo.material WHERE material_id=?',(mid,))


@pytest.fixture()
def actors():
    from app.services.auth_service import authenticate
    return {role:authenticate(username,'Demo@123') for role,username in
            [('clerk','E002'),('manager','E001'),('stockkeeper','E003'),('customer','13800000001')]}


@pytest.fixture()
def snapshot():
    def capture():
        return {table:db.query_one('SELECT COUNT_BIG(*) AS n,CHECKSUM_AGG(BINARY_CHECKSUM(*)) AS hash FROM dbo.['+table+']')
                for table in ('orders','order_item','inventory','material_batch','inventory_log')}
    return capture


@pytest.fixture()
def csrf(client):
    def token():
        client.get('/')
        with client.session_transaction() as sess:
            return {'X-CSRF-Token':sess['operation_csrf']}
    return token


@pytest.fixture()
def app():
    # 第 3 棒：测试日志写到系统临时目录，避免污染仓库工作区。
    class TestConfig(Config):
        LOG_FILE = os.path.join(tempfile.gettempdir(), "w2-test-app.log")

    application = create_app(TestConfig)
    application.config.update(TESTING=True, SECRET_KEY="test-secret")
    return application


@pytest.fixture()
def client(app):
    return app.test_client()


@pytest.fixture()
def login(client):
    def _session_token():
        client.get('/login')
        with client.session_transaction() as sess:
            return sess.get('operation_csrf', '')

    def _login(username: str = "E001", password: str = "Demo@123"):
        # 第 3 棒：登录/退出均校验 CSRF；先取页面令牌再提交表单。
        token = _session_token()
        client.post('/logout', data={'csrf_token': token})
        token = _session_token()  # 登出清空会话，重新取令牌
        return client.post(
            "/login",
            data={"username": username, "password": password, "csrf_token": token},
            follow_redirects=True,
        )

    return _login
