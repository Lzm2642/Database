"""Week10 折扣链路回归：页面只传会员/原价/分类，折扣下沉到数据库。

规则（D1 冻结）：非会员 1.00；会员且原价 < 100 → 0.95；会员且原价 >= 100 → 0.90。
订单级折扣：orders.original_amount / discount_rate / discount_amount 三列快照。
"""
from decimal import Decimal

import pytest

from app import db
from app.services import order_service as service
from app.services.operation_error import OperationError


def cart(stock, batch=False, count=1, **extra):
    return {'items': [{'product_id': stock['batch_product' if batch else 'plain_product'], 'quantity': count}], **extra}


def stored(order_id):
    return db.query_one('SELECT * FROM dbo.orders WHERE order_id=?', (order_id,))


def test_clerk_non_member_order_has_no_discount(stock, actors):
    result = service.create_order(actors['clerk'], cart(stock))
    assert result['amount'] == '18.00'
    assert result['original_amount'] == '18.00'
    assert result['discount_rate'] == '1.00'
    assert result['discount_amount'] == '0.00'
    row = stored(result['order_id'])
    assert row['amount'] == Decimal('18.00')
    assert row['original_amount'] == Decimal('18.00')
    assert row['discount_rate'] == Decimal('1.00')
    assert row['discount_amount'] == Decimal('0.00')


def test_member_order_below_100_gets_95_discount(stock, actors):
    result = service.create_order(actors['clerk'], cart(stock, member_id=1))
    assert result['amount'] == '17.10' and result['original_amount'] == '18.00'
    assert result['discount_rate'] == '0.95' and result['discount_amount'] == '0.90'
    row = stored(result['order_id'])
    assert row['amount'] == Decimal('17.10')
    assert row['original_amount'] == Decimal('18.00')
    assert row['discount_rate'] == Decimal('0.95')
    assert row['discount_amount'] == Decimal('0.90')
    detail = service.get_order_detail(result['order_id'])
    assert detail['order']['original_amount'] == Decimal('18.00')
    assert detail['order']['discount_rate'] == Decimal('0.95')
    assert detail['order']['discount_amount'] == Decimal('0.90')


def test_member_order_at_100_or_more_gets_90_discount(stock, actors):
    # 原价 108（18×6）：plain 原料 5 克/杯，库存抬到 30。
    db.execute('UPDATE dbo.inventory SET quantity=30 WHERE material_id=?', (stock['plain'],))
    result = service.create_order(actors['clerk'], cart(stock, count=6, member_id=1))
    assert result['amount'] == '97.20' and result['original_amount'] == '108.00'
    assert result['discount_rate'] == '0.90' and result['discount_amount'] == '10.80'
    row = stored(result['order_id'])
    assert row['amount'] + row['discount_amount'] == row['original_amount']
    assert row['discount_rate'] == Decimal('0.90') and row['amount'] == Decimal('97.20')


def test_customer_order_applies_own_member_discount(stock, actors):
    result = service.create_order(actors['customer'], cart(stock))
    assert result['amount'] == '17.10'
    assert result['discount_rate'] == '0.95' and result['discount_amount'] == '0.90'
    row = stored(result['order_id'])
    assert row['member_id'] == actors['customer'].member_id
    assert row['amount'] == Decimal('17.10') and row['original_amount'] == Decimal('18.00')


def test_clerk_unknown_member_rejected_without_write(stock, actors, snapshot):
    before = snapshot()
    with pytest.raises(OperationError) as error:
        service.create_order(actors['clerk'], cart(stock, member_id=999999))
    assert error.value.code == 'E1001' and snapshot() == before


def test_result_page_shows_discount_breakdown(stock, client, login, csrf):
    login('13800000001')
    response = client.post('/orders', json=cart(stock), headers=csrf())
    assert response.status_code == 201, response.get_json()
    oid = response.get_json()['data']['order_id']
    page = client.get('/my/order/result/' + str(oid))
    assert page.status_code == 200
    text = page.get_data(as_text=True)
    assert '17.10' in text and '原价' in text and '会员折扣' in text
    assert '0.95' in text and '0.90' in text


def test_order_detail_page_shows_discount_breakdown(stock, client, login, csrf):
    login('13800000001')
    response = client.post('/orders', json=cart(stock), headers=csrf())
    assert response.status_code == 201, response.get_json()
    oid = response.get_json()['data']['order_id']
    login('E002')
    page = client.get('/orders/' + str(oid))
    assert page.status_code == 200
    text = page.get_data(as_text=True)
    assert '原价金额' in text and '会员折扣' in text and '优惠金额' in text
