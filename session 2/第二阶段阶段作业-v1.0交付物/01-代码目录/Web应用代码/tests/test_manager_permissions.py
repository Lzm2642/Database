from datetime import timedelta
import uuid
from app import db
from app.config import Config


def test_manager_inherits_employee_workflows_under_restricted_identity(stock,client,login,csrf,monkeypatch):
    with monkeypatch.context() as context:
        context.setattr(Config,'DB_EXECUTION_USER','app_user')
        login('E001')
        for path in ('/orders/new',f"/inventory/{stock['tea']}"):
            assert client.get(path).status_code==200
        page=client.get('/').get_data(as_text=True)
        assert '开始点单' in page
        detail=client.get(f"/inventory/{stock['tea']}").get_data(as_text=True)
        assert '新批次入库' in detail and '盘点调整' in detail
        expiry=(db.query_one('SELECT GETDATE() AS now')['now']+timedelta(days=2)).strftime('%Y-%m-%dT%H:%M')
        response=client.post(f"/inventory/{stock['tea']}/batches",json={
            'batch_no':'MGR-'+uuid.uuid4().hex[:12],'quantity':10,'expire_time':expiry},headers=csrf())
        assert response.status_code==201,response.get_json()
        assert client.post(f"/inventory/{stock['plain']}/adjust",json={'delta':5,'reason':'店长盘点'},headers=csrf()).status_code==200
        response=client.post('/orders',json={'items':[{'product_id':stock['plain_product'],'quantity':1}]},headers=csrf())
        assert response.status_code==201,response.get_json()
        oid=response.get_json()['data']['order_id']
        item=db.query_one('SELECT order_item_id FROM dbo.order_item WHERE order_id=?',(oid,))['order_item_id']
        temperature=db.query_one("SELECT option_id FROM dbo.[option] WHERE option_name=N'热'")['option_id']
        assert '修改温度' in client.get(f'/orders/{oid}').get_data(as_text=True)
        assert client.post(f'/orders/{oid}/items/{item}/customization',json={'temperature_option_id':temperature},headers=csrf()).status_code==200
        assert client.post(f'/orders/{oid}/start',json={},headers=csrf()).status_code==200
        assert client.post(f'/orders/{oid}/complete',json={},headers=csrf()).status_code==200
        # Employee privilege inheritance does not impersonate a customer account.
        assert client.get('/my/orders').status_code==403


def test_clerk_cannot_receive_or_adjust_and_stockkeeper_cannot_order(stock,client,login,csrf,snapshot):
    before=snapshot()
    login('E002')
    assert client.post(f"/inventory/{stock['tea']}/batches",json={},headers=csrf()).status_code==403
    assert client.post(f"/inventory/{stock['plain']}/adjust",json={'delta':1,'reason':'越权'},headers=csrf()).status_code==403
    login('E003')
    assert client.get('/orders/new').status_code==403
    assert client.post('/orders',json={'items':[{'product_id':stock['plain_product'],'quantity':1}]},headers=csrf()).status_code==403
    assert snapshot()==before
