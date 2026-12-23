"""原窗口脚本复现专项：SQL回归、两次实际输出、上下文守卫及自动清理。

不重跑应用全量。只创建随机副本，不写正式库；运行结果保存到
week11/result/window-replay-<随机标识>，完整工具仍从test_week11.sql接入。
"""
from pathlib import Path
import hashlib
import json
import os
import re
import subprocess
import sys
import uuid

import pyodbc


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    week11=Path(__file__).resolve().parents[1]
    root=week11.parents[1]
    token=uuid.uuid4().hex[:8]
    label='window-replay-'+token
    output=week11/'result'/label
    output.mkdir(parents=True)
    base=root/'session3/week12/result'/label
    server=os.environ.get('W2_TEST_SERVER',r'lpc:.\SQLEXPRESS')
    summary={'passed':False,'application_tests_rerun':False,'database_deleted':False}
    dbname=None

    def connect(name):
        return pyodbc.connect('DRIVER={ODBC Driver 18 for SQL Server};SERVER='+server+';DATABASE='+name+
                              ';Trusted_Connection=yes;TrustServerCertificate=yes;',autocommit=True,timeout=10)

    def rows(conn,sql):
        cur=conn.cursor()
        try:
            cur.execute(sql)
            return [list(r) for r in cur.fetchall()]
        finally:
            cur.close()

    def execute_file(conn,source):
        sets=[]
        for batch in re.split(r'^GO\s*$',source,flags=re.M|re.I):
            if not batch.strip():continue
            cur=conn.cursor()
            try:
                cur.execute(batch)
                while True:
                    if cur.description:
                        names=[r[0] for r in cur.description]
                        sets.append([dict(zip(names,r)) for r in cur.fetchall()])
                    if not cur.nextset():break
            finally:
                cur.close()
        return sets

    def fingerprint(conn):
        tables=rows(conn,'SELECT name FROM sys.tables WHERE is_ms_shipped=0 ORDER BY name')
        return {name:rows(conn,'SELECT COUNT_BIG(*),CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.['+
                          name.replace(']',']]')+']')[0] for name, in tables}

    try:
        env=dict(os.environ,W2_TEST_SERVER=server,W2_TEST_RESULT_LABEL=label,
                 W12_KEEP_DB='1',W12_SKIP_PYTEST='1',PYTHONIOENCODING='utf-8',PYTHONDONTWRITEBYTECODE='1')
        proc=subprocess.run([sys.executable,str(root/'session3/week12/tools/verify_week12.py')],
                            env=env,capture_output=True,timeout=600)
        (output/'baseline-run.txt').write_bytes(proc.stdout+proc.stderr)
        if (base/'summary.json').exists():
            data=json.loads((base/'summary.json').read_text(encoding='utf-8'))
            dbname=data['database']
            (output/'baseline-summary.json').write_bytes((base/'summary.json').read_bytes())
        if proc.returncode or dbname is None:
            raise RuntimeError('SQL基线/新窗口验收失败，见baseline-run.txt')
        if not re.fullmatch(r'HeyTeaStoreDB_W2Test_[0-9a-f]{12}',dbname):
            raise RuntimeError('Unexpected database name')
        summary.update(database=dbname,server=server,sql_regression_exit=proc.returncode,
                       baseline_result=str(base.relative_to(root)))
        # 复制统一SQL输出，保留本文件被真实:r执行的三个结果及后续断言。
        (output/'week11-unified.txt').write_bytes((base/'16_test_week11.txt').read_bytes())
        source=(week11/'window_query.sql').read_text(encoding='utf-8-sig')
        summary['window_source_sha256']=hashlib.sha256(source.encode('utf-8')).hexdigest()
        conn=connect(dbname)
        try:
            before=fingerprint(conn)
            original_database=rows(conn,'SELECT DB_NAME()')[0][0]
            first=execute_file(conn,source)
            second=execute_file(conn,source)
            final_database=rows(conn,'SELECT DB_NAME()')[0][0]
            assert original_database==final_database==dbname
            assert first==second and [len(s) for s in first]==[11,20,20]
            assert rows(conn,'SELECT @@TRANCOUNT')[0][0]==0
            after=fingerprint(conn)
            assert before==after,'只读查询改变了业务表'
            (output/'actual-window-results.json').write_text(json.dumps({
                'database_before':original_database,'database_after':final_database,
                'rank':first[0],'cumulative':first[1],'moving':first[2],
                'repeat_identical':True},ensure_ascii=False,indent=2,default=str)+'\n',encoding='utf-8')
            (output/'business-table-check.json').write_text(json.dumps({
                'before':before,'after':after,'unchanged':True},ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
            summary.update(context_unchanged=True,result_rows=[11,20,20],repeat_identical=True,
                           business_tables_unchanged=True,open_transactions=0)
        finally:
            conn.close()
        conn=connect('master')
        try:
            try:
                execute_file(conn,source)
            except pyodbc.Error as exc:
                assert '52100' in str(exc),str(exc)
                summary['master_guard_rejected']=True
                summary['guard_error']=str(exc)
            else:
                raise AssertionError('master上下文未被拒绝')
        finally:
            conn.close()
        summary['passed']=True
    finally:
        if dbname:
            if not re.fullmatch(r'HeyTeaStoreDB_W2Test_[0-9a-f]{12}',dbname):
                raise RuntimeError('Unsafe cleanup target')
            conn=connect('master')
            try:
                conn.execute('ALTER DATABASE ['+dbname+'] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE ['+dbname+'];')
                summary['database_deleted']=conn.execute('SELECT DB_ID(?)',dbname).fetchone()[0] is None
            finally:
                conn.close()
        (output/'summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    assert summary['database_deleted']
    print(json.dumps({'result':str(output.relative_to(root)),**summary},ensure_ascii=False,indent=2))


if __name__=='__main__':
    main()
