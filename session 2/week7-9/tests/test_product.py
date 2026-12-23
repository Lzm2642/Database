from __future__ import annotations

import uuid
from decimal import Decimal

import pytest

from app import db

CODE_PREFIX = "TST-"


@pytest.fixture(autouse=True)
def cleanup_test_products():
    db.execute("DELETE FROM dbo.product WHERE product_code LIKE ?", (f"{CODE_PREFIX}%",))
    yield
    db.execute("DELETE FROM dbo.product WHERE product_code LIKE ?", (f"{CODE_PREFIX}%",))


def make_code() -> str:
    return f"{CODE_PREFIX}{uuid.uuid4().hex[:8].upper()}"


def payload(code: str, **overrides) -> dict[str, str]:
    data = {
        "product_code": code,
        "product_name": "测试饮品",
        "category_id": "1",
        "price": "12.50",
        "status": "在售",
        "description": "自动化测试商品",
    }
    data.update(overrides)
    return data


def csrf_data(client) -> dict[str, str]:
    # 第 3 棒：商品写接口启用 CSRF 校验，先取会话令牌随表单提交。
    client.get("/")
    with client.session_transaction() as sess:
        return {"csrf_token": sess.get("operation_csrf", "")}


def create_product(client, code: str, **overrides) -> int:
    response = client.post(
        "/products/new",
        data={**payload(code, **overrides), **csrf_data(client)},
        follow_redirects=True,
    )
    assert "商品已创建" in response.get_data(as_text=True)
    row = db.query_one("SELECT product_id FROM dbo.product WHERE product_code = ?", (code,))
    assert row is not None
    return int(row["product_id"])


def test_product_list_visible_to_clerk(client, login):
    login("E002")
    response = client.get("/products")
    body = response.get_data(as_text=True)
    assert response.status_code == 200
    assert "P001" in body
    assert "芝芝莓莓" in body


def test_keyword_filter(client, login):
    login("E002")
    body = client.get("/products?keyword=芝芝").get_data(as_text=True)
    assert "芝芝莓莓" in body
    # 分类筛选下拉会列出第 12 周新增的分类名（含「多肉葡萄系列」），
    # 整页断言会把分类名误判成商品命中，因此只比对商品名链接。
    assert ">多肉葡萄</a>" not in body


def test_category_filter(client, login):
    login("E002")
    body = client.get("/products?category_id=1").get_data(as_text=True)
    assert "芝芝绿妍" in body
    assert "芝芝莓莓" not in body


def test_status_filter(client, login):
    login("E002")
    expected = db.query_one("SELECT COUNT(*) AS n FROM dbo.product WHERE status = ?", ("下架",))["n"]
    body = client.get("/products?status=下架").get_data(as_text=True)
    assert f"共 {expected} 条" in body


def test_product_detail(client, login):
    login("E002")
    response = client.get("/products/1")
    body = response.get_data(as_text=True)
    assert response.status_code == 200
    assert "P001" in body
    assert "芝芝莓莓" in body
    assert "规格加价" in body
    assert "配方" in body


def test_manager_create_product(client, login):
    login("E001")
    code = make_code()
    product_id = create_product(client, code)
    row = db.query_one(
        "SELECT product_code, product_name, price, status FROM dbo.product WHERE product_id = ?",
        (product_id,),
    )
    assert row["product_code"] == code
    assert row["product_name"] == "测试饮品"
    assert row["price"] == Decimal("12.50")
    assert row["status"] == "在售"


def test_duplicate_code_rejected(client, login):
    login("E001")
    code = make_code()
    create_product(client, code)
    response = client.post(
        "/products/new", data={**payload(code), **csrf_data(client)}, follow_redirects=True
    )
    body = response.get_data(as_text=True)
    assert "商品编码已存在" in body
    count = db.query_one("SELECT COUNT(*) AS n FROM dbo.product WHERE product_code = ?", (code,))["n"]
    assert count == 1


def test_invalid_price_rejected(client, login):
    login("E001")
    code = make_code()
    response = client.post(
        "/products/new", data={**payload(code, price="0"), **csrf_data(client)}, follow_redirects=True
    )
    body = response.get_data(as_text=True)
    assert "价格必须大于 0" in body
    row = db.query_one("SELECT 1 AS found FROM dbo.product WHERE product_code = ?", (code,))
    assert row is None


def test_clerk_cannot_create_product(client, login):
    login("E002")
    code = make_code()
    # 带合法 CSRF 令牌：403 来自角色校验而非 CSRF，语义保持「店员无权创建商品」。
    response = client.post("/products/new", data={**payload(code), **csrf_data(client)})
    assert response.status_code == 403
    row = db.query_one("SELECT 1 AS found FROM dbo.product WHERE product_code = ?", (code,))
    assert row is None


def test_manager_update_product(client, login):
    login("E001")
    code = make_code()
    product_id = create_product(client, code)
    response = client.post(
        f"/products/{product_id}/edit",
        data={
            **payload(
                code,
                product_name="测试饮品改名",
                category_id="2",
                price="18.80",
                status="下架",
                description="修改后的描述",
            ),
            **csrf_data(client),
        },
        follow_redirects=True,
    )
    body = response.get_data(as_text=True)
    assert "商品已更新" in body
    row = db.query_one(
        "SELECT product_name, category_id, price, status, description FROM dbo.product WHERE product_id = ?",
        (product_id,),
    )
    assert row["product_name"] == "测试饮品改名"
    assert row["category_id"] == 2
    assert row["price"] == Decimal("18.80")
    assert row["status"] == "下架"
    assert row["description"] == "修改后的描述"


def test_manager_toggle_status(client, login):
    login("E001")
    code = make_code()
    product_id = create_product(client, code)

    client.post(
        f"/products/{product_id}/status", data=csrf_data(client), follow_redirects=True
    )
    row = db.query_one("SELECT status FROM dbo.product WHERE product_id = ?", (product_id,))
    assert row["status"] == "下架"

    client.post(
        f"/products/{product_id}/status", data=csrf_data(client), follow_redirects=True
    )
    row = db.query_one("SELECT status FROM dbo.product WHERE product_id = ?", (product_id,))
    assert row["status"] == "在售"


def test_missing_product_returns_404(client, login):
    login("E002")
    response = client.get("/products/999999")
    assert response.status_code == 404


@pytest.mark.parametrize('price',['NaN','sNaN','Infinity','-Infinity'])
def test_nonfinite_price_rejected_without_creating_product(client,login,snapshot,price):
    login('E001');code=make_code();token=csrf_data(client);before=snapshot()
    response=client.post('/products/new',data={**payload(code,price=price),**token})
    assert response.status_code==200
    assert '价格必须是有限数字' in response.get_data(as_text=True)
    assert db.query_one('SELECT product_id FROM dbo.product WHERE product_code=?',(code,)) is None
    assert snapshot()==before
