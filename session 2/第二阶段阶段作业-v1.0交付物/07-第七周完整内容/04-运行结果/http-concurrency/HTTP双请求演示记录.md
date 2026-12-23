# HTTP双请求抢库存演示

执行日期：2026-10-29。执行者：本助手，按用户授权代为实操；不冒称组员亲手操作或签字。

本演示通过真实运行的Flask HTTP服务，使用两个独立Cookie会话登录E002，各自从点单页取得CSRF令牌，同时POST `/orders`。未绕过身份、CSRF、路由和服务层，也未直接调用下单函数。

## 设置与结果

- 目标：随机独立库`HeyTeaStoreDB_W2Test_835759ac3cca`，服务仅监听本机5017端口。
- 准备：样例P008，每杯耗料5；在独立副本中把对应库存准备为5，恰好只够一杯。
- 两请求开始：UTC 12:19:41.623105、12:19:41.623282，分别使用独立HTTP会话。
- 一个HTTP201，生成18元订单和取餐号；另一个HTTP409/E4001，提示库存不足。

| 对象 | 操作前 | 操作后 | 差值 |
| --- | --- | --- | --- |
| orders | 42 | 43 | +1 |
| order_item | 71 | 72 | +1 |
| inventory_log | 46 | 47 | +1 |
| 原料库存 | 5.00 | 0.00 | -5.00 |

判定通过：两个请求仅成功一个；失败请求不留半单或多余流水；没有负库存。请求及响应原始结构见`http-demo.json`，真实HTTP访问日志见`preview-server.txt`。

服务已停止，独立库已删除；`summary.json`记录清理退出0。正式库19张表前后行数/校验和一致，见`formal-database-check.json`。此前102项完整回归仍保留于`../transaction/`；本目录另有一次针对原双连接用例的复跑结果，不覆盖全量证据。

## 复现

在week7-9目录，用已安装requirements的Python执行：

```powershell
python tools/verify_second_relay.py --http-demo tests/test_order.py::test_two_connections_compete_for_last_stock
```

入口自动建随机副本、复跑并发用例、启动服务、执行HTTP双请求、停止服务、删本次副本并核对正式库。需要SQL Server建测试库权限、ODBC Driver18及sqlcmd；不需要本人反复点击。

本记录补齐原先缺少的接口双请求演示证据。下一棒在自己环境的接收确认与签名仍须如实填写。
