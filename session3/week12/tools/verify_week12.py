"""第 12 周整链验证：一次性测试库 → v1.0 → 第 10 周 → 第 11 周 → 第 12 周 → 回归 → 删库。

与第 10/11 周脚本同样的安全约束：
  · 只在随机一次性库 HeyTeaStoreDB_W2Test_<12hex> 内建对象、跑测试；
  · 正式库 HeyTeaStoreDB 只做前后指纹比对，绝不写入；
  · 结束时自动删除一次性库（W12_KEEP_DB=1 时保留，便于本地排查）。

第 12 周三段按安装依赖排序（整合顺序即交付顺序）：
  黎子木  migration_week12.sql → recursive_query.sql → test_recursive.sql
  陈建宇  order_transaction.sql → test_order_transaction.sql
  王鹏杰  migration_restock_week12.sql → restock_transaction.sql → test_restock.sql
最后运行两个汇总入口 test_transactions.sql / test_week12.sql，再做第 10、11 周回归与 pytest。

最终验收要求三段文件齐备，缺文件立即失败。显式跳过pytest或保留测试库
只作为排查模式，summary 的 full_validation_passed 不会标记为完整验收通过。

环境变量：
  W2_TEST_SERVER        SQL Server 实例，默认 '.'
  W2_TEST_RESULT_LABEL  输出目录名，默认 result/final
  W12_KEEP_DB=1         保留一次性库（排查用）
  W12_SKIP_PYTEST=1     跳过 pytest 全量回归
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
    conn = pyodbc.connect('DRIVER={ODBC Driver 18 for SQL Server};SERVER=' + server +
                          ';DATABASE=master;Trusted_Connection=yes;TrustServerCertificate=yes;', timeout=5)
    try:
        cur = conn.cursor()
        if cur.execute("SELECT DB_ID(N'HeyTeaStoreDB')").fetchone()[0] is None:
            return None
        cur.execute('USE [HeyTeaStoreDB]')
        tables = [row[0] for row in cur.execute(
            'SELECT name FROM sys.tables WHERE is_ms_shipped=0 ORDER BY name').fetchall()]
        snapshot = {}
        for table in tables:
            escaped = table.replace(']', ']]')
            row = cur.execute('SELECT COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.[' +
                              escaped + ']').fetchone()
            snapshot[table] = list(row)
        return snapshot
    finally:
        conn.close()


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    stage = Path(__file__).resolve().parents[1]          # session3/week12
    root = stage.parents[1]                              # repo root
    week9 = root / 'session 2/week7-9'
    week10 = root / 'session3/week10'
    week11 = root / 'session3/week11'
    required=('migration_week12.sql','recursive_query.sql','order_transaction.sql',
              'migration_restock_week12.sql','restock_transaction.sql','test_recursive.sql',
              'test_order_transaction.sql','test_restock.sql','test_transactions.sql','test_week12.sql')
    missing=[p for p in required if not (stage/p).is_file()]
    if missing:
        raise RuntimeError('第12周交付文件缺失，拒绝部分验收：'+', '.join(missing))

    output = stage / 'result' / 'final'
    label = os.environ.get('W2_TEST_RESULT_LABEL')
    if label:
        if not re.fullmatch(r'[a-zA-Z0-9_-]{1,80}', label):
            raise RuntimeError('Invalid result label')
        output = output.parent / label
    output.mkdir(parents=True, exist_ok=True)

    keep_db = os.environ.get('W12_KEEP_DB') == '1'
    skip_pytest = os.environ.get('W12_SKIP_PYTEST') == '1'

    name = 'HeyTeaStoreDB_W2Test_' + uuid.uuid4().hex[:12]
    sqlcmd = shutil.which('sqlcmd')
    if not sqlcmd:
        raise RuntimeError('需要 ODBC 版 sqlcmd，请先安装 SQL Server 命令行工具')
    server = os.environ.get('W2_TEST_SERVER', '.')
    results = []
    skipped = []
    if skip_pytest:
        skipped.append({'step':'pytest','reason':'W12_SKIP_PYTEST=1，仅SQL排查，非完整验收'})
    created = False
    baseline = formal_snapshot(server)

    with tempfile.TemporaryDirectory(prefix='w2-week12-') as temp:
        def sql(label, source, target=name, cwd=stage):
            path = Path(temp) / (label + '.sql')
            path.write_text(source, encoding='utf-8-sig')
            proc = subprocess.run([sqlcmd, '-S', server, '-E', '-C', '-b', '-f', '65001',
                                   '-d', target, '-i', str(path), '-t', '90', '-w', '1000'],
                                  cwd=cwd, capture_output=True, timeout=300)
            (output / (label + '.txt')).write_bytes(proc.stdout + proc.stderr)
            results.append({'step': label, 'exit_code': proc.returncode})
            if proc.returncode:
                raise RuntimeError(label + ' failed; see ' + str(output))

        def optional_sql(label, path, cwd=stage):
            """历史函数名保留；最终验收中所有成员文件均为必需。"""
            if not path.exists():
                raise RuntimeError('必需文件缺失：'+str(path.relative_to(root)))
            sql(label, path.read_text(encoding='utf-8-sig'), cwd=str(cwd))
            return True

        try:
            sql('00_create', f'CREATE DATABASE [{name}];', 'master')
            created = True
            for step, file in [('01_build', '09_full_setup.sql'), ('02_constraints', 'constraint.sql'),
                               ('03_roles', 'role.sql'), ('04_views', 'view.sql')]:
                source = (root / 'session 1/sql' / file).read_text(encoding='utf-8-sig')
                sql(step, source.replace('HeyTeaStoreDB', name))

            sql('05_migrate', (root / 'session 2/week6/migration.sql').read_text(encoding='utf-8-sig'))
            sql('05_customization_names', (week9 / 'sql/customization_names.sql').read_text(encoding='utf-8-sig'))
            materials = (week9 / 'sql/customization_materials.sql').read_text(encoding='utf-8-sig')
            sql('06_customization_materials', materials)
            sql('07_customization_materials_idempotent', materials)
            sql('07_crystal_boba', (week9 / 'sql/crystal_boba.sql').read_text(encoding='utf-8-sig'))
            sql('08_roles_app', (week9 / 'sql/role_app.sql').read_text(encoding='utf-8-sig'))

            sql('09_migration_week10', (week10 / 'migration_week10.sql').read_text(encoding='utf-8-sig'))
            sql('10_function_discount', (week10 / 'function.sql').read_text(encoding='utf-8-sig'))
            sql('11_procedure_discount', (week10 / 'procedure.sql').read_text(encoding='utf-8-sig'))

            week11_source = (week11 / 'trigger.sql').read_text(encoding='utf-8-sig')
            sql('11_week11_triggers', week11_source)
            sql('11_week11_triggers_idempotent', week11_source)

            # ---- 第 12 周对象（按依赖顺序；可重复安装的脚本装两遍验证幂等）----
            # 黎子木：分类层级迁移 + 递归查询
            w12_migration = stage / 'migration_week12.sql'
            optional_sql('12_migration_week12', w12_migration)
            if w12_migration.exists():
                optional_sql('12_migration_week12_idempotent', w12_migration)
            optional_sql('12_recursive_query', stage / 'recursive_query.sql')

            # 陈建宇：订单完成事务
            order_sql = stage / 'order_transaction.sql'
            if not order_sql.exists():
                raise RuntimeError('order_transaction.sql 缺失')
            sql('12_order_transaction', order_sql.read_text(encoding='utf-8-sig'))
            sql('12_order_transaction_idempotent', order_sql.read_text(encoding='utf-8-sig'))

            # 王鹏杰：补货迁移必须先于补货过程（新增列与 CHECK 约束）
            optional_sql('12_migration_restock', stage / 'migration_restock_week12.sql')
            restock_sql = stage / 'restock_transaction.sql'
            optional_sql('12_restock_transaction', restock_sql)
            if restock_sql.exists():
                optional_sql('12_restock_transaction_idempotent', restock_sql)

            # ---- 第 12 周测试（:r 相对路径 → cwd 必须是 session3/week12）----
            w12_dir = str(stage)
            optional_sql('13_test_recursive', stage / 'test_recursive.sql', cwd=stage)
            sql('13_test_order_transaction',
                (stage / 'test_order_transaction.sql').read_text(encoding='utf-8-sig'), cwd=w12_dir)
            optional_sql('13_test_restock', stage / 'test_restock.sql', cwd=stage)

            if (stage / 'test_transactions.sql').exists():
                sql('14_test_transactions',
                    (stage / 'test_transactions.sql').read_text(encoding='utf-8-sig'), cwd=w12_dir)
            if (stage / 'test_week12.sql').exists():
                sql('15_test_week12',
                    (stage / 'test_week12.sql').read_text(encoding='utf-8-sig'), cwd=w12_dir)

            # ---- 第 10、11 周回归 ----
            sql('16_test_week11', (week11 / 'test_week11.sql').read_text(encoding='utf-8-sig'), cwd=str(week11))
            sql('17_test_week10', (week10 / 'test_week10.sql').read_text(encoding='utf-8-sig'), cwd=str(week10))

            if not skip_pytest:
                env = dict(os.environ, DB_SERVER=server, DB_NAME=name, W2_TEST_DATABASE=name,
                           DB_EXECUTION_USER='', PYTHONIOENCODING='utf-8', PYTHONDONTWRITEBYTECODE='1',
                           W11_VERIFY_WEEK11='1', W12_VERIFY_RESTOCK='1')
                env.pop('DB_CONNECTION_STRING', None)
                with (output / 'pytest.txt').open('w', encoding='utf-8') as test_log:
                    proc = subprocess.run([sys.executable, '-m', 'pytest', '-q', '-p', 'no:cacheprovider',
                                           '--basetemp=' + str(Path(temp) / 'pytest'),
                                           '--junitxml=' + str(output / 'pytest.xml'), 'tests'],
                                          cwd=week9, env=env, stdout=test_log,
                                          stderr=subprocess.STDOUT, timeout=900)
                log = (output / 'pytest.txt').read_text(encoding='utf-8', errors='replace')
                print(log, flush=True)
                results.append({'step': 'pytest', 'exit_code': proc.returncode})
                if proc.returncode:
                    raise RuntimeError('pytest failed')
        finally:
            if created and not keep_db:
                suffix = name.removeprefix('HeyTeaStoreDB_W2Test_')
                if len(suffix) != 12 or any(c not in '0123456789abcdef' for c in suffix):
                    raise RuntimeError('Unsafe cleanup target')
                sql('99_cleanup', f'ALTER DATABASE [{name}] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; '
                                  f'DROP DATABASE [{name}];', 'master')
            if keep_db:
                print('[keep] database ' + name, flush=True)
            final = formal_snapshot(server)
            unchanged = baseline == final
            (output / 'formal-database-check.json').write_text(
                json.dumps({'before': baseline, 'after': final, 'unchanged': unchanged},
                           ensure_ascii=False, indent=2), encoding='utf-8')
            results.append({'step': 'formal_database_unchanged', 'passed': unchanged})
            completed={r['step'] for r in results if r.get('exit_code')==0}
            required_steps={'13_test_recursive','13_test_order_transaction','13_test_restock',
                            '14_test_transactions','15_test_week12','16_test_week11',
                            '17_test_week10','pytest','99_cleanup'}
            full_validation_passed=(not skipped and not keep_db and unchanged
                and required_steps.issubset(completed)
                and all(r.get('exit_code',0)==0 for r in results))
            (output / 'summary.json').write_text(
                json.dumps({'database': name, 'server': server,
                            'formal_database_modified': not unchanged,
                            'steps': results, 'skipped': skipped,
                            'database_retained':created and keep_db,
                            'full_validation_passed':full_validation_passed}, ensure_ascii=False, indent=2),
                encoding='utf-8')
            if not unchanged:
                raise RuntimeError('Formal database fingerprint changed during verification')


if __name__ == '__main__':
    main()
