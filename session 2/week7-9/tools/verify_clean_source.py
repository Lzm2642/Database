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
    output=stage/'result/final-audit';output.mkdir(parents=True,exist_ok=True)
    manifest={}
    with tempfile.TemporaryDirectory(prefix='.audit-source-',dir=stage) as temp:
        target=Path(temp).resolve()
        if not target.is_relative_to(stage.resolve()) or not target.name.startswith('.audit-source-'):
            raise RuntimeError('Unsafe temporary source directory')
        for relative in ('session 1/sql','session 2/week6/migration.sql','session 2/week7-9/app',
                         'session 2/week7-9/tests','session 2/week7-9/tools','session 2/week7-9/sql',
                         'session 2/week7-9/run.py','session 2/week7-9/requirements.txt','session 2/week7-9/pytest.ini'):
            source=root/relative;destination=target/relative
            destination.parent.mkdir(parents=True,exist_ok=True)
            if source.is_dir():
                shutil.copytree(source,destination,ignore=shutil.ignore_patterns('__pycache__','.pytest_cache'))
            else:shutil.copy2(source,destination)
        clean_stage=target/'session 2/week7-9'
        assert not any((clean_stage/name).exists() for name in ('.env','.runtime','.venv313','result'))
        for source in target.rglob('*'):
            if source.is_file():manifest[str(source.relative_to(target))]=hashlib.sha256(source.read_bytes()).hexdigest()
        env=dict(os.environ,PYTHONIOENCODING='utf-8',PYTHONDONTWRITEBYTECODE='1')
        for key in ('DB_CONNECTION_STRING','PYTHONPATH'):
            env.pop(key,None)
        process=subprocess.run([sys.executable,'-B','tools/verify_second_relay.py'],cwd=clean_stage,env=env,
                               capture_output=True,timeout=1020)
        log=(process.stdout+process.stderr).decode('utf-8',errors='replace')
        (output/'clean-source-run.txt').write_text(log,encoding='utf-8')
        results=clean_stage/'result/transaction'
        if results.exists():
            shutil.copytree(results,output/'clean-source-results',dirs_exist_ok=True)
            if process.returncode==0:shutil.copytree(results,stage/'result/transaction',dirs_exist_ok=True)
        report={'passed':process.returncode==0,'exit_code':process.returncode,'source_files':len(manifest),
                'excluded':['.env','.runtime','.venv313','existing results'],
                'dependency_environment':'Reused installed Python '+sys.version.split()[0]+' dependencies',
                'source_sha256':manifest}
        (output/'clean-source-summary.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
        print(log,flush=True)
        if process.returncode:raise RuntimeError('Clean source verification failed; see result/final-audit')
    print('Clean source copy removed; verification evidence retained.',flush=True)


if __name__=='__main__':main()
