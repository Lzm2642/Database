"""Week 15 · 王鹏杰. Generate reproducible synthetic source files without SQL Server."""
import argparse
import csv
import hashlib
import json
import random
from collections import Counter
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VERSION = "W15-v1.0"
SEED = 2026
START = date(2026, 9, 14)
DATES = [START + timedelta(days=i) for i in range(90)]
HOLIDAYS = {date(2026, 9, 25): "中秋节", **{date(2026, 10, i): "国庆节" for i in range(1, 8)}}
# name, category, price in yuan, relative popularity, medium cup ingredients
MENU = [
    ("芝芝莓莓", 2, 32, 18, {1: 5, 9: 80, 7: 30}),
    ("多肉葡萄", 2, 29, 16, {3: 5, 10: 100, 17: 30}),
    ("多肉芒芒甘露", 2, 32, 12, {11: 120, 13: 30, 18: 60}),
    ("多肉桃桃", 2, 28, 13, {3: 5, 12: 100}),
    ("芝芝绿妍", 1, 25, 12, {1: 6, 7: 30}),
    ("芝芝金凤茶王", 1, 27, 6, {4: 6, 7: 30}),
    ("芝芝茉香", 1, 25, 5, {2: 6, 7: 30}),
    ("茉莉初雪", 3, 18, 3, {2: 5}),
    ("黑糖波波奶茶", 4, 22, 10, {16: 60, 8: 150, 15: 15}),
    ("三倍厚抹", 5, 28, 2, {6: 12, 7: 20, 8: 120}),
]
SAFETY = [500, 500, 500, 400, 300, 300, 500, 3000, 1000, 1000, 1000,
          1000, 500, 800, 2000, 800, 600, 1500, 300, 300, 10, 300]
VOLUME = {"工作日": 46, "周末": 62, "节假日": 86}
HOURS = [2, 4, 9, 13, 8, 9, 12, 9, 7, 10, 12, 8, 4]  # 09–21
COLUMNS = {
    "product": "product_id product_code product_name category_id price status",
    "orders": "order_id order_no member_id source amount status order_time original_amount discount_rate discount_amount",
    "order_items": "order_id product_id quantity unit_price",
    "inventory": "snapshot_date material_id quantity safety_stock",
}


def day_type(day):
    return "节假日" if day in HOLIDAYS else "周末" if day.weekday() >= 5 else "工作日"


def generate(seed=SEED):
    rng = random.Random(seed)
    tables = {k: [] for k in COLUMNS}
    for pid, (name, category, price, _, _) in enumerate(MENU, 1):
        tables["product"].append((pid, f"P{pid:03}", name, category, f"{price}.00", "在售"))
    stock = [3 * n for n in SAFETY]
    for day in DATES:
        used = Counter()
        count = VOLUME[day_type(day)] + rng.randint(-6, 6)
        times = sorted((h, rng.randrange(60), rng.randrange(60))
                       for h in rng.choices(range(9, 22), HOURS, k=count))
        for seq, (hour, minute, second) in enumerate(times, 1):
            oid = len(tables["orders"]) + 1
            stamp = f"{day} {hour:02}:{minute:02}:{second:02}"
            channel = "外卖" if rng.randrange(100) < 36 else "到店"
            status = "已取消" if rng.randrange(100) < 4 else "已完成"
            cups = rng.choices([1, 2, 3, 4], [58, 30, 9, 3])[0]
            basket = Counter(rng.choices(range(1, 11), [m[3] for m in MENU], k=cups))
            amount = 0
            for pid, qty in sorted(basket.items()):
                _, _, price, _, recipe = MENU[pid - 1]
                tables["order_items"].append((oid, pid, qty, f"{price}.00"))
                amount += qty * price
                if status == "已完成":
                    for mid, grams in recipe.items():
                        used[mid] += grams * qty
            tables["orders"].append((oid, f"{day:%Y%m%d}{seq:03}", "", channel,
                                     f"{amount}.00", status, stamp, f"{amount}.00", "1.0000", "0.00"))
        for mid, safety in enumerate(SAFETY, 1):
            # Replenish in two-threshold lots whenever available stock is insufficient.
            while stock[mid - 1] < used[mid] or stock[mid - 1] < safety:
                stock[mid - 1] += 2 * safety
            stock[mid - 1] -= used[mid]
            tables["inventory"].append((str(day), mid, f"{stock[mid - 1]}.00", f"{safety}.00"))
    return tables


def fingerprint(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def export(folder, seed=SEED):
    tables = generate(seed)
    folder.mkdir(parents=True, exist_ok=True)
    manifest = dict(version=VERSION, seed=seed, generated_utc=datetime.now(timezone.utc).isoformat(),
                    start=str(DATES[0]), end=str(DATES[-1]), daily_orders=VOLUME, jitter=6,
                    cancel_probability=0.04, delivery_probability=0.36,
                    weights=[m[3] for m in MENU], holidays={str(d): h for d, h in HOLIDAYS.items()},
                    files={})
    for key, rows in tables.items():
        path = folder / f"history_{key}.csv"
        with path.open("w", encoding="utf-8-sig", newline="") as f:
            writer = csv.writer(f, lineterminator="\n")
            writer.writerow(COLUMNS[key].split())
            writer.writerows(rows)
        manifest["files"][path.name] = dict(rows=len(rows), sha256=fingerprint(path))
    (folder / "history_manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    return manifest


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, default=ROOT / "data")
    ap.add_argument("--seed", type=int, default=SEED)
    args = ap.parse_args()
    print(json.dumps(export(args.out, args.seed), ensure_ascii=False, indent=2))
