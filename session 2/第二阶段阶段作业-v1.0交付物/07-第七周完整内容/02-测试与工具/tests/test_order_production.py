from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

import pytest

from app import db
from app.services import order_service as service
from app.services.operation_error import OperationError


def create(stock, actors):
    return service.create_order(actors['clerk'], {
        'items': [{'product_id': stock['plain_product'], 'quantity': 1}]
    })['order_id']


def stored(oid):
    return db.query_one('SELECT * FROM dbo.orders WHERE order_id=?', (oid,))


@pytest.mark.parametrize('username', ['E002', 'E001'])
def test_form_lifecycle_and_no_second_stock_deduction(stock, actors, client, login, csrf, snapshot, username):
    oid = create(stock, actors)
    login(username)
    before = snapshot()
    page = client.get(f'/orders/{oid}').get_data(as_text=True)
    assert '开始制作</button>' in page and '制作完成</button>' not in page
    assert client.post(f'/orders/{oid}/start', data={'csrf_token': csrf()['X-CSRF-Token']}).status_code == 303
    started = stored(oid)
    assert started['status'] == '制作中' and started['make_start_time'] and started['finish_time'] is None
    page = client.get(f'/orders/{oid}').get_data(as_text=True)
    assert '制作完成</button>' in page and '开始制作</button>' not in page
    assert service.advance_order(actors['clerk'], oid, 'start')['already_applied'] is True
    assert stored(oid)['make_start_time'] == started['make_start_time']
    assert client.post(f'/orders/{oid}/complete', json={}, headers=csrf()).status_code == 200
    completed = stored(oid)
    assert completed['status'] == '已完成'
    assert completed['finish_time'] >= completed['make_start_time']
    assert completed['pickup_time'] is None
    assert service.advance_order(actors['manager'], oid, 'complete')['already_applied'] is True
    assert stored(oid)['finish_time'] == completed['finish_time']
    page = client.get(f'/orders/{oid}').get_data(as_text=True)
    assert '开始制作</button>' not in page and '制作完成</button>' not in page
    after = snapshot()
    for table in ('order_item', 'inventory', 'material_batch', 'inventory_log'):
        assert before[table] == after[table]


@pytest.mark.parametrize('state,action', [
    ('排队中', 'complete'), ('已取消', 'start'), ('已取消', 'complete'), ('已完成', 'start'),
    ('bad_queue', 'start'), ('bad_making', 'complete'), ('bad_done', 'complete'), ('future', 'complete')
])
def test_invalid_transition_leaves_everything_unchanged(stock, actors, snapshot, state, action):
    oid = create(stock, actors)
    if state == '已取消':
        service.cancel_order(actors['clerk'], oid, '测试取消后不能制作')
    elif state == 'bad_queue':
        db.execute('UPDATE dbo.orders SET make_start_time=GETDATE() WHERE order_id=?', (oid,))
    elif state in ('bad_making', 'future'):
        db.execute("UPDATE dbo.orders SET status=N'制作中',make_start_time=CASE WHEN ?='future' THEN DATEADD(day,1,GETDATE()) ELSE NULL END WHERE order_id=?", (state, oid))
    else:
        db.execute('UPDATE dbo.orders SET status=? WHERE order_id=?', ('已完成' if state == 'bad_done' else state, oid))
    before = snapshot()
    with pytest.raises(OperationError) as error:
        service.advance_order(actors['clerk'], oid, action)
    assert error.value.status == 409
    assert snapshot() == before


@pytest.mark.parametrize('action', ['start', 'complete'])
def test_permissions_csrf_and_not_found(stock, actors, client, login, csrf, snapshot, action):
    oid = create(stock, actors)
    path = f'/orders/{oid}/{action}'
    before = snapshot()
    assert client.post(path, json={}).status_code == 401
    for username in ('E003', '13800000001'):
        login(username)
        assert client.post(path, json={}, headers=csrf()).status_code == 403
    login('E002')
    assert client.post(path, json={}).status_code == 403
    assert client.post(f'/orders/2147483647/{action}', json={}, headers=csrf()).status_code == 404
    assert snapshot() == before


@pytest.mark.parametrize('action', ['start', 'complete'])
def test_concurrent_duplicate_updates_once(stock, actors, action):
    oid = create(stock, actors)
    if action == 'complete':
        service.advance_order(actors['clerk'], oid, 'start')
    barrier = Barrier(2)
    def submit(_):
        barrier.wait(timeout=10)
        return service.advance_order(actors['clerk'], oid, action)
    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(submit, range(2)))
    assert sorted(r['already_applied'] for r in results) == [False, True]


def test_started_order_cannot_be_cancelled_or_edited(stock, actors, snapshot):
    oid = create(stock, actors)
    service.advance_order(actors['clerk'], oid, 'start')
    before = snapshot()
    for operation in (
        lambda: service.cancel_order(actors['clerk'], oid, '不能取消'),
        lambda: service.update_order_remark(actors['manager'], oid, '不能修改'),
    ):
        with pytest.raises(OperationError) as error:
            operation()
        assert error.value.status == 409
    assert snapshot() == before
