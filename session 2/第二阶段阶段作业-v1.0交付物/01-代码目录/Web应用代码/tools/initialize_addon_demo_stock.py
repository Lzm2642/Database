"""Explicit opt-in teaching stock, with audit evidence and no automatic refill."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from app import db
from app.config import Config
from verify_second_relay import formal_snapshot


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    parser=argparse.ArgumentParser()
    parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args()
    if Config.DB_NAME!='HeyTeaStoreDB' or os.environ.get('DB_CONNECTION_STRING') or Config.DB_TRUSTED_CONNECTION.lower()!='yes':
        raise RuntimeError('请明确使用DB_SERVER/DB_NAME指向Windows认证的HeyTeaStoreDB；其他环境管理员手动执行SQL')
    sqlcmd=shutil.which('sqlcmd')
    if not sqlcmd:raise RuntimeError('需要ODBC版sqlcmd')
    before=formal_snapshot(Config.DB_SERVER)
    if before is None or len(before)!=19:raise RuntimeError('需要已迁移的v1.0数据库')
    def unchanged_parts():
        return {
            'other_inventory':db.query_one("""SELECT COUNT_BIG(*) AS n,CHECKSUM_AGG(BINARY_CHECKSUM(i.material_id,i.quantity,i.safety_stock,i.storage_location)) AS hash
                FROM dbo.inventory i JOIN dbo.material m ON m.material_id=i.material_id
                WHERE m.material_code NOT IN ('M019','M020','M021','M022')"""),
            'other_logs':db.query_one("""SELECT COUNT_BIG(*) AS n,CHECKSUM_AGG(BINARY_CHECKSUM(*)) AS hash
                FROM dbo.inventory_log WHERE remark IS NULL OR remark NOT LIKE N'DEMO-ADDON-INITIAL-v1%'""")}
    unaffected=unchanged_parts()
    stage=Path(__file__).resolve().parents[1]
    result=subprocess.run([sqlcmd,'-S',Config.DB_SERVER,'-d',Config.DB_NAME,'-E','-C','-I','-b','-f','65001',
                           '-i',str(stage/'sql/addon_demo_stock.sql')],capture_output=True,timeout=90)
    after=formal_snapshot(Config.DB_SERVER)
    other_tables_unchanged=all(before[t]==after[t] for t in before if t not in ('inventory','inventory_log'))
    report={'exit_code':result.returncode,'other_tables_unchanged':other_tables_unchanged,
            'other_inventory_and_logs_unchanged':unaffected==unchanged_parts(),
            'materials':db.query_all("""SELECT m.material_code,m.material_name,m.unit,i.quantity,i.safety_stock
                FROM dbo.material m JOIN dbo.inventory i ON i.material_id=m.material_id
                WHERE m.material_code IN ('M019','M020','M021','M022') ORDER BY m.material_code"""),
            'teaching_receipts':db.query_all("""SELECT material_id,change_type,quantity,employee_id,remark
                FROM dbo.inventory_log WHERE remark LIKE N'DEMO-ADDON-INITIAL-v1%' ORDER BY material_id""")}
    args.output.mkdir(parents=True,exist_ok=True)
    (args.output/'formal-demo-stock.json').write_text(json.dumps(report,ensure_ascii=False,indent=2,default=str),encoding='utf-8')
    (args.output/'formal-demo-stock.txt').write_text((result.stdout+result.stderr).decode('utf-8',errors='replace'),encoding='utf-8')
    print(json.dumps(report,ensure_ascii=False,indent=2,default=str))
    if result.returncode or not other_tables_unchanged or unaffected!=unchanged_parts():
        raise RuntimeError('教学备料未通过；请查看证据，不自动重试补库')


if __name__=='__main__':main()
