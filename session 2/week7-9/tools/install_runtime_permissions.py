"""Install runtime roles using administrator credentials; preserve business data."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from app import db
from app.config import Config
from verify_second_relay import formal_snapshot


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    sqlcmd = shutil.which('sqlcmd')
    if not sqlcmd:
        raise RuntimeError('需要安装ODBC版sqlcmd')
    # This installer uses the configured Windows authentication server/database.
    # Never print an override connection string or silently target another server.
    if __import__('os').environ.get('DB_CONNECTION_STRING') or Config.DB_TRUSTED_CONNECTION.lower() != 'yes':
        raise RuntimeError('本安装器仅支持DB_SERVER/DB_NAME指定的Windows认证；其他部署请管理员手动执行role_app.sql')
    if Config.DB_NAME != 'HeyTeaStoreDB':
        raise RuntimeError('正式库安装器仅操作HeyTeaStoreDB；测试库由验证入口创建并安装角色')
    before = formal_snapshot(Config.DB_SERVER)
    if before is None or len(before) != 19:
        raise RuntimeError('请先按README完成v1.0数据库迁移')
    stage = Path(__file__).resolve().parents[1]
    result = subprocess.run([sqlcmd, '-S', Config.DB_SERVER, '-E', '-C', '-I', '-b', '-f', '65001',
                             '-d', Config.DB_NAME, '-i', str(stage/'sql/role_app.sql')],
                            capture_output=True, timeout=90)
    after = formal_snapshot(Config.DB_SERVER)
    report = {'role_script_exit_code': result.returncode, 'business_data_unchanged': before == after}
    if result.returncode == 0 and before == after:
        # Use the application's normal default path, not a one-off EXECUTE AS test.
        Config.DB_EXECUTION_USER = 'app_user'
        report['runtime'] = db.query_one("""SELECT USER_NAME() AS execution_user,
            IS_MEMBER('role_app') AS role_app, IS_MEMBER('db_owner') AS db_owner,
            HAS_PERMS_BY_NAME('dbo.product','OBJECT','INSERT') AS product_insert,
            HAS_PERMS_BY_NAME('dbo.orders','OBJECT','DELETE') AS orders_delete,
            HAS_PERMS_BY_NAME('dbo.employee','OBJECT','UPDATE') AS employee_update,
            HAS_PERMS_BY_NAME(DB_NAME(),'DATABASE','CREATE TABLE') AS create_table""")
    if args.output:
        args.output.mkdir(parents=True, exist_ok=True)
        (args.output/'runtime-install.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
        (args.output/'runtime-role-install.txt').write_text((result.stdout+result.stderr).decode('utf-8',errors='replace'),encoding='utf-8')
    print(json.dumps(report,ensure_ascii=False,indent=2))
    if result.returncode or before != after:
        raise RuntimeError('角色安装未通过或业务数据发生变化，请检查输出记录')


if __name__ == '__main__':
    main()
