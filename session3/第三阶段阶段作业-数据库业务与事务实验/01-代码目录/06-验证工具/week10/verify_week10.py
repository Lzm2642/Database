"""Build a disposable v1.0 database, apply week-10 objects, run all tests and always remove only that database.

Chain (all steps in a random disposable DB, formal DB never touched):
  00_create(master) -> 01_build(09_full_setup, name replaced) -> 02_constraints
  -> 03_roles -> 04_views -> 05_migrate(week6/migration.sql)
  -> 05_customization_names -> 06+07_customization_materials(x2 idempotent)
  -> 07_crystal_boba -> 08_roles_app
  -> 09_migration_week10 -> 10_function_discount -> 11_procedure_discount
  -> 12_test_week10 -> pytest (cwd=session 2/week7-9)
  -> 99_cleanup + formal fingerprint check.

Env branches (same chain, extra steps):
  W11_VERIFY_INVENTORY_AUDIT=1 -> install week11/trigger.sql (x2) + test_inventory_audit
    (results to session3/week11/result/inventory_audit or W2_TEST_RESULT_LABEL).
  W11_VERIFY_WEEK11=1 -> full week-11 integration: trigger.sql (x2) + test_order_complete
    + 12_test_week11 (unified: audit/order/window, cwd=week11) + 13_test_week10 + pytest
    (results to session3/week11/result/final or W2_TEST_RESULT_LABEL).
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path

import pyodbc


def formal_snapshot(server):
    # A fresh checkout can run the disposable tests before creating a formal DB.
    conn = pyodbc.connect('DRIVER={ODBC Driver 18 for SQL Server};SERVER=' + server +
                          ';DATABASE=master;Trusted_Connection=yes;TrustServerCertificate=yes;', timeout=5)
    try:
        cur = conn.cursor()
        if cur.execute("SELECT DB_ID(N'HeyTeaStoreDB')").fetchone()[0] is None:
            return None
        cur.execute('USE [HeyTeaStoreDB]')
        tables = [row[0] for row in cur.execute('SELECT name FROM sys.tables WHERE is_ms_shipped=0 ORDER BY name').fetchall()]
        snapshot = {}
        for table in tables:
            escaped = table.replace(']', ']]')
            row = cur.execute('SELECT COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.[' + escaped + ']').fetchone()
            snapshot[table] = list(row)
        return snapshot
    finally:
        conn.close()


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    stage = Path(__file__).resolve().parents[1]          # session3/week10
    root = stage.parents[1]                              # repo root
    week9 = root / 'session 2/week7-9'                   # pytest cwd + fixtures/sql
    output = stage / 'result' / 'discount'
    audit_verification = os.environ.get('W11_VERIFY_INVENTORY_AUDIT') == '1'
    if audit_verification:
        output = root / 'session3/week11/result/inventory_audit'
    restock_verification = os.environ.get('W12_VERIFY_RESTOCK') == '1'
    week11_final = os.environ.get('W11_VERIFY_WEEK11') == '1' or restock_verification
    if week11_final:
        output = root / 'session3/week11/result/final'
    if restock_verification:
        output = root / 'session3/week12/result/restock_transaction'
    label = os.environ.get('W2_TEST_RESULT_LABEL')
    if label:
        if not re.fullmatch(r'[a-zA-Z0-9_-]{1,80}', label):
            raise RuntimeError('Invalid result label')
        output = output.parent / label
    output.mkdir(parents=True, exist_ok=True)
    name = 'HeyTeaStoreDB_W2Test_' + uuid.uuid4().hex[:12]
    sqlcmd = shutil.which('sqlcmd')
    if not sqlcmd:
        raise RuntimeError('需要ODBC版sqlcmd，请先安装SQL Server命令行工具')
    server = os.environ.get('W2_TEST_SERVER', '.')
    results = []
    created = False
    baseline = formal_snapshot(server)
    with tempfile.TemporaryDirectory(prefix='w2-test-') as temp:
        def sql(label, source, target=name, cwd=stage):
            path = Path(temp) / (label + '.sql')
            path.write_text(source, encoding='utf-8-sig')
            result = subprocess.run([sqlcmd, '-S', server, '-E', '-C', '-b', '-f', '65001',
                                     '-d', target, '-i', str(path), '-t', '90', '-w', '1000'],
                                    cwd=cwd, capture_output=True, timeout=240)
            (output / (label + '.txt')).write_bytes(result.stdout + result.stderr)
            results.append({'step': label, 'exit_code': result.returncode})
            if result.returncode:
                raise RuntimeError(label + ' failed; see ' + str(output))

        try:
            sql('00_create', f'CREATE DATABASE [{name}];', 'master')
            created = True
            for label, file in [('01_build', '09_full_setup.sql'), ('02_constraints', 'constraint.sql'),
                                ('03_roles', 'role.sql'), ('04_views', 'view.sql')]:
                source = (root / 'session 1/sql' / file).read_text(encoding='utf-8-sig')
                sql(label, source.replace('HeyTeaStoreDB', name))
            sql('05_migrate', (root / 'session 2/week6/migration.sql').read_text(encoding='utf-8-sig'))
            sql('05_customization_names', (week9 / 'sql/customization_names.sql').read_text(encoding='utf-8-sig'))
            materials = (week9 / 'sql/customization_materials.sql').read_text(encoding='utf-8-sig')
            sql('06_customization_materials', materials)
            sql('07_customization_materials_idempotent', materials)
            sql('07_crystal_boba', (week9 / 'sql/crystal_boba.sql').read_text(encoding='utf-8-sig'))
            sql('08_roles_app', (week9 / 'sql/role_app.sql').read_text(encoding='utf-8-sig'))
            # 第 3 棒 week10：折扣字段迁移 -> 函数 -> 过程 -> 对象测试。
            sql('09_migration_week10', (stage / 'migration_week10.sql').read_text(encoding='utf-8-sig'))
            sql('10_function_discount', (stage / 'function.sql').read_text(encoding='utf-8-sig'))
            sql('11_procedure_discount', (stage / 'procedure.sql').read_text(encoding='utf-8-sig'))
            if audit_verification:
                audit_source = (root / 'session3/week11/trigger.sql').read_text(encoding='utf-8-sig')
                sql('11_inventory_audit', audit_source)
                sql('11_inventory_audit_idempotent', audit_source)
                sql('11_test_inventory_audit', (root / 'session3/week11/test_inventory_audit.sql').read_text(encoding='utf-8-sig'))
            if week11_final:
                # 第 11 周整链：trigger.sql 全量（审计 + 订单完成）→ 订单完成专项
                # → 统一入口（:r 相对路径按 cwd 解析，必须以 week11 为工作目录）
                # → 第 10 周统一回归 → pytest 全量应用回归。
                week11_source = (root / 'session3/week11/trigger.sql').read_text(encoding='utf-8-sig')
                week11_dir = str(root / 'session3/week11')
                sql('11_week11_triggers', week11_source, cwd=week11_dir)
                sql('11_week11_triggers_idempotent', week11_source, cwd=week11_dir)
                sql('11_test_order_complete',
                    (root / 'session3/week11/test_order_complete.sql').read_text(encoding='utf-8-sig'),
                    cwd=week11_dir)
                sql('12_test_week11',
                    (root / 'session3/week11/test_week11.sql').read_text(encoding='utf-8-sig'),
                    cwd=week11_dir)
            # 当前网页入库已依赖第12周过程；旧周次验证入口也安装该应用依赖。
            # 只增加单据列和过程，不增加表/触发器，原结构数量断言不变。
            week12 = root / 'session3/week12'
            if (week12 / 'order_transaction.sql').exists():
                sql('14_order_transaction', (week12 / 'order_transaction.sql').read_text(encoding='utf-8-sig'))
            if (week12 / 'restock_transaction.sql').exists():
                for suffix in (('', '_idempotent') if restock_verification else ('',)):
                    sql('14_restock_migration' + suffix,
                        (week12 / 'migration_restock_week12.sql').read_text(encoding='utf-8-sig'))
                    sql('15_restock_objects' + suffix,
                        (week12 / 'restock_transaction.sql').read_text(encoding='utf-8-sig'))
                if restock_verification:
                    sql('16_test_restock', (week12 / 'test_restock.sql').read_text(encoding='utf-8-sig'))
            sql('13_test_week10' if week11_final else '12_test_week10',
                (stage / 'test_week10.sql').read_text(encoding='utf-8-sig'))
            # Full regression: all week7-9 tests still pass with member discounts on.
            env = dict(os.environ, DB_SERVER=server, DB_NAME=name, W2_TEST_DATABASE=name,
                       DB_EXECUTION_USER='', PYTHONIOENCODING='utf-8', PYTHONDONTWRITEBYTECODE='1')
            env.pop('DB_CONNECTION_STRING', None)
            targets = [arg for arg in sys.argv[1:]] or ['tests']
            with (output / 'pytest.txt').open('w', encoding='utf-8') as test_log:
                process = subprocess.run([sys.executable, '-m', 'pytest', '-q', '-p', 'no:cacheprovider',
                                          '--basetemp=' + str(Path(temp) / 'pytest'),
                                          '--junitxml=' + str(output / 'pytest.xml'), *targets],
                                         cwd=week9, env=env, stdout=test_log,
                                         stderr=subprocess.STDOUT, timeout=900)
            log = (output / 'pytest.txt').read_text(encoding='utf-8', errors='replace')
            print(log, flush=True)
            results.append({'step': 'pytest', 'exit_code': process.returncode})
            if process.returncode:
                raise RuntimeError('pytest failed')
        finally:
            if created:
                suffix = name.removeprefix('HeyTeaStoreDB_W2Test_')
                if len(suffix) != 12 or any(c not in '0123456789abcdef' for c in suffix):
                    raise RuntimeError('Unsafe cleanup target')
                sql('99_cleanup', f'ALTER DATABASE [{name}] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [{name}];', 'master')
            final = formal_snapshot(server)
            unchanged = baseline == final
            (output / 'formal-database-check.json').write_text(json.dumps({'before': baseline, 'after': final,
                                                                           'unchanged': unchanged}, ensure_ascii=False, indent=2), encoding='utf-8')
            results.append({'step': 'formal_database_unchanged', 'passed': unchanged})
            (output / 'summary.json').write_text(json.dumps({'database': name, 'server': server,
                                                             'formal_database_modified': not unchanged,
                                                             'steps': results}, ensure_ascii=False, indent=2), encoding='utf-8')
            if not unchanged:
                raise RuntimeError('Formal database fingerprint changed during verification')


if __name__ == '__main__':
    main()
