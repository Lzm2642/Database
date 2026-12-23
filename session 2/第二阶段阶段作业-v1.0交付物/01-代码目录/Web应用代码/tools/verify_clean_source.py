"""Verify a clean source copy without .env, local runtime folders or existing result files.
Uses the current installed dependency environment; it is not a fresh OS installation.
"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    stage=Path(__file__).resolve().parents[1]
    root=stage.parents[1]
    packaged=(root/'01-代码目录/数据库迁移脚本/migration.sql').is_file()
    output=(root/'02-结果目录/03-最终回归与复现/delivery-reassessment-20261201'
            if packaged else stage/'result/final-audit')
    output.mkdir(parents=True,exist_ok=True)
    app_relative='01-代码目录/Web应用代码' if packaged else 'session 2/week7-9'
    sources=(('02-结果目录/02-数据库迁移与回归/前置-v0.1建库脚本',
              '01-代码目录/数据库迁移脚本','01-代码目录/数据库测试脚本',
              '06-第六周完整内容/role_w6.sql') if packaged else
             ('session 1/sql','session 2/week6/migration.sql'))
    sources+=tuple(app_relative+'/'+name for name in
                   ('app','tests','tools','sql','run.py','requirements.txt','pytest.ini'))
    manifest={}
    # 放到系统临时目录，确认没有机会从开发仓库父目录借用缺失文件。
    with tempfile.TemporaryDirectory(prefix='.audit-source-') as temp:
        target=Path(temp).resolve()
        if not target.is_relative_to(Path(tempfile.gettempdir()).resolve()) or not target.name.startswith('.audit-source-'):
            raise RuntimeError('Unsafe temporary source directory')
        for relative in sources:
            source=root/relative;destination=target/relative
            destination.parent.mkdir(parents=True,exist_ok=True)
            if source.is_dir():
                shutil.copytree(source,destination,ignore=shutil.ignore_patterns('__pycache__','.pytest_cache'))
            else:shutil.copy2(source,destination)
        clean_stage=target/app_relative
        assert not any((clean_stage/name).exists() for name in ('.env','.runtime','.venv313','result'))
        for source in target.rglob('*'):
            if source.is_file():manifest[str(source.relative_to(target))]=hashlib.sha256(source.read_bytes()).hexdigest()
        env=dict(os.environ,PYTHONIOENCODING='utf-8',PYTHONDONTWRITEBYTECODE='1')
        for key in ('DB_CONNECTION_STRING','PYTHONPATH','W2_TEST_RESULT_LABEL'):
            env.pop(key,None)
        process=subprocess.run([sys.executable,'-B','tools/verify_second_relay.py'],cwd=clean_stage,env=env,
                               capture_output=True,timeout=1020)
        log=(process.stdout+process.stderr).decode('utf-8',errors='replace')
        (output/'clean-source-run.txt').write_text(log,encoding='utf-8')
        results=clean_stage/'result/transaction'
        if results.exists():
            shutil.copytree(results,output/'clean-source-results',dirs_exist_ok=True)
        report={'passed':process.returncode==0,'exit_code':process.returncode,'source_files':len(manifest),
                'excluded':['.env','.runtime','.venv313','existing results'],
                'package_layout':packaged,'source_outside_repository':True,
                'dependency_environment':'Reused installed Python '+sys.version.split()[0]+' dependencies',
                'source_sha256':manifest}
        (output/'clean-source-summary.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
        print(log,flush=True)
        if process.returncode:raise RuntimeError('Clean source verification failed; see result/final-audit')
    print('Clean source copy removed; verification evidence retained.',flush=True)


if __name__=='__main__':main()
