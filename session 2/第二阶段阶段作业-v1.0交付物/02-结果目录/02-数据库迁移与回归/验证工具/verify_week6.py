"""在随机命名的独立SQL Server库中验证第六周脚本；结束删除自己创建的库。"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import uuid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--server", default=".")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    week6 = Path(__file__).resolve().parents[1]
    root = week6.parents[1]
    output = args.output or week6 / "执行日志/2026-10-28完善验证"
    output.mkdir(parents=True, exist_ok=True)
    sqlcmd = shutil.which("sqlcmd") or shutil.which("SQLCMD.EXE")
    if not sqlcmd:
        raise RuntimeError("需要ODBC版sqlcmd")
    database = "HeyTeaStoreDB_Audit_" + uuid.uuid4().hex[:12]
    reports = []
    created = False
    temp = tempfile.TemporaryDirectory(prefix="week6-audit-")

    def run(label, sql, expected_error=None, target=None):
        script = Path(temp.name) / (label + ".sql")
        script.write_bytes(b"\xef\xbb\xbf" + sql.replace("\r\n", "\n").replace("\n", "\r\n").encode("utf-8"))
        command = [sqlcmd, "-S", args.server, "-E", "-C", "-b", "-l", "5", "-t", "60",
                   "-f", "65001", "-d", target or database, "-i", str(script), "-w", "1000"]
        result = subprocess.run(command, capture_output=True, timeout=180)
        raw = result.stdout + result.stderr
        text = raw.decode("utf-8-sig", errors="replace")
        (output / (label + ".txt")).write_text(text + "\nexit_code=" + str(result.returncode) + "\n", encoding="utf-8")
        passed = result.returncode == 0 if expected_error is None else result.returncode != 0 and str(expected_error) in text
        reports.append({"step": label, "passed": passed, "exit_code": result.returncode,
                        "expected_error": expected_error})
        print(label, "PASS" if passed else "FAIL", "exit=" + str(result.returncode), flush=True)
        if not passed:
            raise RuntimeError(label + "与预期不符，查看" + str(output / (label + ".txt")))
        return text

    def source(path):
        return path.read_text(encoding="utf-8-sig")

    def snapshot(label, tables):
        sql = "SET NOCOUNT ON;\n" + "\n".join(
            "SELECT '" + name + "' AS table_name,COUNT_BIG(*) AS n,CHECKSUM_AGG(BINARY_CHECKSUM(*)) AS row_checksum FROM dbo.[" + name + "];"
            for name in tables)
        return run(label, sql)

    try:
        run("00_create", "IF DB_ID(N'" + database + "') IS NOT NULL THROW 50200,N'目标已存在',1;\nCREATE DATABASE [" + database + "];", target="master")
        created = True
        base = root / "session 1/sql"
        for label, name in [("01_build", "09_full_setup.sql"), ("02_constraints", "constraint.sql"),
                            ("03_roles_v01", "role.sql"), ("04_views", "view.sql")]:
            run(label, source(base / name).replace("HeyTeaStoreDB", database))
        tables = ["category", "spec", "material", "product", "option", "product_spec_price", "recipe",
                  "member", "employee", "orders", "order_item", "inventory", "material_batch",
                  "inventory_log", "loss_record", "restock_request", "restock_record"]
        before = snapshot("05_v01_snapshot_before", tables)
        demo = source(week6 / "demo_anomalies.sql")
        run("06_demo_positive", demo)
        altered = demo.replace("@b1 = 50001 AND", "@b1 = 49999 AND", 1)
        if altered == demo:
            raise RuntimeError("未找到D15故障注入点")
        run("07_demo_negative", altered, 50041)
        after = snapshot("08_v01_snapshot_after", tables)
        if before != after:
            raise RuntimeError("演示前后行数/行值校验和不一致")
        migration = source(week6 / "migration.sql")
        run("09_migration", migration)
        tables += ["supplier", "material_supplier"]
        before = snapshot("10_v10_snapshot_before", tables)
        regression = source(week6 / "regression.sql")
        run("11_regression_positive", regression)
        altered = regression.replace("(2,N'供应商重复编码',2627,", "(2,N'供应商重复编码',547,", 1)
        if altered == regression:
            raise RuntimeError("未找到错误号故障注入点")
        run("12_regression_wrong_error", altered, 50021)
        altered = regression.replace("(N'有效销量(杯)',83,", "(N'有效销量(杯)',84,", 1)
        if altered == regression:
            raise RuntimeError("未找到指标故障注入点")
        run("13_regression_wrong_metric", altered, 50022)
        run("14_demo_rejects_v10", demo, 50040)
        run("15_disable_trigger", "DISABLE TRIGGER dbo.trg_material_new_inventory ON dbo.material;")
        run("16_regression_rejects_disabled", regression, 50020)
        run("17_enable_trigger", "ENABLE TRIGGER dbo.trg_material_new_inventory ON dbo.material;")
        run("18_roles_v10", source(week6 / "role_w6.sql"))
        after = snapshot("19_v10_snapshot_after", tables)
        if before != after:
            raise RuntimeError("回归和权限测试前后行数/行值校验和不一致")
        reports.append({"step": "snapshot_comparison", "passed": True,
                        "note": "v0.1的17表、v1.0的19表，测试前后行数及BINARY_CHECKSUM聚合一致；不要求IDENTITY无间隙"})
    finally:
        if created:
            # 仅使用本函数刚创建的固定前缀+随机十六进制库名，禁止删除其他库。
            suffix = database.removeprefix("HeyTeaStoreDB_Audit_")
            if len(suffix) != 12 or any(c not in "0123456789abcdef" for c in suffix):
                raise RuntimeError("清理目标校验失败")
            run("20_cleanup", "ALTER DATABASE [" + database + "] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;\nDROP DATABASE [" + database + "];", target="master")
        (output / "summary.json").write_text(json.dumps({"database": database, "server": args.server,
            "formal_database_modified": False, "steps": reports}, ensure_ascii=False, indent=2), encoding="utf-8")
        temp.cleanup()
    print("独立库验证完成，临时库已删除；日志：" + str(output), flush=True)


if __name__ == "__main__":
    main()
