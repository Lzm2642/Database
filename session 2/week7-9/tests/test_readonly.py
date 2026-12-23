from __future__ import annotations

from app import db


def test_clerk_can_view_orders_and_inventory(client, login):
    login("E002")

    expected_orders = db.query_one("SELECT COUNT(*) AS n FROM dbo.orders")["n"]
    body = client.get("/orders").get_data(as_text=True)
    assert f"共 {expected_orders} 条" in body
    assert "20260927002" in body

    expected_inventory = db.query_one("SELECT COUNT(*) AS n FROM dbo.inventory")["n"]
    body = client.get("/inventory").get_data(as_text=True)
    assert f"共 {expected_inventory} 条" in body
    assert "M001" in body


def test_order_detail_shows_items(client, login):
    login("E002")
    response = client.get("/orders/1")
    body = response.get_data(as_text=True)
    assert response.status_code == 200
    assert "20260921001" in body
    assert "订单明细" in body
    assert "芝芝莓莓" in body


def test_stockkeeper_can_view_inventory_but_not_orders(client, login):
    login("E003")
    assert client.get("/inventory").status_code == 200
    assert client.get("/orders").status_code == 403


def test_customer_can_view_products_but_not_orders_or_inventory(client, login):
    login("13800000001")
    assert client.get("/products").status_code == 200
    assert client.get("/orders").status_code == 403
    assert client.get("/inventory").status_code == 403


def test_anonymous_is_redirected_to_login(client):
    response = client.get("/products")
    assert response.status_code == 302
    assert "/login" in response.headers["Location"]
