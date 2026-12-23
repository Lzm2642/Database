#!/bin/bash
# 第 3 棒 空环境彩排演示链（对一次性彩排库 HeyTeaStoreDB_W2Rehearsal_* 执行）
BASE=http://127.0.0.1:5018
cd "$(dirname "$0")"

token() {  # $1=jar $2=path（登录成功后令牌会轮换，需从已登录页面重新取）
  # 页面可能有多个隐藏令牌（退出表单/下单表单），取第一个即可
  curl -s -b "$1" -c "$1" "$BASE${2:-/login}" | grep -o 'name="csrf_token" value="[0-9a-f]\{64\}"' | head -1 | grep -o '[0-9a-f]\{64\}'
}

echo "=== 01 未登录访问 ===" > 01_unauthenticated.txt
curl -s -i -o /dev/null -w "GET /products -> %{http_code} Location: %{redirect_url}\n" "$BASE/products" >> 01_unauthenticated.txt
curl -s -i -X POST -H "Content-Type: application/json" -d '{"items":[]}' "$BASE/orders" \
  | grep -v '^Date\|^Server\|^Content-Length\|^Connection\|^Keep-Alive' >> 01_unauthenticated.txt

echo "=== 02 店长 E001 ===" > 02_manager_E001.txt
jar=jar_mgr.txt; rm -f $jar
t=$(token $jar)
curl -s -i -b $jar -c $jar -d "username=E001&password=Demo@123&csrf_token=$t" "$BASE/login" \
  | grep -E '^HTTP|^Location' >> 02_manager_E001.txt
for p in / /products /orders /inventory; do
  printf "GET %s -> %s\n" "$p" "$(curl -s -o /dev/null -w '%{http_code}' -b $jar $BASE$p)" >> 02_manager_E001.txt
done

echo "=== 03 店员 E002（越权商品维护 403） ===" > 03_clerk_E002.txt
jar=jar_clerk.txt; rm -f $jar
t=$(token $jar)
curl -s -i -b $jar -c $jar -d "username=E002&password=Demo@123&csrf_token=$t" "$BASE/login" > /dev/null
printf "GET /orders -> %s\n" "$(curl -s -o /dev/null -w '%{http_code}' -b $jar $BASE/orders)" >> 03_clerk_E002.txt
curl -s -b $jar "$BASE/products/new" | grep -E 'E2002|没有权限|请求标识' | sed 's/^ *//' >> 03_clerk_E002.txt

echo "=== 04 库管员 E003（越权订单 403） ===" > 04_stockkeeper_E003.txt
jar=jar_stock.txt; rm -f $jar
t=$(token $jar)
curl -s -i -b $jar -c $jar -d "username=E003&password=Demo@123&csrf_token=$t" "$BASE/login" > /dev/null
printf "GET /inventory -> %s\n" "$(curl -s -o /dev/null -w '%{http_code}' -b $jar $BASE/inventory)" >> 04_stockkeeper_E003.txt
printf "GET /orders -> %s\n" "$(curl -s -o /dev/null -w '%{http_code}' -b $jar $BASE/orders)" >> 04_stockkeeper_E003.txt

echo "=== 05 顾客自助点单全链路 ===" > 05_customer_order.txt
jar=jar_cust.txt; rm -f $jar
t=$(token $jar)
curl -s -i -b $jar -c $jar -d "username=13800000001&password=Demo@123&csrf_token=$t" "$BASE/login" \
  | grep -E '^HTTP|^Location' >> 05_customer_order.txt
printf "GET /my/order -> %s\n" "$(curl -s -o /dev/null -w '%{http_code}' -b $jar $BASE/my/order)" >> 05_customer_order.txt
# 登录成功令牌轮换：从已登录页面重新取会话令牌再提交
t=$(token $jar /my/order)
resp=$(curl -s -b $jar -X POST -H "Content-Type: application/json" -H "X-CSRF-Token: $t" \
  -d '{"items":[{"product_id":1,"quantity":1}]}' "$BASE/orders")
echo "POST /orders -> $resp" >> 05_customer_order.txt
order_id=$(echo "$resp" | python -c "import sys,json;print(json.load(sys.stdin)['data']['order_id'])")
echo "order_id=$order_id" >> 05_customer_order.txt
curl -s -b $jar "$BASE/my/orders" | grep -oE 'W2[0-9a-f]{18}' | head -1 | sed 's/^/my_orders 含订单号: /' >> 05_customer_order.txt
printf "GET /my/order/result/%s -> %s\n" "$order_id" "$(curl -s -o /dev/null -w '%{http_code}' -b $jar $BASE/my/order/result/$order_id)" >> 05_customer_order.txt

echo "=== 06 顾客越权与 CSRF ===" > 06_customer_forbidden.txt
printf "GET /orders -> %s\n" "$(curl -s -o /dev/null -w '%{http_code}' -b $jar $BASE/orders)" >> 06_customer_forbidden.txt
curl -s -i -b $jar -X POST -H "Content-Type: application/json" -d '{"items":[{"product_id":1,"quantity":1}]}' "$BASE/orders" \
  | grep -v '^Date\|^Server\|^Content-Length\|^Connection\|^Keep-Alive' >> 06_customer_forbidden.txt

echo "=== 07 顾客打开他人订单 404 ===" > 07_customer_foreign_order.txt
other=$(sqlcmd -S ".\SQLEXPRESS" -E -C -d "$(cat ../rehearsal_db_name.txt)" -h -1 -W \
  -Q "SET NOCOUNT ON; SELECT TOP 1 order_id FROM dbo.orders WHERE ISNULL(member_id,0)<>1 AND order_id<>$order_id;")
printf "GET /my/order/result/%s -> %s\n" "$other" "$(curl -s -o /dev/null -w '%{http_code}' -b $jar $BASE/my/order/result/$other)" >> 07_customer_foreign_order.txt
curl -s -b $jar "$BASE/my/order/result/$other" | grep -E 'E3001|不存在|请求标识' | sed 's/^ *//' >> 07_customer_foreign_order.txt

echo "=== 08 结构化日志抽样（失败请求） ===" > 08_log_excerpt.txt
python - << 'PYEOF'
import json
lines = [l for l in open('../rehearsal_app.log', encoding='utf-8') if '{' in l]
rows = []
for l in lines:
    try:
        e = json.loads(l[l.find('{'):])
    except Exception:
        continue
    if e.get('status', 0) >= 400 or e.get('path') in ('/orders', '/my/order/result'):
        rows.append(e)
for e in rows[-6:]:
    print(json.dumps(e, ensure_ascii=False), file=open('08_log_excerpt.txt', 'a', encoding='utf-8'))
print('共抽样', len(rows), '行失败/关键请求日志', file=open('08_log_excerpt.txt', 'a', encoding='utf-8'))
PYEOF
echo DEMO_DONE
