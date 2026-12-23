import pytest

from app import db
from app.services import inventory_service, order_service
from app.services.operation_error import OperationError


def audit_rows(material_id):
    return db.query_all(
        """SELECT quantity_before,quantity_after,delta,employee_id,source
           FROM dbo.inventory_audit WHERE material_id=? ORDER BY audit_id""",
        (material_id,),
    )


@pytest.fixture(autouse=True)
def requires_audit_schema():
    if not db.query_one("SELECT OBJECT_ID('dbo.inventory_audit') AS id")["id"]:
        pytest.skip("需要第11周库存审计脚本")


def test_adjustment_attributes_employee_and_source(stock, actors):
    inventory_service.adjust_inventory(
        actors["stockkeeper"], stock["plain"], {"delta": 1, "reason": "审计"}
    )
    row = audit_rows(stock["plain"])[-1]
    assert (row["quantity_before"], row["quantity_after"], row["delta"]) == (5, 6, 1)
    assert row["employee_id"] == actors["stockkeeper"].employee_id
    assert row["source"] == "sp_inventory_adjust"
    # A separate direct SQL connection must not inherit the previous employee.
    db.execute("UPDATE dbo.inventory SET quantity=quantity WHERE material_id=?", (stock["plain"],))
    assert audit_rows(stock["plain"])[-1]["employee_id"] is None


def test_order_cancel_and_customer_inventory_audit(stock, actors):
    result = order_service.create_order(actors["clerk"], {
        "items": [{"product_id": stock["plain_product"], "quantity": 1}],
    })
    row = audit_rows(stock["plain"])[-1]
    assert row["delta"] == -5 and row["employee_id"] == actors["clerk"].employee_id
    assert row["source"] == "Web应用"
    order_service.cancel_order(actors["manager"], result["order_id"], "测试")
    assert audit_rows(stock["plain"])[-1]["employee_id"] == actors["manager"].employee_id
    order_service.create_order(actors["customer"], {
        "items": [{"product_id": stock["plain_product"], "quantity": 1}],
    })
    row = audit_rows(stock["plain"])[-1]
    assert row["employee_id"] is None and row["source"] == "Web应用"


def test_failed_operation_rolls_back_audit(stock, actors, monkeypatch):
    from app.repositories import inventory_repo

    before = audit_rows(stock["plain"])
    original = inventory_repo.adjust_inventory

    def fail(*args, **kwargs):
        original(*args, **kwargs)
        raise OperationError("E5001", "测试回滚", 503)

    monkeypatch.setattr(inventory_repo, "adjust_inventory", fail)
    with pytest.raises(OperationError):
        inventory_service.adjust_inventory(
            actors["stockkeeper"], stock["plain"], {"delta": 1, "reason": "测试"}
        )
    assert audit_rows(stock["plain"]) == before
