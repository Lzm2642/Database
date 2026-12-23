"""Week 15 source checks. Requires pyodbc but does not connect to any database."""
import tempfile
import unittest
from collections import Counter
from decimal import Decimal
from pathlib import Path

import generate_history as gen
import load_history as loader


class HistoryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.meta, cls.tables = loader.read_csvs(gen.ROOT / "data")

    def test_reproducible(self):
        with tempfile.TemporaryDirectory() as tmp:
            fresh = gen.export(Path(tmp))
            self.assertEqual(fresh["files"], self.meta["files"])
            path = Path(tmp) / "history_orders.csv"
            path.write_bytes(path.read_bytes()[:-1])
            with self.assertRaises(ValueError):
                loader.read_csvs(Path(tmp))

    def test_order_fields(self):
        ids = set()
        numbers = set()
        for oid, number, member, source, amount, status, ts, original, rate, discount in self.tables["orders"]:
            self.assertNotIn(oid, ids)
            self.assertNotIn(number, numbers)
            ids.add(oid)
            numbers.add(number)
            self.assertTrue(number.startswith(ts[:10].replace("-", "")))
            self.assertIn(source, {"到店", "外卖"})
            self.assertIn(status, {"已完成", "已取消"})
            self.assertEqual(Decimal(original) * Decimal(rate), Decimal(amount))
            self.assertEqual(Decimal(original) - Decimal(discount), Decimal(amount))
            self.assertFalse(member)
        units = Counter()
        seen = set()
        for oid, pid, qty, price in self.tables["order_items"]:
            self.assertIn(oid, ids)
            self.assertNotIn((oid, pid), seen)
            seen.add((oid, pid))
            self.assertIn(int(qty), range(1, 5))
            self.assertEqual(price, self.tables["product"][int(pid) - 1][4])
            units[oid] += int(qty)
        self.assertEqual(ids, set(units))
        self.assertLessEqual(max(units.values()), 4)

    def test_calendar_and_cancellation(self):
        qty, counts, amounts, cancelled = loader.aggregate(self.tables)
        self.assertEqual(len({day for day, _ in qty}), 90)
        self.assertEqual(len(qty), 870)
        self.assertEqual(sum(qty.values()), 7327)
        self.assertEqual(sum(amounts.values()), 204288)
        self.assertEqual(set(cancelled) - set(qty), {("2026-09-27", 10), ("2026-11-19", 10)})
        self.assertTrue(all(counts[key] <= qty[key] for key in qty))
        self.assertEqual(str(gen.DATES[74]), "2026-11-27")
        self.assertEqual(str(gen.DATES[75]), "2026-11-28")

    def test_inventory_balance(self):
        qty = loader.aggregate(self.tables)[0]
        stock = {i: 3 * n for i, n in enumerate(gen.SAFETY, 1)}
        keys = set()
        for day, mid, end, minimum in self.tables["inventory"]:
            mid, end, minimum = int(mid), Decimal(end), Decimal(minimum)
            self.assertNotIn((day, mid), keys)
            keys.add((day, mid))
            used = sum(qty[day, pid] * row[4].get(mid, 0) for pid, row in enumerate(gen.MENU, 1))
            restocked = end + used - stock[mid]
            self.assertGreaterEqual(end, 0)
            self.assertGreaterEqual(restocked, 0)
            self.assertEqual(restocked % (minimum * 2), 0)
            self.assertEqual(restocked > 0, stock[mid] < max(minimum, used))
            stock[mid] = end
        self.assertEqual(keys, {(str(d), m) for d in gen.DATES for m in stock})

    def test_reject_other_databases(self):
        for db in ["master", "HeyTeaStoreDB", "HeyTeaStoreDB_W2Test_123456789abc", "HeyTeaStoreDB_W15_x"]:
            with self.assertRaises(ValueError):
                loader.guard(db)


if __name__ == "__main__":
    unittest.main()
