"""只读核算归档CSV、配方和手算预期；不连接数据库，不调用应用。"""
import csv
import argparse
import json
import re
from collections import defaultdict
from decimal import Decimal
from pathlib import Path


def validate(expected):
    here = Path(__file__).resolve().parent
    root = next(parent for parent in here.parents if (parent / "session 1/sql/02_insert_base_data.sql").is_file())
    data_dir = root / "session 2/week6/备份数据副本"
    tables = {}
    for path in data_dir.glob("*.csv"):
        with path.open(encoding="utf-8-sig", newline="") as stream:
            tables[path.stem] = list(csv.DictReader(stream))
    products = {r["product_code"]: r for r in tables["product"]}
    materials = {r["material_id"]: r["material_code"] for r in tables["material"]}
    inventory = {materials[r["material_id"]]: Decimal(r["quantity"]) for r in tables["inventory"]}
    sql = (root / "session 1/sql/02_insert_base_data.sql").read_text(encoding="utf-8-sig")
    recipe_text = sql.split("IF NOT EXISTS (SELECT 1 FROM dbo.recipe)", 1)[1]
    recipe = defaultdict(dict)
    for product, material, quantity in re.findall(r"\('(P\d{3})',\s*'(M\d{3})',\s*(\d+\.\d+)\)", recipe_text):
        recipe[product][material] = Decimal(quantity)
    require(len(recipe) == 10 and sum(map(len, recipe.values())) == 24, "配方读取必须覆盖24行")
    ids = [case["id"] for group in ("baseline_cases", "isolated_fixture_cases") for case in expected[group]]
    require(len(ids) == len(set(ids)), "用例ID不能重复")
    for case in expected["baseline_cases"]:
        amount = Decimal(0)
        required = defaultdict(Decimal)
        for item in case["items"]:
            code, count = item["product_code"], item["quantity"]
            require(type(count) is int and count > 0, case["id"] + "杯数必须为正整数")
            require(products[code]["status"] == "在售", f"{code}必须在售")
            amount += Decimal(products[code]["price"]) * count
            for material, quantity in recipe[code].items():
                required[material] += quantity * count
        require(amount == Decimal(case["amount"]), case["id"] + "金额")
        require(dict(required) == {k: Decimal(v) for k, v in case["consumption"].items()}, case["id"] + "耗料")
        require(set(case["inventory_after"]) == set(required), case["id"] + "不能遗漏原料的操作后库存")
        for material, after in case["inventory_after"].items():
            require(inventory[material] - required[material] == Decimal(after), case["id"] + material + "操作后库存")
        require(case["new_orders"] == 1 and case["new_items"] == len(case["items"]), case["id"] + "订单与明细增量")
        require(case["new_hold_logs"] == len(required), case["id"] + "按原料聚合流水条数")
        print("PASS", case["id"], "金额", format(amount, ".2f"), "耗料与库存预期匹配归档数据")
    fixtures = {case["id"]: case for case in expected["isolated_fixture_cases"]}
    require(set(fixtures) == {"O02_BATCH_SPLIT", "O03_SHORTAGE", "X02_LAST_CUP"}, "必须覆盖三种合成夹具，未知用例不能被静默忽略")
    batch_case = fixtures["O02_BATCH_SPLIT"]
    batch_required = defaultdict(Decimal)
    batch_amount = Decimal(0)
    for item in batch_case["items"]:
        code, count = item["product_code"], item["quantity"]
        require(type(count) is int and count > 0, "批次用例杯数")
        batch_amount += Decimal(products[code]["price"]) * count
        for material, quantity in recipe[code].items():
            batch_required[material] += quantity * count
    require(batch_amount == Decimal(batch_case["amount"]), "批次用例金额")
    require(dict(batch_required) == {k: Decimal(v) for k, v in batch_case["consumption"].items()}, "批次用例耗料")
    require(set(batch_case["setup"]) == set(batch_required) == set(batch_case["inventory_after"]), "批次夹具原料完整")
    aliases = [b["alias"] for setup in batch_case["setup"].values() for b in setup["batches"]]
    require(len(aliases) == len(set(aliases)), "批次别名不能重复")
    for field in ["batch_consumption", "batch_remaining", "cancel_restores"]:
        require(set(batch_case[field]) == set(aliases), field + "必须覆盖全部批次")
    for material, setup in batch_case["setup"].items():
        require(sum(Decimal(b["remaining"]) for b in setup["batches"]) == Decimal(setup["inventory"]), material + "夹具库存一致")
        total_consumption = sum(Decimal(batch_case["batch_consumption"][b["alias"]]) for b in setup["batches"])
        require(total_consumption == batch_required[material], material + "夹具耗料")
        require(Decimal(setup["inventory"]) - total_consumption == Decimal(batch_case["inventory_after"][material]), material + "夹具结果")
        need = batch_required[material]
        for batch in sorted(setup["batches"], key=lambda b: (b["expires_after_minutes"], b["alias"])):
            alias = batch["alias"]
            remaining = Decimal(batch["remaining"])
            require(Decimal(0) <= remaining <= Decimal(batch["in_quantity"]), alias + "入库上限")
            require(batch["expires_after_minutes"] > 0, alias + "夹具必须未过期")
            used = Decimal(batch_case["batch_consumption"][alias])
            require(used == min(need, remaining), alias + "先到期先出分摊")
            need -= used
            require(remaining - used == Decimal(batch_case["batch_remaining"][alias]), alias + "剩余量")
            require(used == Decimal(batch_case["cancel_restores"][alias]), alias + "恢复量")
        require(need == 0, material + "必须足额分摊")
    require(batch_case["new_hold_logs"] == len(aliases), "逐批预扣条数")
    require(batch_case["cancel_new_restore_logs"] == len(aliases), "逐批恢复条数")
    require(batch_case["repeat_cancel_new_restore_logs"] == 0, "重复取消不增加恢复")
    print("PASS O02_BATCH_SPLIT 手算夹具数量与配方一致；夹具未写入数据库")

    shortage = fixtures["O03_SHORTAGE"]
    needed = defaultdict(Decimal)
    for item in shortage["items"]:
        require(type(item["quantity"]) is int and item["quantity"] > 0, "不足用例杯数")
        for material, quantity in recipe[item["product_code"]].items():
            needed[material] += quantity * item["quantity"]
    require(dict(needed) == {k: Decimal(v) for k, v in shortage["required"].items()}, "不足用例需求")
    require(set(shortage["setup"]) == set(needed), "不足用例原料完整")
    require(any(Decimal(shortage["setup"][m]["inventory"]) < q for m, q in needed.items()), "不足用例必须确实不足")
    require(shortage["expected_error"] == "E4001", "库存不足业务错误码")
    require(all(shortage[k] == 0 for k in ["orders_delta", "items_delta", "logs_delta"])
            and Decimal(shortage["inventory_delta"]) == 0, "不足用例所有增量为零")
    print("PASS O03_SHORTAGE 需求大于夹具库存，失败预期不留数据")

    race = fixtures["X02_LAST_CUP"]
    require(len(race["items_per_request"]) == 1, "最后一杯用例只含一个商品行")
    item = race["items_per_request"][0]
    require(type(item["quantity"]) is int and item["quantity"] > 0, "最后一杯数量")
    per_request = {m: q * item["quantity"] for m, q in recipe[item["product_code"]].items()}
    require(set(race["setup"]) == set(per_request) == set(race["expected_final_inventory"]), "最后一杯原料完整")
    possible = min(int(Decimal(race["setup"][m]["inventory"]) // q) for m, q in per_request.items())
    success = min(possible, race["concurrent_requests"])
    require(race["concurrent_requests"] == 2 and success == 1, "最后一杯夹具必须只够一个请求")
    require(race["expected_success_count"] == success and race["expected_business_failure_count"] == 1, "并发成功失败预期")
    for material, quantity in per_request.items():
        require(Decimal(race["setup"][material]["inventory"]) - quantity * success
                == Decimal(race["expected_final_inventory"][material]), "并发后库存预期")
    require(race["expected_new_orders"] == success and race["expected_new_items"] == success
            and race["expected_new_hold_logs"] == len(per_request) * success, "并发后记录增量")
    print("PASS X02_LAST_CUP 库存只够一个请求；仅核算预期，没有运行并发")
    print("仅完成离线预期核算；没有执行下单、取消、并发或pytest应用测试。")


def require(condition, message):
    if not condition:
        raise ValueError("核算失败：" + message)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--expectations", type=Path, default=Path(__file__).with_name("order_expectations.json"))
    arguments = parser.parse_args()
    validate(json.loads(arguments.expectations.read_text(encoding="utf-8")))
