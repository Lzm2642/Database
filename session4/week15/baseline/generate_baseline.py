"""第 15 周基线占位输入：可复现的 90 天合成历史数据（seed=2026）。

定位：王鹏杰的 `tools/generate_history.py` 与 `data/history_*.csv` 尚未入库时，
用本脚本按 `第15周任务分工.md` §三 的统一口径生成一份**占位**历史数据，
供陈建宇 C1—C4 的导出 / 划分 / 质量检查链路跑通。上游文件入库后，
`tools/verify_week15.py` 会优先使用 `data/history_*.csv` 与 `sql/feature_dataset.sql`，
本脚本产物不再参与正式结果。

生成文件（均已固定随机种子，重复运行逐字节一致）：
  history_product.csv       商品 11 个：P001—P010 在售，P011 已下架
  history_orders.csv        订单（已完成 / 已取消）
  history_order_items.csv   订单明细（数量、成交单价）
  history_inventory.csv     原料库存快照（material_id、quantity、safety_stock）

口径（与分工 §三 一致）：
  · 日期 2026-09-14 ~ 2026-12-12，共 90 个连续自然日；
  · 销量只统计 orders.status = N'已完成' 的订单明细；
  · 周末订单量 ×1.35，中秋节（09-25）×1.55，国庆节（10-01 ~ 10-07）×2.0；
  · 订单金额 = Σ(quantity × unit_price)，unit_price 取商品基础售价；
  · 约 5% 订单为 已取消，用于验证状态过滤口径。

用法（在 session4/week15 目录下）：
    python baseline/generate_baseline.py
"""
import csv
import random
from datetime import date, datetime, time, timedelta
from pathlib import Path

HERE = Path(__file__).resolve().parent
START = date(2026, 9, 14)
END = date(2026, 12, 12)
SEED = 2026
BASE_ORDERS_PER_DAY = 20
CANCEL_PROB = 0.05

PRODUCTS = [
    (1, "P001", "芝芝莓莓", 2, 32.00, "在售", 1.35),
    (2, "P002", "多肉葡萄", 2, 29.00, "在售", 1.50),
    (3, "P003", "多肉芒芒甘露", 2, 32.00, "在售", 1.05),
    (4, "P004", "多肉桃桃", 2, 28.00, "在售", 1.30),
    (5, "P005", "芝芝绿妍", 1, 25.00, "在售", 0.90),
    (6, "P006", "芝芝金凤茶王", 1, 27.00, "在售", 0.80),
    (7, "P007", "芝芝茉香", 1, 25.00, "在售", 0.65),
    (8, "P008", "茉莉初雪", 3, 18.00, "在售", 0.50),
    (9, "P009", "黑糖波波奶茶", 4, 22.00, "在售", 1.15),
    (10, "P010", "三倍厚抹", 5, 28.00, "在售", 0.70),
    (11, "P011", "芝芝莓莓桃", 2, 29.00, "已下架", 0.0),
]

CATEGORIES = [(1, "芝士茶"), (2, "水果茶"), (3, "纯茶"), (4, "奶茶"), (5, "抹茶")]

HOLIDAYS = {date(2026, 9, 25): "中秋节"}
for d in range(1, 8):
    HOLIDAYS[date(2026, 10, d)] = "国庆节"

INVENTORY = [
    (1, 186, 60), (2, 152, 50), (3, 90, 40), (4, 210, 80),
    (5, 130, 45), (6, 88, 35), (7, 260, 100), (8, 140, 60),
    (9, 120, 50), (10, 64, 30), (11, 300, 120), (12, 175, 70),
]


def write_csv(name, header, rows):
    path = HERE / name
    with open(path, "w", encoding="utf-8-sig", newline="") as fh:
        w = csv.writer(fh, lineterminator="\n")
        w.writerow(header)
        w.writerows(rows)
    return path


