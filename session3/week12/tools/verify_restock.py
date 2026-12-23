"""王鹏杰补货专项：一次性库、10/11周SQL回归、补货测试及应用回归。"""
import os
import runpy
from pathlib import Path

os.environ['W12_VERIFY_RESTOCK'] = '1'
os.environ['W11_VERIFY_WEEK11'] = '1'
runpy.run_path(str(Path(__file__).resolve().parents[2] / 'week10/tools/verify_week10.py'),
              run_name='__main__')
