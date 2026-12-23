from decimal import Decimal

import pytest

from app import db
from app.services import order_service


def sales_report(start, end):
    with db.transaction() as cursor:
        cursor.execute("EXEC dbo.sp_sales_statistics @start_date=?, @end_date=?", (start, end))
        total = tuple(cursor.fetchone())
        assert cursor.nextset()
        products = [tuple(row) for row in cursor.fetchall()]
    return total, products


@pytest.mark.parametrize(
    "start,end,orders,cups,amount,discount,paid,products",
    [
        # 历史订单无折扣：优惠 0，实收 = 折前（口径定案见《交接记录.md》§九）
        ("2026-09-01", "2026-09-30", 37, 83, "2432.00", "0.00", "2432.00", 11),
        ("2026-09-21", "2026-09-21", 6, 9, "242.00", "0.00", "242.00", 7),
        ("2000-01-01", "2000-01-02", 0, 0, "0.00", "0.00", "0.00", 0),
    ],
)
def test_sales_baseline_and_function_agree(start, end, orders, cups, amount, discount, paid, products):
    total, details = sales_report(start, end)
    assert total == (orders, cups, Decimal(amount), Decimal(discount), Decimal(paid))
    assert len(details) == products
    rows = db.query_all(
        "SELECT * FROM dbo.fn_sales_summary(?, ?) ORDER BY 商品编号", (start, end)
    )
    assert [tuple(row.values()) for row in rows] == details


@pytest.mark.parametrize("start,end", [(None, "2026-09-30"), ("2026-09-30", None),
                                      ("2026-09-30", "2026-09-01")])
def test_sales_summary_invalid_dates_return_no_rows(start, end):
    assert db.query_all("SELECT * FROM dbo.fn_sales_summary(?, ?)", (start, end)) == []


def test_sales_empty_order_keeps_both_result_sets():
    today = db.query_one("SELECT CAST(GETDATE() AS DATE) AS today")["today"]
    before, details_before = sales_report(today, today)
    try:
        db.execute(
            "INSERT dbo.orders(order_no,pickup_no,source) VALUES(?,?,N'到店')",
            ("W11-SALES-EMPTY", "R9-999"),
        )
        after, details_after = sales_report(today, today)
        assert after == (before[0] + 1, *before[1:])
        assert details_after == details_before
    finally:
        db.execute("DELETE dbo.orders WHERE order_no=?", ("W11-SALES-EMPTY",))


def test_mixed_member_order_amount_reconciliation(stock, actors, record_property):
    before = db.query_one("SELECT CAST(GETDATE() AS DATE) AS today")["today"]
    total_before = sales_report(before, before)[0]
    orders = order_service.create_order(actors["clerk"], {
        "member_id": 1,
        "items": [
            {"product_id": stock["plain_product"], "quantity": 1},
            {"product_id": stock["batch_product"], "quantity": 1},
        ],
    })
    row = db.query_one(
        """SELECT CAST(order_time AS DATE) AS sale_date, original_amount, discount_amount, amount
           FROM dbo.orders WHERE order_id=?""",
        (orders["order_id"],),
    )
    order_lines = db.query_all(
        """SELECT p.product_code, i.quantity * i.unit_price AS line_amount
           FROM dbo.order_item i JOIN dbo.product p ON p.product_id=i.product_id
           WHERE i.order_id=?""",
        (orders["order_id"],),
    )
    assert row["sale_date"] >= before
    assert (row["original_amount"], row["discount_amount"], row["amount"]) == (
        Decimal("43.00"), Decimal("2.15"), Decimal("40.85")
    )
    # 结果集 1 口径定案：当日差额 = 折前 43.00 / 优惠 2.15 / 实收 40.85
    total_after = sales_report(row["sale_date"], row["sale_date"])[0]
    assert (total_after[1] - total_before[1], total_after[2] - total_before[2],
            total_after[3] - total_before[3], total_after[4] - total_before[4]) == (
        Decimal("2"), Decimal("43.00"), Decimal("2.15"), Decimal("40.85"))
    _, report = sales_report(row["sale_date"], row["sale_date"])
    selected_codes = {line["product_code"] for line in order_lines}
    procedure_amount = sum(entry[3] for entry in report if entry[0] in selected_codes)
    summary = db.query_all(
        """SELECT s.销售金额 AS amount FROM dbo.fn_sales_summary(?, ?) AS s
           WHERE s.商品编号 IN (?, ?)""",
        (row["sale_date"], row["sale_date"], *sorted(selected_codes)),
    )
    summary_amount = sum(entry["amount"] for entry in summary)
    assert len(summary) == 2 and procedure_amount == summary_amount
    record_property("original_amount", str(row["original_amount"]))
    record_property("discount_amount", str(row["discount_amount"]))
    record_property("paid_amount", str(row["amount"]))
    record_property("order_item_amount", str(sum(line["line_amount"] for line in order_lines)))
    record_property("sales_report_amount", str(procedure_amount))
