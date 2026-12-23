"""交付包便捷入口，委托唯一的应用验证实现。"""
from pathlib import Path
import runpy
import sys

entry=Path(__file__).resolve().parent.parent/'Web应用代码/tools/verify_second_relay.py'
sys.path.insert(0,str(entry.parent))
runpy.run_path(str(entry),run_name='__main__')
