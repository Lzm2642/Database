"""王鹏杰隔离专项：真实双会话、监控连接、实际补货过程及自动清理。
不运行同学的固定W13Test库，不修改RCSI；按显式交错顺序执行而非固定睡眠放行。
"""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import uuid
import pyodbc


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    stage=Path(__file__).resolve().parents[1];root=stage.parents[1]
    token=uuid.uuid4().hex[:8];label='w13-isolation-'+token
    output=stage/'result/isolation'/('run-'+token);output.mkdir(parents=True)
    base=root/'session3/week12/result'/label
    server=os.environ.get('W2_TEST_SERVER',r'.\SQLEXPRESS')
    dbname=None;connections=[];events=[];results=[];pool=ThreadPoolExecutor(max_workers=1)
    summary={'passed':False,'output':str(output.relative_to(root))}
    def connect(db):
        return pyodbc.connect('DRIVER={ODBC Driver 18 for SQL Server};SERVER='+server+';DATABASE='+db+
            ';Trusted_Connection=yes;TrustServerCertificate=yes;',autocommit=True,timeout=10)
    def rows(conn,sql,params=()):
        c=conn.cursor()
        try:
            c.execute(sql,params)
            if not c.description:return []
            return [dict(zip([x[0] for x in c.description],r)) for r in c.fetchall()]
        finally:c.close()
    def run(conn,sql):return rows(conn,sql)
    def log(step,data):events.append({'step':step,'utc':datetime.now(timezone.utc).isoformat(),'data':data})
    def blocks(name):
        return [s for s in re.split(r'^GO\s*$',(stage/name).read_text(encoding='utf-8-sig'),flags=re.M|re.I) if s.strip()]
    da,db,ra,rb=[blocks(n) for n in ('exp_dirty_A.sql','exp_dirty_B.sql','exp_repeatable_A.sql','exp_repeatable_B.sql')]
    def step(conn,label,text):
        log(label+' start',None)
        c=conn.cursor();sets=[]
        try:
            c.execute(text)
            while True:
                if c.description:
                    names=[x[0] for x in c.description]
                    sets.append([dict(zip(names,r)) for r in c.fetchall()])
                if not c.nextset():break
        finally:c.close()
        log(label+' completed',sets)
        return [r for data in sets for r in data]
    # 补货过程先返回入库量5，最后的SELECT才是库存；取最后一个quantity。
    def q(result):return next(r['quantity'] for r in reversed(result) if 'quantity' in r)
    def value(conn,hint=''):
        return rows(conn,'SELECT quantity FROM dbo.inventory '+hint+' WHERE material_id=2')[0]['quantity']
    def business_state(conn):
        return {t:rows(conn,'SELECT * FROM dbo.['+t+'] ORDER BY 1') for t in
            ('inventory','material_batch','inventory_log','restock_request','restock_record','inventory_audit')}
    def document_state():
        return rows(observer,"""SELECT r.request_id,r.material_id,r.quantity,r.status,r.received_time,
            (SELECT COUNT(*) FROM dbo.restock_record x WHERE x.request_id=r.request_id) AS record_count
            FROM dbo.restock_request r JOIN dbo.w13_isolation_fixture f ON f.request_id=r.request_id""")
    def blocked(observer,waiter,holder):
        until=time.monotonic()+8
        while time.monotonic()<until:
            r=rows(observer,'SELECT session_id,blocking_session_id,wait_type,wait_time,wait_resource FROM sys.dm_exec_requests WHERE session_id=?',(waiter,))
            if r and r[0]['blocking_session_id']==holder:
                locks=rows(observer,"""SELECT l.request_session_id,l.resource_type,l.request_mode,l.request_status,
                    l.resource_description,OBJECT_NAME(p.object_id) AS table_name
                    FROM sys.dm_tran_locks l LEFT JOIN sys.partitions p ON p.hobt_id=l.resource_associated_entity_id
                    WHERE l.request_session_id IN (?,?) AND l.resource_database_id=DB_ID()""",(holder,waiter))
                log('blocking evidence',{'requests':r,'locks':locks})
                return r
            time.sleep(.05)
        raise AssertionError('没有捕获预期的真实阻塞')
    try:
        env=dict(os.environ,W2_TEST_SERVER=server,W2_TEST_RESULT_LABEL=label,W12_SKIP_PYTEST='1',W12_KEEP_DB='1',PYTHONIOENCODING='utf-8')
        p=subprocess.run([sys.executable,str(root/'session3/week12/tools/verify_week12.py')],env=env,capture_output=True,timeout=360)
        (output/'baseline-build.txt').write_bytes(p.stdout+p.stderr)
        if (base/'summary.json').exists():
            baseline=json.loads((base/'summary.json').read_text(encoding='utf-8'));dbname=baseline['database']
            (output/'baseline-summary.json').write_text(json.dumps(baseline,ensure_ascii=False,indent=2),encoding='utf-8')
        if p.returncode:raise RuntimeError('基础SQL构建失败')
        assert re.fullmatch(r'HeyTeaStoreDB_W2Test_[0-9a-f]{12}',dbname)
        a,b,observer=[connect(dbname) for _ in range(3)];connections=[a,b,observer]
        for conn in connections:run(conn,'SET QUOTED_IDENTIFIER ON; SET LOCK_TIMEOUT 30000; SET TRANSACTION ISOLATION LEVEL READ COMMITTED;')
        aid=rows(a,'SELECT @@SPID AS id')[0]['id'];bid=rows(b,'SELECT @@SPID AS id')[0]['id'];assert aid!=bid
        metadata=rows(observer,"""SELECT @@VERSION AS version,DB_NAME() AS database_name,
            is_read_committed_snapshot_on AS rcsi FROM sys.databases WHERE database_id=DB_ID()""")[0]
        summary.update(database=dbname,metadata=metadata,A_spid=aid,B_spid=bid,monitor_spid=rows(observer,'SELECT @@SPID AS id')[0]['id'])
        log('initial sessions',rows(observer,'SELECT session_id,transaction_isolation_level FROM sys.dm_exec_sessions WHERE session_id IN (?,?)',(aid,bid)))
        reset_sql=(stage/'isolation_reset.sql').read_text(encoding='utf-8-sig')
        reset_sql=re.sub(r'^GO\s*$','',reset_sql,flags=re.M|re.I)
        def reset():
            c=observer.cursor();c.execute(reset_sql)
            while c.nextset():pass
            c.close();assert value(observer)==10
            baseline_rows=rows(observer,"""SELECT i.material_id,i.quantity,SUM(b.remaining_quantity) AS batch_remaining
                FROM dbo.inventory i JOIN dbo.material_batch b ON b.material_id=i.material_id
                WHERE i.material_id IN(2,3) GROUP BY i.material_id,i.quantity ORDER BY i.material_id""")
            assert [(r['quantity'],r['batch_remaining']) for r in baseline_rows]==[(10,10),(8,8)]
            log('reset P10 Q8 and batch consistency',baseline_rows)
            log('reset approved request',document_state())
        # 1. 脏读：补货真实写入后保持外层事务，观察回滚。
        reset();before=business_state(observer);step(a,'dirty A1',da[0])
        dirty=q(step(b,'dirty B1',db[0]));assert dirty==15
        step(a,'dirty A2 rollback',da[1]);after=q(step(b,'dirty B2',db[1]));assert after==10
        assert business_state(observer)==before
        log('rollback restores request/batch/log/audit',document_state())
        results.append({'case':'dirty_read','first':str(dirty),'after_rollback':str(after),'six_business_tables_restored':True})
        run(b,'SET TRANSACTION ISOLATION LEVEL READ COMMITTED;')
        # 2/3. 原生RC与显式锁式RC，不改数据库选项。
        for forced in (False,True):
            reset();step(a,'RC A1 uncommitted receipt',da[0])
            f=pool.submit(step,b,'RC B4 locked read' if forced else 'RC B3 native read',db[3] if forced else db[2])
            should_wait=forced or not metadata['rcsi']
            if should_wait:
                blocked(observer,bid,aid);assert not f.done()
            else:assert q(f.result(timeout=5))==10
            step(a,'RC A2 rollback',da[1]);v=q(f.result(timeout=10));assert v==10
            results.append({'case':'rc_lock_hint' if forced else 'read_committed','wait_observed':bool(should_wait),'read':str(v)})
        # 4. RC同一事务两次读取不同已提交值。
        reset();first=q(step(a,'nonrepeatable A1',ra[0]))
        step(b,'nonrepeatable B1 commit',rb[0]);second=q(step(a,'nonrepeatable A2 commit',ra[1]))
        assert (first,second)==(10,15)
        doc=document_state();assert doc[0]['status']=='已入库' and doc[0]['record_count']==1
        log('RC committed receipt document',doc)
        results.append({'case':'nonrepeatable_read','first':str(first),'second':str(second)})
        # 5. RR保护已读取行，B更新等待A提交。
        reset();first=q(step(a,'repeatable A3',ra[2]));f=pool.submit(step,b,'repeatable B2 commit',rb[1])
        blocked(observer,bid,aid);assert not f.done();second=q(step(a,'repeatable A4 commit',ra[3]))
        assert (first,second)==(10,10);assert q(f.result(timeout=10))==15
        assert value(observer)==15
        doc=document_state();assert doc[0]['status']=='已入库' and doc[0]['record_count']==1
        log('RR released receipt document',doc)
        results.append({'case':'repeatable_read','first':str(first),'second':str(second),'B_wait_observed':True,'after_B_commit':'15.00'})
        cleanup=re.sub(r'^GO\s*$','',(stage/'isolation_cleanup.sql').read_text(encoding='utf-8-sig'),flags=re.M|re.I)
        final_sessions=[]
        for conn,name in ((a,'A'),(b,'B')):
            step(conn,'cleanup '+name,cleanup)
            final_sessions+=rows(conn,"""SELECT @@SPID AS session_id,@@TRANCOUNT AS open_transactions,
                @@LOCK_TIMEOUT AS lock_timeout,transaction_isolation_level
                FROM sys.dm_exec_sessions WHERE session_id=@@SPID""")
        summary['final_sessions']=final_sessions
        assert all(x['transaction_isolation_level']==2 for x in summary['final_sessions'])
        assert all(x['open_transactions']==0 and x['lock_timeout']==-1 for x in final_sessions)
        assert rows(observer,'SELECT is_read_committed_snapshot_on AS r FROM sys.databases WHERE database_id=DB_ID()')[0]['r']==metadata['rcsi']
        summary.update(passed=True,cases=results,rcsi_unchanged=True)
    finally:
        # 先释放A的事务，再等B退出，避免留下阻塞连接。
        if connections:
            try:run(connections[0],'IF @@TRANCOUNT>0 ROLLBACK;')
            except pyodbc.Error:pass
        pool.shutdown(wait=True)
        for conn in connections:
            try:run(conn,'IF @@TRANCOUNT>0 ROLLBACK; SET TRANSACTION ISOLATION LEVEL READ COMMITTED;')
            finally:conn.close()
        if dbname:
            assert re.fullmatch(r'HeyTeaStoreDB_W2Test_[0-9a-f]{12}',dbname)
            c=connect('master')
            try:
                c.execute('ALTER DATABASE ['+dbname+'] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE ['+dbname+'];')
                summary['database_deleted']=c.execute('SELECT DB_ID(?)',dbname).fetchone()[0] is None
            finally:c.close()
        summary['events']=events
        (output/'summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2,default=str),encoding='utf-8')
        (stage/'result/isolation/latest.json').write_text(json.dumps({'run':output.name,'passed':summary['passed']},ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps({k:v for k,v in summary.items() if k!='events'},ensure_ascii=False,indent=2,default=str))


if __name__=='__main__':main()
