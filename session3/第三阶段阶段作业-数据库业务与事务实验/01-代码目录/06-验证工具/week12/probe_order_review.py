"""王鹏杰交叉复核：仅随机一次性库，三个反例每例独立事务并回滚。
用法：python probe_order_review.py <server> <HeyTeaStoreDB_W2Test_12hex> <output.json>
结果记录当前观察值，不以错误实现作为通过标准。
"""
import json
from pathlib import Path
import re
import sys
import uuid
import pyodbc


def main():
    server,name,output=sys.argv[1:]
    if not re.fullmatch(r'HeyTeaStoreDB_W2Test_[0-9a-f]{12}',name):
        raise SystemExit('只允许一次性测试库')
    observations=[]
    for case in ('missing_recipe','partial_prehold','stockkeeper_completion'):
        conn=pyodbc.connect('DRIVER={ODBC Driver 18 for SQL Server};SERVER='+server+
            ';DATABASE='+name+';Trusted_Connection=yes;TrustServerCertificate=yes;',autocommit=False)
        try:
            c=conn.cursor()
            c.execute('SET QUOTED_IDENTIFIER ON; SET XACT_ABORT ON;')
            ids={r[0]:r[1] for r in c.execute("SELECT employee_code,employee_id FROM dbo.employee WHERE employee_code IN ('E002','E003')").fetchall()}
            materials=[]
            for n in (1,2):
                c.execute("SET NOCOUNT ON; DECLARE @m TABLE(id INT); INSERT dbo.material(material_code,material_name,unit,cost_price) OUTPUT inserted.material_id INTO @m VALUES(?,?,N'克',1); SELECT id FROM @m;",
                          ('RV'+uuid.uuid4().hex[:12],'复核原料'+str(n)))
                mid=c.fetchone()[0];materials.append(mid)
                c.execute('UPDATE dbo.inventory SET quantity=100 WHERE material_id=?',mid)
            c.execute("INSERT dbo.product(product_code,product_name,category_id,price,status) OUTPUT inserted.product_id VALUES(?,N'复核饮品',1,20,N'在售')",
                      'RV'+uuid.uuid4().hex[:12])
            pid=c.fetchone()[0]
            if case!='missing_recipe':
                c.execute('INSERT dbo.recipe(product_id,material_id,quantity) VALUES(?,?,5),(?,?,3)',pid,materials[0],pid,materials[1])
            c.execute("""INSERT dbo.orders(order_no,pickup_no,source,amount,original_amount,discount_rate,
                discount_amount,status,make_start_time) OUTPUT inserted.order_id
                VALUES(?,?,N'到店',20,20,1,0,N'制作中',GETDATE())""",
                      'RV'+uuid.uuid4().hex[:12],'RV'+uuid.uuid4().hex[:8])
            oid=c.fetchone()[0]
            c.execute('INSERT dbo.order_item(order_id,product_id,quantity,unit_price) VALUES(?,?,1,20)',oid,pid)
            if case=='partial_prehold':
                c.execute('UPDATE dbo.inventory SET quantity=quantity-5 WHERE material_id=?',materials[0])
                c.execute("INSERT dbo.inventory_log(material_id,change_type,quantity,employee_id,order_id) VALUES(?,N'预扣',-5,?,?)",
                          materials[0],ids['E002'],oid)
            operator=ids['E003'] if case=='stockkeeper_completion' else ids['E002']
            identity='app_user' if case=='stockkeeper_completion' else 'dbo'
            if identity=='app_user':c.execute("EXECUTE AS USER='app_user';")
            error=None;result=None
            try:
                c.execute('EXEC dbo.sp_complete_order @order_id=?,@operator_id=?',oid,operator)
                result=dict(zip([x[0] for x in c.description],c.fetchone()))
            except pyodbc.Error as exc:
                error=str(exc)
            if identity=='app_user':c.execute('REVERT;')
            stock=[dict(zip(('material_id','quantity'),r)) for r in c.execute(
                'SELECT material_id,quantity FROM dbo.inventory WHERE material_id IN (?,?) ORDER BY material_id',*materials).fetchall()]
            status=c.execute('SELECT status FROM dbo.orders WHERE order_id=?',oid).fetchone()[0]
            observations.append({'case':case,'expected':'拒绝完成','execution_identity':identity,
                'operator_code':'E003' if case=='stockkeeper_completion' else 'E002',
                'error':error,'actual_result':result,'actual_status':status,'stock_after':stock,
                'issue_reproduced':error is None and status=='已完成'})
        finally:
            conn.rollback()
            conn.close()
    Path(output).write_text(json.dumps(observations,ensure_ascii=False,indent=2,default=str),encoding='utf-8')
    sys.stdout.reconfigure(encoding='utf-8')
    print(json.dumps(observations,ensure_ascii=False,indent=2,default=str))


if __name__=='__main__':main()
