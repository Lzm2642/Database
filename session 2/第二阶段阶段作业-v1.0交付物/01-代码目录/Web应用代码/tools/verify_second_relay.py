"""Build a disposable v1.0 database, run tests and always remove only that database."""
import json
import re
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import uuid
import time
import pyodbc


def formal_snapshot(server):
    # A fresh checkout can run the disposable tests before creating a formal DB.
    conn = pyodbc.connect('DRIVER={ODBC Driver 18 for SQL Server};SERVER='+server+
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
            row = cur.execute('SELECT COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.['+escaped+']').fetchone()
            snapshot[table] = list(row)
        return snapshot
    finally:
        conn.close()


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    stage = Path(__file__).resolve().parents[1]
    root = stage.parents[1]
    # 交付包应脱离开发仓库独立运行，不引用第10—12周的当前源码。
    delivery = root / '02-结果目录/02-数据库迁移与回归/前置-v0.1建库脚本'
    packaged = delivery.is_dir()
    setup_dir = delivery if packaged else root / 'session 1/sql'
    migration = (root / '01-代码目录/数据库迁移脚本/migration.sql'
                 if packaged else stage.parent / 'week6/migration.sql')
    http_demo = '--http-demo' in sys.argv
    customization_preview = '--customization-preview' in sys.argv
    output = stage / ('result/http-concurrency' if http_demo else 'result/customization-preview' if customization_preview else 'result/transaction')
    label=os.environ.get('W2_TEST_RESULT_LABEL')
    if label:
        if not re.fullmatch(r'[a-zA-Z0-9_-]{1,80}',label):raise RuntimeError('Invalid result label')
        output=stage/'result'/label
    output.mkdir(parents=True, exist_ok=True)
    name = 'HeyTeaStoreDB_W2Test_' + uuid.uuid4().hex[:12]
    sqlcmd = shutil.which('sqlcmd')
    if not sqlcmd:
        raise RuntimeError('需要ODBC版sqlcmd，请先安装SQL Server命令行工具')
    server = os.environ.get('W2_TEST_SERVER', '.')
    results = []
    created = False
    preview = '--preview' in sys.argv or http_demo or customization_preview
    stop_file = stage / '.preview-stop'
    if preview and stop_file.exists():
        stop_file.unlink()
    baseline = formal_snapshot(server)
    with tempfile.TemporaryDirectory(prefix='w2-test-') as temp:
        def sql(label, source, target=name):
            path = Path(temp) / (label + '.sql')
            path.write_text(source, encoding='utf-8-sig')
            result = subprocess.run([sqlcmd, '-S', server, '-E', '-C', '-b', '-f', '65001',
                                     '-d', target, '-i', str(path), '-t', '90', '-w', '1000'],
                                    capture_output=True, timeout=240)
            (output / (label + '.txt')).write_bytes(result.stdout + result.stderr)
            results.append({'step': label, 'exit_code': result.returncode})
            if result.returncode:
                raise RuntimeError(label + ' failed; see result/transaction')

        try:
            sql('00_create', f'CREATE DATABASE [{name}];', 'master')
            created = True
            for label, file in [('01_build', '09_full_setup.sql'), ('02_constraints', 'constraint.sql'),
                                ('03_roles', 'role.sql'), ('04_views', 'view.sql')]:
                source = (setup_dir / file).read_text(encoding='utf-8-sig')
                sql(label, source.replace('HeyTeaStoreDB', name))
            sql('05_migrate', migration.read_text(encoding='utf-8-sig'))
            if packaged:
                # 在应用扩充教学原料前验证v1.0原始迁移基线。
                sql('05_migration_regression',
                    (root / '01-代码目录/数据库测试脚本/regression.sql').read_text(encoding='utf-8-sig'))
                sql('05_migration_permissions',
                    (root / '06-第六周完整内容/role_w6.sql').read_text(encoding='utf-8-sig'))
            sql('05_customization_names', (stage/'sql/customization_names.sql').read_text(encoding='utf-8-sig'))
            materials = (stage/'sql/customization_materials.sql').read_text(encoding='utf-8-sig')
            sql('06_customization_materials',materials)
            sql('07_customization_materials_idempotent',materials)
            sql('07_crystal_boba',(stage/'sql/crystal_boba.sql').read_text(encoding='utf-8-sig'))
            # 第 3 棒：应用/顾客数据库角色（role_app / role_customer）纳入测试库。
            sql('08_roles_app', (stage/'sql/role_app.sql').read_text(encoding='utf-8-sig'))
            # Fixtures need admin DDL/cleanup. Restricted runtime tests explicitly
            # enable app_user around real HTTP requests, not fixture preparation.
            env = dict(os.environ, DB_SERVER=server, DB_NAME=name, W2_TEST_DATABASE=name, DB_EXECUTION_USER='', PYTHONIOENCODING='utf-8',PYTHONDONTWRITEBYTECODE='1')
            env.pop('DB_CONNECTION_STRING',None)
            # M1 tests have real writes; all tests run only in the disposable copy.
            targets = [arg for arg in sys.argv[1:] if arg not in ('--preview','--http-demo','--customization-preview')] or ['tests']
            # Preserve live diagnostics even if the full suite reaches its timeout.
            with (output/'pytest.txt').open('w',encoding='utf-8') as test_log:
                process = subprocess.run([sys.executable, '-m', 'pytest', '-q','-p','no:cacheprovider','--basetemp='+str(Path(temp)/'pytest'), '--junitxml='+str(output/'pytest.xml'), *targets], cwd=stage,
                                         env=env, stdout=test_log, stderr=subprocess.STDOUT, timeout=900)
            log = (output/'pytest.txt').read_text(encoding='utf-8',errors='replace')
            print(log, flush=True)
            results.append({'step': 'pytest', 'exit_code': process.returncode})
            if process.returncode:
                raise RuntimeError('pytest failed')
            if customization_preview:
                sql('08_customization_demo_fixture',(stage/'sql/prepare_customization_demo.sql').read_text(encoding='utf-8-sig'))
            if preview:
                with (output/'preview-server.txt').open('w',encoding='utf-8') as server_log:
                    preview_env = dict(env, DB_EXECUTION_USER='app_user',FLASK_DEBUG='0',FLASK_PORT='5017')
                    child = subprocess.Popen([sys.executable,'run.py'],cwd=stage,env=preview_env,
                                             stdout=server_log,stderr=subprocess.STDOUT)
                    try:
                        print('PREVIEW http://127.0.0.1:5017/login (disposable database)',flush=True)
                        if http_demo:
                            from http_concurrency_demo import run
                            run(server,name,'http://127.0.0.1:5017',output)
                            results.append({'step':'real_http_concurrency_demo','passed':True})
                        else:
                            deadline = time.monotonic()+600
                            while child.poll() is None and not stop_file.exists() and time.monotonic()<deadline:
                                time.sleep(.5)
                    finally:
                        if child.poll() is None:
                            child.terminate()
                            child.wait(timeout=15)
        finally:
            if created:
                suffix = name.removeprefix('HeyTeaStoreDB_W2Test_')
                if len(suffix) != 12 or any(c not in '0123456789abcdef' for c in suffix):
                    raise RuntimeError('Unsafe cleanup target')
                sql('99_cleanup', f'ALTER DATABASE [{name}] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [{name}];', 'master')
            final = formal_snapshot(server)
            unchanged = baseline == final
            (output/'formal-database-check.json').write_text(json.dumps({'before':baseline,'after':final,
                'unchanged':unchanged},ensure_ascii=False,indent=2),encoding='utf-8')
            results.append({'step':'formal_database_unchanged','passed':unchanged})
            (output / 'summary.json').write_text(json.dumps({'database': name, 'server': server,
                'formal_database_modified': not unchanged, 'steps': results}, ensure_ascii=False, indent=2), encoding='utf-8')
            if not unchanged:
                raise RuntimeError('Formal database fingerprint changed during verification')


if __name__ == '__main__':
    main()
