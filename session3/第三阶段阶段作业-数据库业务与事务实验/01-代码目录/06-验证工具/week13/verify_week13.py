"""第 13 周并发实验验证：一次性随机库 → 基线 → 死锁/改进/抢库存 → 第 10—12 周回归 → 删库。

与第 10—12 周脚本同一套安全约束：
  · 只在随机一次性库 HeyTeaStoreDB_W2Test_<12hex> 内建对象、跑实验；
  · 正式库 HeyTeaStoreDB 只做前后指纹比对，绝不写入；
  · 结束时删除一次性库（W13_KEEP_DB=1 时保留，便于排查）。

并发实验一律「真实交错」，不把 A/B 两个会话写进一个脚本顺序执行：
  · 每个 A/B 会话一条独立连接，用事件控制谁先走、谁等谁；
  · 监控连接读 sys.dm_exec_requests / sys.dm_tran_locks 取阻塞与锁证据；
  · 每轮先跑 00_reset_week13_test.sql 重置 P=10 / Q=8，结束检查 @@TRANCOUNT=0。

实验清单（对应分工 §3.3 第 6、7、8 行）：
  1. 死锁（反面样本）：A 先 P 后 Q、B 先 Q 后 P → 循环等待 → 1205
  2. 改进：两边按 material_id 升序 → 只剩普通等待，没有 1205、没有反向循环
  3. 抢库存（真实业务）：两会话各调用 dbo.sp_complete_order → 一单成功一单 54004
  4. 回归：第 12 周统一入口 → 第 13 周统一入口 → 第 11 周 → 第 10 周 → pytest 全量

环境变量：
  W2_TEST_SERVER        SQL Server 实例，默认 lpc:.\\SQLEXPRESS（本机共享内存）
  W2_TEST_RESULT_LABEL  输出目录名，默认 result/final
  W13_KEEP_DB=1         保留一次性库（排查用）
  W13_SKIP_PYTEST=1     跳过 pytest 全量回归
  W13_SKIP_REGRESSION=1 跳过第 10—12 周 SQL 回归（仅排查并发实验用）
  W13_PREPARE_ONLY=1   只建手工实验副本，必须同时设W13_KEEP_DB=1（非验收）
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

import pyodbc

DRIVER = 'DRIVER={ODBC Driver 18 for SQL Server};SERVER={server};DATABASE={db};' \
         'Trusted_Connection=yes;TrustServerCertificate=yes;'
P, Q = 2, 3                     # 分工 §3.1：真实原料 P/Q 的 material_id（抢库存段仍用真实原料 3）
P_STOCK, Q_STOCK = 10, 8        # P/Q 基线库存（分工 §3.1 / §3.3）
E3, E2 = 89, 90                 # 死锁演示库存行（90=P、89=Q，必须大于本库现有最大编号）


def dsn(server, db):
    return DRIVER.replace('{server}', server).replace('{db}', db)


def formal_snapshot(server):
    """正式库 19 表指纹；只读，不写。"""
    conn = pyodbc.connect(dsn(server, 'master'), timeout=5)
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


def connect(server, db):
    return pyodbc.connect(dsn(server, db), autocommit=True, timeout=15)


def new_connection(server, db):
    """每个「会话」自己一条连接；需要时连完再关，不依赖 GC 回收。"""
    return pyodbc.connect(dsn(server, db), autocommit=True, timeout=15)


def rows(conn, sql, params=()):
    cur = conn.cursor()
    try:
        cur.execute(sql, params)
        if not cur.description:
            return []
        names = [c[0] for c in cur.description]
        return [dict(zip(names, r)) for r in cur.fetchall()]
    finally:
        cur.close()


def value(conn, sql, params=()):
    result = rows(conn, sql, params)
    return list(result[0].values())[0] if result else None


def run_batch(conn, sql):
    """执行一段脚本（可能含多语句）；按 GO 分批，因为 pyodbc 不认 GO。"""
    sets = []
    for block in re.split(r'^GO\s*$', sql, flags=re.M | re.I):
        if not block.strip():
            continue
        cur = conn.cursor()
        try:
            cur.execute(block)
            while True:
                if cur.description:
                    names = [c[0] for c in cur.description]
                    sets.append([dict(zip(names, r)) for r in cur.fetchall()])
                if not cur.nextset():
                    break
        finally:
            cur.close()
    return sets


def split_blocks(path):
    text = Path(path).read_text(encoding='utf-8-sig')
    return [b for b in re.split(r'^GO\s*$', text, flags=re.M | re.I) if b.strip()]


class Session:
    """一个「逻辑会话」：A / B 各自固定一条长连接（模拟两个 SSMS 窗口）。

    死锁后连接仍可用，事务状态由实际CATCH结果记录；
    后续步骤要在本会话继续执行，所以每段 step 结束后显式清理未结事务。
    """

    def __init__(self, conn, name, db, server):
        self.conn, self.name, self.db, self.server = conn, name, db, server
        # 只在 timeout 被调用（A2/B2 这种会撞锁的块）：锁请求超时要短，别把失败拖成分钟级。
        # 默认不设——采集阻塞证据的块要一直等，否则等待还没被看见就超时了。
        self.prefix = 'SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET XACT_ABORT OFF; ' \
                      'SET TRANSACTION ISOLATION LEVEL READ COMMITTED;'
        self.step(self.prefix)
        self.spid = value(conn, 'SELECT @@SPID AS id')

    def timeout(self, seconds):
        self.step('SET LOCK_TIMEOUT %d;' % seconds)

    def step(self, sql, timed=False):
        """执行一个脚本块并返回其各结果集的行。

        timed=True 时给每行补 `step_seconds`（这一块实际耗时）：
        用于「普通等待」的机械证据——被挡住的那一方必然耗时更长，
        不必赌采样窗口能否恰好抓到阻塞瞬间。
        """
        started = time.monotonic()
        sets = run_batch(self.conn, sql)
        elapsed = time.monotonic() - started
        out = [r for data in sets for r in data]
        if timed:
            for row in out:
                row['step_seconds'] = round(elapsed, 3)
        return out

    def scalar(self, sql, params=()):
        return value(self.conn, sql, params)

    def reset_connection(self):
        """连接被孤儿事务卡住时换一条新连接（SPID 会变，需重新记录）。"""
        try:
            self.conn.close()
        except pyodbc.Error:
            pass
        self.conn = new_connection(self.server, self.db)
        self.step(self.prefix)
        self.spid = value(self.conn, 'SELECT @@SPID AS id')

    def rollback_all(self):
        try:
            rows(self.conn, 'IF @@TRANCOUNT>0 ROLLBACK;')
        except pyodbc.Error:
            try:
                self.reset_connection()
            except pyodbc.Error:
                pass


def prepare_deadlock_fixture(conn):
    """自动与手工共用同一初始化SQL，不推测未取证的锁内部机制。"""
    source = Path(__file__).resolve().parents[1] / 'prepare_deadlock_week13.sql'
    run_batch(conn, source.read_text(encoding='utf-8-sig'))


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    stage = Path(__file__).resolve().parents[1]            # session3/week13
    root = stage.parents[1]
    week9 = root / 'session 2/week7-9'
    week10 = root / 'session3/week10'
    week11 = root / 'session3/week11'
    week12 = root / 'session3/week12'

    required = ('00_reset_week13_test.sql', 'exp_deadlock_A.sql', 'exp_deadlock_B.sql',
                'exp_deadlock_fixed_A.sql', 'exp_deadlock_fixed_B.sql',
                'exp_stock_race_biz_A.sql', 'exp_stock_race_biz_B.sql', 'test_week13.sql',
                'prepare_deadlock_week13.sql', 'prepare_business_week13.sql',
                'cleanup_week13_test.sql', 'exp_lock_wait_biz_A.sql', 'exp_lock_wait_biz_B.sql',
                'exp_dirty_A.sql', 'exp_dirty_B.sql', 'exp_repeatable_A.sql', 'exp_repeatable_B.sql',
                'isolation_reset.sql', 'isolation_cleanup.sql', 'tools/verify_isolation.py')
    missing = [p for p in required if not (stage / p).is_file()]
    if missing:
        raise RuntimeError('第13周交付文件缺失，拒绝部分验收：' + ', '.join(missing))

    output = stage / 'result' / 'final'
    label = os.environ.get('W2_TEST_RESULT_LABEL')
    if label:
        if not re.fullmatch(r'[a-zA-Z0-9_-]{1,80}', label):
            raise RuntimeError('Invalid result label')
        output = output.parent / label
    output.mkdir(parents=True, exist_ok=True)

    keep_db = os.environ.get('W13_KEEP_DB') == '1'
    prepare_only = os.environ.get('W13_PREPARE_ONLY') == '1'
    if prepare_only and not keep_db:
        raise RuntimeError('仅初始化时必须设W13_KEEP_DB=1保留手工副本')
    skip_pytest = os.environ.get('W13_SKIP_PYTEST') == '1'
    skip_regression = os.environ.get('W13_SKIP_REGRESSION') == '1'
    server = os.environ.get('W2_TEST_SERVER', r'lpc:.\SQLEXPRESS')
    sqlcmd = shutil.which('sqlcmd')
    if not sqlcmd:
        raise RuntimeError('需要 ODBC 版 sqlcmd，请先安装 SQL Server 命令行工具')

    name = 'HeyTeaStoreDB_W2Test_' + uuid.uuid4().hex[:12]
    results, skipped, events = [], [], []
    baseline = formal_snapshot(server)
    created = False
    if prepare_only:
        skipped.append({'step':'experiments','reason':'W13_PREPARE_ONLY=1，仅初始化手工副本'})
    if skip_pytest:
        skipped.append({'step': 'pytest', 'reason': 'W13_SKIP_PYTEST=1，仅SQL排查，非完整验收'})
    if skip_regression:
        skipped.append({'step': 'week10_12_regression',
                        'reason': 'W13_SKIP_REGRESSION=1，仅跑并发实验，非完整验收'})

    def log(step, data=None):
        events.append({'step': step, 'utc': datetime.now(timezone.utc).isoformat(), 'data': data})

    with tempfile.TemporaryDirectory(prefix='w2-week13-') as temp:
        def sql(tag, source, target=name, cwd=stage):
            path = Path(temp) / (tag + '.sql')
            path.write_text(source, encoding='utf-8-sig')
            proc = subprocess.run([sqlcmd, '-S', server, '-E', '-C', '-b', '-f', '65001',
                                   '-d', target, '-i', str(path), '-t', '120', '-w', '1000'],
                                  cwd=cwd, capture_output=True, timeout=600)
            (output / (tag + '.txt')).write_bytes(proc.stdout + proc.stderr)
            results.append({'step': tag, 'exit_code': proc.returncode})
            if proc.returncode:
                raise RuntimeError(tag + ' failed; see ' + str(output / (tag + '.txt')))
            return proc.stdout.decode('utf-8', 'replace')

        def file_sql(tag, path, cwd=stage, target=name):
            if not path.exists():
                raise RuntimeError('必需文件缺失：' + str(path.relative_to(root)))
            return sql(tag, path.read_text(encoding='utf-8-sig'), target=target, cwd=cwd)

        def install_all(target, prefix):
            """在 target 上装第 1—12 周的全部对象（与第 12 周 verify 的安装链一致）。

            prefix 用来区分两个库的日志文件：并发实验库用 '01_'—'04_'，
            回归库用 'R1_' 之类，避免互相覆盖同一个 txt。
            """
            for tag, file in [(prefix + 'build', '09_full_setup.sql'),
                              (prefix + 'constraints', 'constraint.sql'),
                              (prefix + 'roles', 'role.sql'), (prefix + 'views', 'view.sql')]:
                src = (root / 'session 1/sql' / file).read_text(encoding='utf-8-sig')
                sql(tag, src.replace('HeyTeaStoreDB', target), target=target)
            file_sql(prefix + 'migrate', root / 'session 2/week6/migration.sql', target=target)
            file_sql(prefix + 'customization_names', week9 / 'sql/customization_names.sql', target=target)
            materials = (week9 / 'sql/customization_materials.sql').read_text(encoding='utf-8-sig')
            sql(prefix + 'customization_materials', materials, target=target)
            sql(prefix + 'customization_materials_idempotent', materials, target=target)
            file_sql(prefix + 'crystal_boba', week9 / 'sql/crystal_boba.sql', target=target)
            file_sql(prefix + 'roles_app', week9 / 'sql/role_app.sql', target=target)
            file_sql(prefix + 'migration_week10', week10 / 'migration_week10.sql', target=target)
            file_sql(prefix + 'function_discount', week10 / 'function.sql', target=target)
            file_sql(prefix + 'procedure_discount', week10 / 'procedure.sql', target=target)
            triggers = (week11 / 'trigger.sql').read_text(encoding='utf-8-sig')
            sql(prefix + 'week11_triggers', triggers, target=target)
            sql(prefix + 'week11_triggers_idempotent', triggers, target=target)
            file_sql(prefix + 'migration_week12', week12 / 'migration_week12.sql', target=target)
            file_sql(prefix + 'recursive_query', week12 / 'recursive_query.sql', target=target)
            order_sql = (week12 / 'order_transaction.sql').read_text(encoding='utf-8-sig')
            sql(prefix + 'order_transaction', order_sql, target=target)
            sql(prefix + 'order_transaction_idempotent', order_sql, target=target)
            file_sql(prefix + 'migration_restock', week12 / 'migration_restock_week12.sql', target=target)
            restock_sql = (week12 / 'restock_transaction.sql').read_text(encoding='utf-8-sig')
            sql(prefix + 'restock_transaction', restock_sql, target=target)
            sql(prefix + 'restock_transaction_idempotent', restock_sql, target=target)

        conns = []
        pool = None
        try:
            # ---------------- 1. 建库与第 1—12 周对象 ----------------
            sql('00_create', f'CREATE DATABASE [{name}];', 'master')
            created = True
            install_all(name, '01_')

            # ---------------- 2. 基线自检 ----------------
            out = sql('05_reset_baseline', (stage / '00_reset_week13_test.sql').read_text(encoding='utf-8-sig'))
            if 'open_transactions' not in out:
                raise RuntimeError('基线重置没有输出自检结果')
            log('baseline reset output', out.strip().splitlines()[-6:])
            if prepare_only:
                file_sql('05_prepare_deadlock',stage/'prepare_deadlock_week13.sql')
                print('[manual] database '+name,flush=True)
                return

            observer = connect(server, name)
            a = Session(connect(server, name), 'A', name, server)
            b = Session(connect(server, name), 'B', name, server)
            conns = [observer, a, b]
            meta = rows(observer, """SELECT @@VERSION AS version, DB_NAME() AS database_name,
                    (SELECT is_read_committed_snapshot_on FROM sys.databases
                      WHERE database_id=DB_ID()) AS rcsi""")[0]
            meta['version'] = meta['version'].splitlines()[0]
            sessions = rows(observer, """SELECT session_id, transaction_isolation_level
                    FROM sys.dm_exec_sessions WHERE session_id IN (?,?)""", (a.spid, b.spid))
            assert a.spid != b.spid, f'两个会话 SPID 重复：{a.spid}'
            log('metadata', {'db': meta, 'A_spid': a.spid, 'B_spid': b.spid, 'sessions': sessions})

            reset_sql = (stage / '00_reset_week13_test.sql').read_text(encoding='utf-8-sig')

            def reset():
                run_batch(observer, reset_sql)
                assert (value(observer, 'SELECT quantity FROM dbo.inventory WHERE material_id=?', (P,)),
                        value(observer, 'SELECT quantity FROM dbo.inventory WHERE material_id=?', (Q,))) \
                    == (P_STOCK, Q_STOCK)
                inv = rows(observer, """SELECT i.material_id, i.quantity,
                        SUM(b.remaining_quantity) AS batch_total
                        FROM dbo.inventory i JOIN dbo.material_batch b ON b.material_id=i.material_id
                        WHERE i.material_id IN (?,?) GROUP BY i.material_id, i.quantity
                        ORDER BY i.material_id""", (P, Q))
                assert [(r['quantity'], r['batch_total']) for r in inv] == [(P_STOCK, P_STOCK),
                                                                           (Q_STOCK, Q_STOCK)], inv
                assert value(observer, 'SELECT @@TRANCOUNT AS n') == 0

            def lock_snapshot(label):
                locks = rows(observer, """SELECT l.request_session_id,l.resource_type,
                    l.request_mode,l.request_status,l.resource_description,
                    l.resource_associated_entity_id,
                    COALESCE(OBJECT_NAME(p.object_id),CASE WHEN l.resource_type='OBJECT'
                        THEN OBJECT_NAME(CONVERT(INT,l.resource_associated_entity_id)) END) AS table_name
                    FROM sys.dm_tran_locks l LEFT JOIN sys.partitions p
                    ON p.hobt_id=l.resource_associated_entity_id
                    WHERE l.request_session_id IN (?,?) AND l.resource_database_id=DB_ID()
                    ORDER BY l.request_session_id,l.resource_type""",(a.spid,b.spid))
                log(label,locks)
                return locks

            def wait_blocked(waiter,holder,timeout=8):
                until=time.monotonic()+timeout
                while time.monotonic()<until:
                    requests=rows(observer,"""SELECT session_id,blocking_session_id,wait_type,
                        wait_time,wait_resource FROM sys.dm_exec_requests WHERE session_id=?""",(waiter,))
                    if requests and requests[0]['blocking_session_id']==holder and \
                            str(requests[0]['wait_type']).startswith('LCK_M_'):
                        locks=lock_snapshot('locks during blocking')
                        evidence={'requests':requests,'locks':locks,'waiter':waiter,'holder':holder}
                        log('blocking evidence',evidence)
                        return evidence
                    time.sleep(.02)
                raise AssertionError(f'未捕获真实阻塞 {waiter} 等 {holder}')

            def clean_trancount(tag):
                state=[]
                for session in (a,b):
                    n=session.scalar('SELECT @@TRANCOUNT AS n')
                    assert n==0,f'{tag}: {session.name}残留事务{n}'
                    state.append({'session':session.name,'spid':session.spid,'trancount':n})
                log(tag+' transaction state',state)

            def stock():
                return [(r['material_id'],int(r['quantity'])) for r in rows(observer,
                    'SELECT material_id,quantity FROM dbo.inventory WHERE material_id IN (?,?) ORDER BY material_id',
                    (E2,E3))]

            def reset_business():
                run_batch(observer,(stage/'cleanup_week13_test.sql').read_text(encoding='utf-8-sig'))
                reset()
                run_batch(observer,(stage/'prepare_business_week13.sql').read_text(encoding='utf-8-sig'))

            def business_inventory():
                return rows(observer,"""SELECT i.material_id,i.quantity,
                    (SELECT SUM(remaining_quantity) FROM dbo.material_batch b WHERE b.material_id=i.material_id) AS batch_total
                    FROM dbo.inventory i WHERE i.material_id=2""")[0]

            # 反例：P90→Q89，与Q89→P90相反；保存现场锁及独立结果变量。
            prepare_deadlock_fixture(observer)
            assert stock()==[(89,8),(90,10)]
            dl_a=split_blocks(stage/'exp_deadlock_A.sql');dl_b=split_blocks(stage/'exp_deadlock_B.sql')
            a.step(dl_a[0]);b.step(dl_b[0])
            held_locks=lock_snapshot('deadlock A1 B1 held locks')
            pool=ThreadPoolExecutor(max_workers=2)
            fa=pool.submit(a.step,dl_a[1])
            deadlock_wait=wait_blocked(a.spid,b.spid)
            fb=pool.submit(b.step,dl_b[1])
            circular=None
            until=time.monotonic()+10
            while time.monotonic()<until and not(fa.done() or fb.done()):
                requests=rows(observer,"""SELECT session_id,blocking_session_id,wait_type,wait_resource
                    FROM sys.dm_exec_requests WHERE session_id IN (?,?)""",(a.spid,b.spid))
                by_id={r['session_id']:r for r in requests}
                if by_id.get(a.spid,{}).get('blocking_session_id')==b.spid and \
                        by_id.get(b.spid,{}).get('blocking_session_id')==a.spid:
                    circular={'requests':requests,'locks':lock_snapshot('circular wait locks')}
                    break
                time.sleep(.01)
            deadlock_a_results=fa.result(timeout=65);deadlock_b_results=fb.result(timeout=65)
            pool.shutdown(wait=True);pool=None
            errors=[(session.name,r) for session,data in ((a,deadlock_a_results),(b,deadlock_b_results))
                    for r in data if 'error_number' in r]
            assert len(errors)==1 and errors[0][1]['error_number']==1205,errors
            victim,victim_row=errors[0]
            assert victim_row['xact_state'] in (0,-1),victim_row
            after_dl=stock()
            expect=[(89,9 if victim=='A' else 4),(90,15 if victim=='A' else 9)]
            assert after_dl==expect,(after_dl,expect)
            log('deadlock',{'victim':victim,'errors':errors,'inventory':after_dl,
                'expected':expect,'circular_wait':circular})
            results.append({'step':'deadlock_1205','passed':True,'victim':victim,'error_number':1205,
                'xact_state':victim_row['xact_state'],'inventory_after_rollback':after_dl})
            clean_trancount('deadlock')

            # 改进只改变锁顺序；净变动保持A(-1,-4)、B(+5,+1)。
            prepare_deadlock_fixture(observer)
            fx_a=split_blocks(stage/'exp_deadlock_fixed_A.sql');fx_b=split_blocks(stage/'exp_deadlock_fixed_B.sql')
            a.step(fx_a[0])
            pool=ThreadPoolExecutor(max_workers=1)
            f1=pool.submit(b.step,fx_b[0],True)
            fixed_wait=wait_blocked(b.spid,a.spid)
            a_second=a.step(fx_a[1],True)
            b_first=f1.result(timeout=65)
            b_second=b.step(fx_b[1],True)
            pool.shutdown(wait=True);pool=None
            fixed_errors=[r for data in (a_second,b_first,b_second) for r in data if 'error_number' in r]
            assert not fixed_errors,fixed_errors
            after_fx=stock()
            assert after_fx==[(89,5),(90,14)],after_fx
            log('fixed',{'order':[89,90],'inventory':after_fx,'blocking_evidence':fixed_wait})
            results.append({'step':'deadlock_fixed','passed':True,'lock_order':[89,90],
                'queued_evidence':True,'inventory_final':after_fx,'errors':[]})
            clean_trancount('fixed')

            # 写等待：实际完成订单P2 + 实际补货P5，分别提交/回滚。
            wait_a=split_blocks(stage/'exp_lock_wait_biz_A.sql')
            wait_b=split_blocks(stage/'exp_lock_wait_biz_B.sql')
            lock_wait_results=[]
            for finish,index,expected,status in (('commit',1,13,'已完成'),('rollback',2,15,'排队中')):
                reset_business()
                audit_start=value(observer,'SELECT ISNULL(MAX(audit_id),0) FROM dbo.inventory_audit')
                order_before=rows(observer,"""SELECT * FROM dbo.orders WHERE order_no='W13-WAIT'""")
                order_id=order_before[0]['order_id']
                a.step(wait_a[0])
                pool=ThreadPoolExecutor(max_workers=1)
                future=pool.submit(b.step,wait_b[0])
                blocked=wait_blocked(b.spid,a.spid)
                a_done=a.step(wait_a[index]);b_done=future.result(timeout=65)
                pool.shutdown(wait=True);pool=None
                inv=business_inventory()
                assert inv['quantity']==inv['batch_total']==expected,inv
                order_after=rows(observer,'SELECT * FROM dbo.orders WHERE order_id=?',(order_id,))
                assert order_after[0]['status']==status,order_after
                logs=rows(observer,'SELECT * FROM dbo.inventory_log WHERE order_id=?',(order_id,))
                if finish=='rollback':
                    assert order_before==order_after and not logs,(order_after,logs)
                audit=rows(observer,'SELECT * FROM dbo.inventory_audit WHERE audit_id>? AND material_id=2',(audit_start,))
                assert sorted(r['delta'] for r in audit)==([-2,5] if finish=='commit' else [5]),audit
                receipt=rows(observer,"""SELECT r.status,(SELECT COUNT(*) FROM dbo.restock_record x
                    WHERE x.request_id=r.request_id) AS record_count FROM dbo.restock_request r
                    JOIN dbo.restock_record rr ON rr.request_id=r.request_id
                    JOIN dbo.material_batch mb ON mb.batch_id=rr.batch_id WHERE mb.batch_no='W13-WAIT-RECEIPT'""")
                assert len(receipt)==1 and receipt[0]['status']=='已入库' and receipt[0]['record_count']==1,receipt
                case={'case':finish,'inventory':inv,'order_status':status,'restock':receipt,
                      'blocking':blocked,'A':a_done,'B':b_done}
                lock_wait_results.append(case);log('business lock wait '+finish,case)
                results.append({'step':'lock_wait_business_'+finish,'passed':True,'quantity':expected})
                clean_trancount('lock wait '+finish)

            # 指定10/6/4：A真实完成但保留外层事务，采到B等待后才提交A。
            reset_business()
            biz_a=split_blocks(stage/'exp_stock_race_biz_A.sql');biz_b=split_blocks(stage/'exp_stock_race_biz_B.sql')
            ids=rows(observer,"""SELECT order_id,order_no,status FROM dbo.orders
                WHERE order_no IN ('W13-BIZ-A','W13-BIZ-B') ORDER BY order_no""")
            assert len(ids)==2 and all(r['status']=='排队中' for r in ids),ids
            audit_start=value(observer,'SELECT ISNULL(MAX(audit_id),0) FROM dbo.inventory_audit')
            race_a_results=a.step(biz_a[0])
            pool=ThreadPoolExecutor(max_workers=1)
            future=pool.submit(b.step,biz_b[0])
            race_wait=wait_blocked(b.spid,a.spid)
            race_a_results+=a.step(biz_a[1])
            race_b_results=future.result(timeout=65)
            pool.shutdown(wait=True);pool=None
            failed=[r for r in race_b_results if 'error_number' in r]
            assert len(failed)==1 and failed[0]['error_number']==54004,failed
            orders=rows(observer,"""SELECT order_id,order_no,status FROM dbo.orders
                WHERE order_no IN ('W13-BIZ-A','W13-BIZ-B') ORDER BY order_no""")
            assert [r['status'] for r in orders]==['已完成','排队中'],orders
            inv=business_inventory()
            assert inv['quantity']==inv['batch_total']==4,inv
            race_logs=rows(observer,"""SELECT l.* FROM dbo.inventory_log l JOIN dbo.orders o ON o.order_id=l.order_id
                WHERE o.order_no IN ('W13-BIZ-A','W13-BIZ-B')""")
            assert race_logs and all(r['order_id']==orders[0]['order_id'] for r in race_logs),race_logs
            assert sum(r['quantity'] for r in race_logs)==-6,race_logs
            race_audit=rows(observer,'SELECT * FROM dbo.inventory_audit WHERE audit_id>? AND material_id=2',(audit_start,))
            assert [r['delta'] for r in race_audit]==[-6],race_audit
            core=4
            log('stock race',{'orders':orders,'inventory':inv,'logs':race_logs,'audit':race_audit,'blocking':race_wait})
            results.append({'step':'stock_race_business','passed':True,'initial_quantity':10,
                'per_order_quantity':6,'completed_orders':1,'queued_orders':1,'failed_error':54004,'core_qty':4})
            clean_trancount('stock race')
            run_batch(observer,(stage/'cleanup_week13_test.sql').read_text(encoding='utf-8-sig'))
            reset()
            results.append({'step':'stock_race_recycled','passed':True,'inventory_restored':[10,8]})

            # ---------------- 6. 会话恢复检查 ----------------
            for s in (a, b):
                s.step((stage/'isolation_cleanup.sql').read_text(encoding='utf-8-sig'))
            final_sessions = rows(observer, """SELECT session_id, transaction_isolation_level
                    FROM sys.dm_exec_sessions WHERE session_id IN (?,?)""", (a.spid, b.spid))
            assert all(r['transaction_isolation_level'] == 2 for r in final_sessions), final_sessions
            assert value(observer, """SELECT is_read_committed_snapshot_on FROM sys.databases
                    WHERE database_id=DB_ID()""") == meta['rcsi']
            results.append({'step': 'sessions_restored', 'passed': True, 'sessions': final_sessions})

            (output / 'concurrency-evidence.json').write_text(json.dumps({
                'database': name, 'metadata': meta, 'A_spid': a.spid, 'B_spid': b.spid,
                'deadlock': {'A2': deadlock_a_results, 'B2': deadlock_b_results, 'errors': errors,
                             'held_locks':held_locks,'blocking':deadlock_wait,'circular_wait':circular,
                             'inventory_after_rollback': after_dl},
                'fixed': {'A2': a_second, 'B1': b_first, 'B2': b_second, 'inventory_final': after_fx,
                          'lock_order':[89,90],'blocking':fixed_wait},
                'lock_wait_business':lock_wait_results,
                'stock_race': {'A': race_a_results, 'B': race_b_results, 'errors': failed, 'core_qty': core,
                               'orders':orders,'inventory':inv,'logs':race_logs,'audit':race_audit,'blocking':race_wait},
                'events': events,
            }, ensure_ascii=False, indent=2, default=str), encoding='utf-8')

            def close_all():
                for item in conns:
                    try:
                        rows(item if isinstance(item, pyodbc.Connection) else item.conn,
                             'IF @@TRANCOUNT>0 ROLLBACK;')
                    except pyodbc.Error:
                        pass
                for item in conns:
                    try:
                        (item if isinstance(item, pyodbc.Connection) else item.conn).close()
                    except (pyodbc.Error, AttributeError):
                        pass
                conns.clear()

            # ---------------- 7. 第 10—12 周回归 + pytest ----------------
            # 回归必须跑在**另一个**新建的一次性库上，不能复用上面做并发实验的库。
            # 原因（2026-12-07 实测定位）：
            #   · 第 13 周的 00_reset_week13_test.sql 给 P=2、Q=3 建了 W13-CTL-* 批次，
            #     否则它自己改库存就会 50001 —— 这是必须的；
            #   · 但第 12 周 test_order_transaction.sql 的夹具默认原料 2 是「无批次」原料，
            #     第 262 行 `UPDATE inventory SET quantity=quantity-6 WHERE material_id=2`
            #     只扣库存、不动批次（无批次原料本来就该这样），
            #     P=2 一旦有了批次，这一步就变成 Σ 失衡 → 50001；
            #   · 两个脚本的口径各自都成立，冲突只源于「共用一个库」。
            # 所以：并发实验库跑第 13 周，回归库从零装第 1—12 周对象，互不污染。
            if not skip_regression:
                # 第 13 周自己的统一入口留在并发实验库里：它依赖 P/Q=10/8 的基线
                # （00_reset_week13_test.sql 建的 W13-CTL-* 批次），正是「第 13 周口径」。
                file_sql('06_test_week13', stage / 'test_week13.sql', cwd=str(stage))
                regression_name = 'HeyTeaStoreDB_W2Test_' + uuid.uuid4().hex[:12]
                sql('R0_create', f'CREATE DATABASE [{regression_name}];', 'master')
                try:
                    install_all(regression_name, 'R1_')
                    file_sql('R2_test_week12', week12 / 'test_week12.sql',
                             cwd=str(week12), target=regression_name)
                    file_sql('R3_test_week11', week11 / 'test_week11.sql',
                             cwd=str(week11), target=regression_name)
                    file_sql('R4_test_week10', week10 / 'test_week10.sql',
                             cwd=str(week10), target=regression_name)
                finally:
                    sql('R9_cleanup', f'ALTER DATABASE [{regression_name}] SET SINGLE_USER '
                                      f'WITH ROLLBACK IMMEDIATE; DROP DATABASE [{regression_name}];',
                        'master')
                results.append({'step': 'regression_database', 'database': regression_name,
                                'isolated_from': name, 'passed': True})
            close_all()
            if not skip_regression:
                isolation_pointer=stage/'result/isolation/latest.json'
                old_pointer=isolation_pointer.read_bytes() if isolation_pointer.exists() else None
                env=dict(os.environ,W2_TEST_SERVER=server,PYTHONIOENCODING='utf-8',PYTHONDONTWRITEBYTECODE='1')
                try:
                    proc=subprocess.run([sys.executable,str(stage/'tools/verify_isolation.py')],
                        env=env,capture_output=True,timeout=600)
                    (output/'isolation-run.txt').write_bytes(proc.stdout+proc.stderr)
                    if proc.returncode:raise RuntimeError('隔离专项复跑失败，见isolation-run.txt')
                    pointer=json.loads(isolation_pointer.read_text(encoding='utf-8'))
                    source=stage/'result/isolation'/pointer['run']/'summary.json'
                    isolation=json.loads(source.read_text(encoding='utf-8'))
                    (output/'isolation-summary.json').write_bytes(source.read_bytes())
                    assert isolation['passed'] and isolation['database_deleted'],isolation
                    assert len(isolation['cases'])==5 and isolation['rcsi_unchanged'],isolation
                    results.append({'step':'isolation_all_five','passed':True,'source':str(source.relative_to(root)),
                                    'database_deleted':True})
                finally:
                    if old_pointer is not None:isolation_pointer.write_bytes(old_pointer)
            if not skip_pytest:
                # pytest 也跑在独立库上：它同样会写入原料 2 等库存，不能和并发实验库混用。
                pytest_name = 'HeyTeaStoreDB_W2Test_' + uuid.uuid4().hex[:12]
                sql('P0_create', f'CREATE DATABASE [{pytest_name}];', 'master')
                try:
                    install_all(pytest_name, 'P1_')
                    env = dict(os.environ, DB_SERVER=server, DB_NAME=pytest_name,
                               W2_TEST_DATABASE=pytest_name,
                               DB_EXECUTION_USER='', PYTHONIOENCODING='utf-8',
                               PYTHONDONTWRITEBYTECODE='1',
                               W11_VERIFY_WEEK11='1', W12_VERIFY_RESTOCK='1')
                    env.pop('DB_CONNECTION_STRING', None)
                    with (output / 'pytest.txt').open('w', encoding='utf-8') as test_log:
                        proc = subprocess.run([sys.executable, '-m', 'pytest', '-q',
                                               '-p', 'no:cacheprovider',
                                               '--basetemp=' + str(Path(temp) / 'pytest'),
                                               '--junitxml=' + str(output / 'pytest.xml'), 'tests'],
                                              cwd=week9, env=env, stdout=test_log,
                                              stderr=subprocess.STDOUT, timeout=1800)
                finally:
                    sql('P9_cleanup', f'ALTER DATABASE [{pytest_name}] SET SINGLE_USER '
                                      f'WITH ROLLBACK IMMEDIATE; DROP DATABASE [{pytest_name}];',
                        'master')
                text = (output / 'pytest.txt').read_text(encoding='utf-8', errors='replace')
                print(text[-3000:], flush=True)
                results.append({'step': 'pytest', 'exit_code': proc.returncode,
                                'database': pytest_name})
                if proc.returncode:
                    raise RuntimeError('pytest failed')
        finally:
            for item in list(conns):
                c = item if isinstance(item, pyodbc.Connection) else item.conn
                try:
                    rows(c, 'IF @@TRANCOUNT>0 ROLLBACK; SET TRANSACTION ISOLATION LEVEL READ COMMITTED;')
                except pyodbc.Error:
                    pass
                finally:
                    try:
                        c.close()
                    except pyodbc.Error:
                        pass
            conns.clear()
            if pool is not None:
                pool.shutdown(wait=True)
            if created and not keep_db:
                suffix = name.removeprefix('HeyTeaStoreDB_W2Test_')
                if not re.fullmatch(r'[0-9a-f]{12}', suffix):
                    raise RuntimeError('Unsafe cleanup target')
                sql('99_cleanup', f'ALTER DATABASE [{name}] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; '
                                  f'DROP DATABASE [{name}];', 'master')
            if keep_db:
                print('[keep] database ' + name, flush=True)
            final_fp = formal_snapshot(server)
            unchanged = baseline == final_fp
            (output / 'formal-database-check.json').write_text(
                json.dumps({'before': baseline, 'after': final_fp, 'unchanged': unchanged,
                            'formal_database_exists':baseline is not None},
                           ensure_ascii=False, indent=2), encoding='utf-8')
            results.append({'step': 'formal_database_unchanged', 'passed': unchanged})
            # 两类步骤都要算「通过」：sqlcmd 步骤看 exit_code==0，
            # 断言步骤（死锁/改进/抢库存/会话恢复/回归库）只有 passed=True，没有 exit_code。
            # 只按 exit_code 收会导致 full_validation_passed 永远为 False（曾出现过的误报）。
            completed = {r['step'] for r in results
                         if r.get('exit_code', 0) == 0 and r.get('passed', True)}
            required_steps = {'deadlock_1205', 'deadlock_fixed', 'stock_race_business',
                              'stock_race_recycled', 'sessions_restored',
                              'lock_wait_business_commit','lock_wait_business_rollback','isolation_all_five',
                              'R2_test_week12', 'R3_test_week11', 'R4_test_week10',
                              '06_test_week13', 'pytest', '99_cleanup'}
            full = (not skipped and not keep_db and unchanged and required_steps.issubset(completed)
                    and all(r.get('exit_code', 0) == 0 for r in results))
            summary = {'database': name, 'server': server,
                       'formal_database_modified': not unchanged, 'formal_database_exists':baseline is not None,
                       'steps': results, 'skipped': skipped,
                       'database_retained': created and keep_db,
                       'full_validation_passed': full,
                       'events': events}
            (output / 'summary.json').write_text(
                json.dumps(summary, ensure_ascii=False, indent=2, default=str), encoding='utf-8')
            latest = stage / 'result' / 'final' / 'latest.json'
            latest.parent.mkdir(parents=True, exist_ok=True)
            latest.write_text(json.dumps({'run': output.name, 'full_validation_passed': full,
                                          'skipped': skipped}, ensure_ascii=False, indent=2),
                              encoding='utf-8')
            if not unchanged:
                raise RuntimeError('Formal database fingerprint changed during verification')
    print(json.dumps({'run': output.name, 'steps': results, 'skipped': skipped},
                     ensure_ascii=False, indent=2, default=str))


if __name__ == '__main__':
    main()
