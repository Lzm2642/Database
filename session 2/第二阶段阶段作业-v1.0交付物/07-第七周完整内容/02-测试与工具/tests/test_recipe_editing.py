from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
import pytest
from app import db
from app.config import Config
from app.repositories import recipe_repo
from app.services import recipe_service as service, order_service
from app.services.operation_error import OperationError


def data(stock,items=None):
    pid=stock['plain_product']
    return {'version':service.editor(pid)['recipe_version'],'items':items if items is not None else [{'material_id':stock['plain'],'quantity':2}]}


def stored(stock):
    return db.query_all('SELECT * FROM dbo.recipe WHERE product_id=? ORDER BY material_id',(stock['plain_product'],))


def test_restricted_edit_changes_future_orders_not_old_holds(stock,actors,monkeypatch):
    db.execute('UPDATE dbo.inventory SET quantity=10 WHERE material_id=?',(stock['plain'],))
    with monkeypatch.context() as context:
        context.setattr(Config,'DB_EXECUTION_USER','app_user')
        pid=stock['plain_product'];manager=actors['manager']
        cart={'items':[{'product_id':pid,'quantity':1}]}
        old=order_service.create_order(actors['clerk'],cart)
        payload=data(stock,[{'material_id':stock['plain'],'quantity':2},{'material_id':stock['tea'],'quantity':1}])
        preview=service.change(manager,pid,payload)
        assert len(preview['changes'])==2
        assert stored(stock)[0]['quantity']==5
        assert service.change(manager,pid,payload,save=True)['changed']
        new=order_service.create_order(actors['clerk'],cart)
        assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(stock['plain'],))['quantity']==3
        assert order_service.cancel_order(manager,old['order_id'],'旧单按原配方恢复')['status']=='已取消'
        assert db.query_one('SELECT quantity FROM dbo.inventory WHERE material_id=?',(stock['plain'],))['quantity']==8
        holds=db.query_all("SELECT material_id,quantity FROM dbo.inventory_log WHERE order_id=? AND change_type=N'预扣'",(new['order_id'],))
        assert {r['material_id']:r['quantity'] for r in holds}=={stock['plain']:-2,stock['tea']:-1}
        # Removing a material is supported; saving identical data preserves recipe IDs.
        payload=data(stock)
        service.change(manager,pid,payload,save=True)
        before=stored(stock)
        assert service.change(manager,pid,data(stock),save=True)['changed'] is False
        assert stored(stock)==before and len(before)==1


def test_form_editor_preview_save_and_stale_version(stock,client,login,csrf):
    pid=stock['plain_product'];login('E001')
    page=client.get(f'/products/{pid}/edit').get_data(as_text=True)
    assert '每杯配方（中杯）' in page and '添加原料' in page
    body={'version':data(stock)['version'],'material_id':[stock['plain']],'quantity':['3.0'],'csrf_token':csrf()['X-CSRF-Token']}
    preview=client.post(f'/products/{pid}/recipe/preview',data=body)
    assert preview.status_code==200 and '确认保存配方' in preview.get_data(as_text=True)
    assert stored(stock)[0]['quantity']==5
    assert client.post(f'/products/{pid}/recipe',data=body).status_code==303
    assert stored(stock)[0]['quantity']==3
    assert client.post(f'/products/{pid}/recipe',data=body).status_code==409


@pytest.mark.parametrize('kind',['zero','negative','precision','nonfinite','duplicate','missing','empty'])
def test_bad_recipe_leaves_all_records_unchanged(stock,actors,snapshot,kind):
    payload=data(stock)
    if kind in ('zero','negative','precision','nonfinite'):
        payload['items'][0]['quantity']={'zero':0,'negative':-1,'precision':'1.05','nonfinite':'NaN'}[kind]
    if kind=='duplicate':payload['items']*=2
    if kind=='missing':payload['items'][0]['material_id']=2147483647
    if kind=='empty':payload['items']=[]
    before=snapshot();recipe=stored(stock)
    with pytest.raises(OperationError):service.change(actors['manager'],stock['plain_product'],payload,save=True)
    assert snapshot()==before and stored(stock)==recipe


@pytest.mark.parametrize('username',['E002','E003','13800000001'])
def test_recipe_permission_denied(stock,client,login,csrf,username):
    pid=stock['plain_product'];payload=data(stock);before=stored(stock)
    login(username)
    for suffix in ('recipe/preview','recipe'):
        assert client.post(f'/products/{pid}/{suffix}',json=payload,headers=csrf()).status_code==403
    assert stored(stock)==before


def test_csrf_and_transaction_failure(stock,actors,client,login,monkeypatch):
    pid=stock['plain_product'];payload=data(stock);before=stored(stock)
    assert client.post(f'/products/{pid}/recipe',json=payload).status_code==401
    login('E001')
    assert client.post(f'/products/{pid}/recipe',json=payload).status_code==403
    original=recipe_repo.replace
    def fail(*args):
        original(*args)
        raise OperationError('E5003','故障注入',500)
    monkeypatch.setattr(recipe_repo,'replace',fail)
    with pytest.raises(OperationError):service.change(actors['manager'],pid,payload,save=True)
    assert stored(stock)==before


def test_two_editors_do_not_overwrite_each_other(stock,actors):
    payload=data(stock);barrier=Barrier(2)
    def save(amount):
        body={**payload,'items':[{'material_id':stock['plain'],'quantity':amount}]}
        barrier.wait(timeout=10)
        try:return service.change(actors['manager'],stock['plain_product'],body,save=True)['changed']
        except OperationError as error:return error.status
    with ThreadPoolExecutor(max_workers=2) as pool:results=list(pool.map(save,(2,3)))
    assert results.count(True)==1 and results.count(409)==1
