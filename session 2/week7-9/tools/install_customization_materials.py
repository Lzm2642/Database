"""Install only the four user-confirmed addon material records, with zero starting stock."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess

import pyodbc


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--server',required=True)
    parser.add_argument('--database',required=True)
    parser.add_argument('--output',type=Path)
    args=parser.parse_args()
    if not re.fullmatch(r'HeyTeaStoreDB(?:_[A-Za-z0-9_]+)?',args.database):
        raise RuntimeError('Target must be the explicitly named project database or its copy')
    stage=Path(__file__).resolve().parents[1]
    output=args.output or stage/'result/customization-install';output.mkdir(parents=True,exist_ok=True)
    sqlcmd=shutil.which('sqlcmd')
    if not sqlcmd:raise RuntimeError('需要ODBC版sqlcmd')
    def snapshot():
        conn=pyodbc.connect('DRIVER={ODBC Driver 18 for SQL Server};SERVER='+args.server+';DATABASE='+args.database+
                            ';Trusted_Connection=yes;TrustServerCertificate=yes;',timeout=5)
        try:
            cur=conn.cursor()
            names=[r[0] for r in cur.execute('SELECT name FROM sys.tables WHERE is_ms_shipped=0 ORDER BY name').fetchall()]
            result={}
            for name in names:
                result[name]=list(cur.execute('SELECT COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.['+name.replace(']',']]')+']').fetchone())
            return result
        finally:conn.close()
    before=snapshot()
    process=subprocess.run([sqlcmd,'-S',args.server,'-E','-C','-b','-f','65001','-d',args.database,
                            '-i',str(stage/'sql/customization_materials.sql')],capture_output=True,timeout=60)
    (output/'sqlcmd.txt').write_bytes(process.stdout+process.stderr)
    after=snapshot()
    unchanged=all(before[t]==after[t] for t in before if t not in ('material','inventory','inventory_audit'))
    added=after['material'][0]-before['material'][0]
    audit_added=after.get('inventory_audit',[0])[0]-before.get('inventory_audit',[0])[0]
    audit_valid='inventory_audit' not in before or audit_added==added
    passed=process.returncode==0 and unchanged and audit_valid and 0<=added<=4 and after['inventory'][0]-before['inventory'][0]==added
    (output/'summary.json').write_text(json.dumps({'server':args.server,'database':args.database,'before':before,'after':after,
        'added_materials':added,'audit_rows_added':audit_added,'historical_and_other_tables_unchanged':unchanged,'passed':passed},ensure_ascii=False,indent=2),encoding='utf-8')
    if not passed:raise RuntimeError('Material install validation failed; see result/customization-install')
    print('Material records added:',added,'; historical/other tables unchanged; starting stock is zero.')


if __name__=='__main__':main()
