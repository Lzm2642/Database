"""第 11 周整合验证（陈建宇）：一次性测试库 + 全量对象 + 统一测试 + 完整应用回归。

从仓库根目录运行（与库存审计验证同一条链，见《库存审计说明与交接》）：
  $env:W2_TEST_SERVER='<服务器>'
  & 'session 2/week7-9/.venv313/Scripts/python.exe' 'session3/week11/tools/verify_week11.py'

链路（全部在随机一次性测试库中执行，正式库只做前后指纹比对）：
  00-11 同第 10 周验证链（v1.0 → 约束/角色/视图 → v1.0 迁移 → 定制 →
       第 10 周折扣字段/函数/过程）
  → 11_week11_triggers（trigger.sql 全量安装，含审计段 + 订单完成段）
  → 11_week11_triggers_idempotent（同脚本重复安装，验证幂等）
  → 11_test_order_complete（订单完成专项）
  → 12_test_week11（统一入口：审计 + 订单完成 + 窗口）
  → 13_test_week10（第 10 周统一 SQL 回归）
  → pytest（session 2/week7-9 全量应用回归）
  → 99_cleanup（删除测试库）

运行成功后，把订单完成段的证据复制到 result/order_complete/，
整链证据保留在 result/final/。
"""
import os
import runpy
import shutil
from pathlib import Path

here = Path(__file__).resolve().parent          # session3/week11/tools
os.environ['W11_VERIFY_WEEK11'] = '1'
runpy.run_path(str(here.parents[1] / 'week10/tools/verify_week10.py'),
               run_name='__main__')

final = here.parent / 'result' / 'final'
target = here.parent / 'result' / 'order_complete'
target.mkdir(parents=True, exist_ok=True)
for name in ('11_week11_triggers.txt', '11_week11_triggers_idempotent.txt',
             '11_test_order_complete.txt', 'summary.json'):
    source = final / name
    if source.exists():
        shutil.copy2(source, target / name)
