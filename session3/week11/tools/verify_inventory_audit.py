"""从根目录运行，复用第 10 周一次性测试库构建与清理流程。"""
import os
import runpy
from pathlib import Path

os.environ['W11_VERIFY_INVENTORY_AUDIT'] = '1'
runpy.run_path(str(Path(__file__).resolve().parents[2] / 'week10/tools/verify_week10.py'),
               run_name='__main__')
