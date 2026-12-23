"""Execute two real HTTP order requests against a disposable Flask/SQL Server instance."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from http.cookiejar import CookieJar
import json
from pathlib import Path
import re
from threading import Barrier
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import build_opener, HTTPCookieProcessor, Request, urlopen

import pyodbc


def run(server, database, base_url, output):
    if not re.fullmatch(r'HeyTeaStoreDB_W2Test_[0-9a-f]{12}', database):
        raise RuntimeError('Only the disposable test database is allowed')
    connection = pyodbc.connect('DRIVER={ODBC Driver 18 for SQL Server};SERVER='+server+
        ';DATABASE='+database+';Trusted_Connection=yes;TrustServerCertificate=yes;', timeout=5)
    try:
        cur = connection.cursor()
        assert cur.execute('SELECT DB_NAME()').fetchone()[0] == database
        recipe = cur.execute('''SELECT p.product_id,r.material_id,r.quantity FROM dbo.product p
            JOIN dbo.recipe r ON r.product_id=p.product_id WHERE p.product_code='P008' ''').fetchall()
        assert len(recipe) == 1 and recipe[0][2] == 5
        product_id, material_id, _ = recipe[0]
        assert cur.execute('SELECT COUNT(*) FROM dbo.material_batch WHERE material_id=?',material_id).fetchone()[0] == 0
        # Deliberately set exactly one cup in the disposable copy, never the formal DB.
        cur.execute('UPDATE dbo.inventory SET quantity=5 WHERE material_id=?',material_id)
        connection.commit()

        def snapshot():
            counts = {table:cur.execute('SELECT COUNT(*) FROM dbo.['+table+']').fetchone()[0]
                      for table in ('orders','order_item','inventory_log')}
            counts['stock'] = str(cur.execute('SELECT quantity FROM dbo.inventory WHERE material_id=?',material_id).fetchone()[0])
            return counts

        deadline = time.monotonic()+20
        while True:
            try:
                with urlopen(base_url+'/login',timeout=2) as response:
                    assert response.status == 200
                break
            except (URLError,TimeoutError):
                if time.monotonic() >= deadline:
                    raise RuntimeError('Preview server failed to start')
                time.sleep(.2)

        clients = []
        for _ in range(2):
            client = build_opener(HTTPCookieProcessor(CookieJar()))
            with client.open(base_url+'/login',timeout=10) as response:
                login_token = re.search(r'name="csrf_token" value="([0-9a-f]+)"',response.read().decode()).group(1)
            with client.open(Request(base_url+'/login',data=urlencode({'username':'E002','password':'Demo@123','csrf_token':login_token}).encode()),timeout=10) as response:
                assert '林店员' in response.read().decode()
            with client.open(base_url+'/orders/new',timeout=10) as response:
                form = response.read().decode()
            token = re.search(r'name="csrf_token" value="([0-9a-f]+)"',form).group(1)
            clients.append((client,token))
        barrier = Barrier(2)
        before = snapshot()

        def request_order(index):
            client, token = clients[index]
            request = Request(base_url+'/orders',data=json.dumps({'items':[{'product_id':product_id,'quantity':1}]}).encode(),
                              headers={'Content-Type':'application/json','X-CSRF-Token':token})
            barrier.wait(timeout=10)
            started = datetime.now(timezone.utc).isoformat()
            try:
                with client.open(request,timeout=20) as response:
                    status, body = response.status,json.load(response)
            except HTTPError as error:
                status,body = error.code,json.load(error)
            return {'client':index+1,'started_utc':started,'finished_utc':datetime.now(timezone.utc).isoformat(),
                    'http_status':status,'response':body}

        with ThreadPoolExecutor(max_workers=2) as pool:
            responses = list(pool.map(request_order,range(2)))
        after = snapshot()
        passed = (sorted(r['http_status'] for r in responses) == [201,409]
                  and after['stock']=='0.00'
                  and all(after[t]-before[t]==1 for t in ('orders','order_item','inventory_log')))
        loser = next((r for r in responses if r['http_status']==409),None)
        passed = passed and loser is not None and loser['response']['error']['code']=='E4001'
        production = []
        winner = next((r for r in responses if r['http_status']==201),None)
        if passed and winner:
            oid = winner['response']['data']['order_id']
            client, token = clients[winner['client']-1]
            for action in ('start','complete'):
                req = Request(base_url+f'/orders/{oid}/{action}',data=b'{}',
                              headers={'Content-Type':'application/json','X-CSRF-Token':token})
                with client.open(req,timeout=20) as response:
                    production.append({'action':action,'http_status':response.status,'response':json.load(response)})
            status, started, finished = cur.execute('SELECT status,make_start_time,finish_time FROM dbo.orders WHERE order_id=?',oid).fetchone()
            passed = passed and status=='已完成' and started is not None and finished>=started and snapshot()==after
        report = {'execution':'Agent-executed real HTTP demonstration; not a human signature',
                  'database':database,'server':server,'url':base_url+'/orders','product':'P008',
                  'initial_stock':'5.00','required_per_cup':'5.00','before':before,'requests':responses,'after':after,
                  'production_requests':production,'production_changes_no_stock_or_counts':snapshot()==after,'passed':passed}
        Path(output,'http-demo.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
        print('HTTP demonstration:',[r['http_status'] for r in responses],'stock='+after['stock'], 'PASS' if passed else 'FAIL',flush=True)
        if not passed:
            raise RuntimeError('HTTP concurrency demonstration did not meet expectations')
    finally:
        connection.close()