def main():
    rng = random.Random(SEED)
    days = [START + timedelta(days=i) for i in range((END - START).days + 1)]
    assert len(days) == 90, len(days)

    products = [p for p in PRODUCTS if p[5] == "在售"]
    weights = [p[6] for p in products]
    by_id = {p[0]: p for p in products}

    orders, items = [], []
    oid = iid = 0
    for day in days:
        factor = 1.0
        if day in HOLIDAYS:
            factor = 1.55 if HOLIDAYS[day] == "中秋节" else 2.0
        elif day.weekday() >= 5:
            factor = 1.35
        n_orders = max(1, round(BASE_ORDERS_PER_DAY * factor * rng.uniform(0.88, 1.12)))
        for _ in range(n_orders):
            oid += 1
            k = 2 if rng.random() < 0.40 else 1
            chosen = []
            pool = list(products)
            w = list(weights)
            for _ in range(k):
                p = rng.choices(pool, weights=w, k=1)[0]
                chosen.append(p)
                j = pool.index(p)
                pool.pop(j)
                w.pop(j)
            total = 0.0
            for p in chosen:
                iid += 1
                qty = rng.choices([1, 2, 3], weights=[60, 30, 10], k=1)[0]
                items.append((iid, oid, p[0], qty, f"{p[4]:.2f}"))
                total += qty * p[4]
            status = "已取消" if rng.random() < CANCEL_PROB else "已完成"
            source = "到店" if rng.random() < 0.70 else "外卖"
            t = datetime.combine(day, time(9, 0, 0)) + timedelta(
                minutes=rng.randrange(0, 13 * 60), seconds=rng.randrange(0, 60))
            orders.append((oid, f"W15H{oid:06d}", source, f"{total:.2f}", status,
                           t.strftime("%Y-%m-%d %H:%M:%S")))

    write_csv("history_product.csv",
              ["product_id", "product_code", "product_name", "category_id", "price", "status"],
              [[p[0], p[1], p[2], p[3], f"{p[4]:.2f}", p[5]] for p in PRODUCTS])
    write_csv("history_orders.csv",
              ["order_id", "order_no", "source", "amount", "status", "order_time"], orders)
    write_csv("history_order_items.csv",
              ["order_item_id", "order_id", "product_id", "quantity", "unit_price"], items)
    write_csv("history_inventory.csv",
              ["material_id", "quantity", "safety_stock"], INVENTORY)

    # 汇总校验：状态、金额自洽、零销量网格
    done = {o[0] for o in orders if o[4] == "已完成"}
    day_prod = {(d, p[0]) for d in days for p in products}
    # 按 (日期, 商品) 统计已完成销量
    sold = {}
    order_day = {o[0]: datetime.strptime(o[5], "%Y-%m-%d %H:%M:%S").date()
                 for o in orders if o[4] == "已完成"}
    for it in items:
        if it[1] in done:
            key = (order_day[it[1]], it[2])
            sold[key] = sold.get(key, 0) + it[3]
    zero_pairs = [k for k in day_prod if k not in sold]
    totals = {}
    for o in orders:
        totals[o[0]] = float(o[3])
    bad_amount = 0
    for o in orders:
        s = sum(float(it[4]) * it[3] for it in items if it[1] == o[0])
        if abs(s - totals[o[0]]) > 0.001:
            bad_amount += 1
    n_done = sum(1 for o in orders if o[4] == "已完成")
    n_cancel = len(orders) - n_done
    print(f"dates={days[0]}~{days[-1]} ({len(days)} days)")
    print(f"products={len(PRODUCTS)} (在售 {len(products)}) categories={len(CATEGORIES)}")
    print(f"orders={len(orders)} (已完成 {n_done}, 已取消 {n_cancel}), order_items={len(items)}")
    print(f"grid={len(day_prod)} pairs, zero_sales_pairs={len(zero_pairs)}, bad_amount_orders={bad_amount}")


if __name__ == "__main__":
    main()
