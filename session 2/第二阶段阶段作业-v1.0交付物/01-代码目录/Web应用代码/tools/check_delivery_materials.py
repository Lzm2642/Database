"""交付材料与分层静态核对；数据库和业务正确性仍由SQL及pytest验证。"""
import ast
import json
from pathlib import Path
import re
from urllib.parse import unquote


def main():
    stage=Path(__file__).resolve().parents[1]
    root=stage.parents[1]
    required=(
        'README.md','操作手册.md','阶段报告.md','交付复核与改进-20261201.md',
        '00-任务书/第五周任务讲解.docx','00-任务书/第六周任务讲解.docx',
        '00-任务书/第7-9周任务讲解.docx',
        '01-代码目录/数据库迁移脚本/migration.sql','01-代码目录/数据库测试脚本/regression.sql',
        '02-结果目录/01-设计与ER图/ER图/ER图-v0.2.png',
        '02-结果目录/01-设计与ER图/ER图/喜茶门店管理系统ER图-v0.2.drawio',
        '02-结果目录/01-设计与ER图/第6周-依赖与范式/依赖与范式分析.md',
        '02-结果目录/01-设计与ER图/第6周-依赖与范式/重构方案.md',
        '02-结果目录/02-数据库迁移与回归/迁移前基线结果.md',
        '02-结果目录/02-数据库迁移与回归/回归测试结果.md',
        '02-结果目录/02-数据库迁移与回归/HeyTeaStoreDB_v0.1_迁移前备份.bak',
        '03-ai_log/AI使用记录-week5.md','03-ai_log/AI使用记录-week6.md',
        '03-ai_log/AI使用记录-week7-9.md','04-过程记录与分工/分工说明-总览.md',
    )
    missing=[p for p in required if not (root/p).is_file()]
    active_docs=('README.md','操作手册.md','阶段报告.md','交付复核与改进-20261201.md',
                 '01-代码目录/README.md','01-代码目录/应用测试脚本/README.md',
                 '02-结果目录/00-结果索引.md')
    broken=[]
    for relative in active_docs:
        p=root/relative
        if not p.exists():continue
        for link in re.findall(r'!?\[[^\]\n]*\]\(([^)\n]+)\)',p.read_text(encoding='utf-8-sig')):
            link=unquote(link.strip().strip('<>').split('#',1)[0])
            if not link or re.match(r'^[A-Za-z]+:',link):continue
            if not (p.parent/link).exists():broken.append({'document':relative,'target':link})
    sql_in_services=[]
    for folder in ('services','routes'):
        for p in (stage/'app'/folder).glob('*.py'):
            tree=ast.parse(p.read_text(encoding='utf-8-sig'))
            for node in ast.walk(tree):
                if isinstance(node,ast.Constant) and isinstance(node.value,str):
                    if re.match(r'^\s*(SELECT|INSERT\s+INTO|UPDATE\s+dbo\.|DELETE\s+FROM|EXEC\s+dbo\.)\b',node.value,re.I):
                        sql_in_services.append({'file':str(p.relative_to(root)),'line':node.lineno})
    leaked_stage3=[]
    for p in (stage/'app').rglob('*.py'):
        if re.search(r'\b(?:sp_discount_quote|fn_replenishment_qty|sp_inventory_adjust|sp_restock_receive)\b',
                     p.read_text(encoding='utf-8-sig')):
            leaked_stage3.append(str(p.relative_to(root)))
    report={'required_materials':len(required),'missing':missing,'broken_active_links':broken,
            'sql_text_in_services_or_routes':sql_in_services,'stage3_object_dependencies':leaked_stage3}
    report['passed']=not any((missing,broken,sql_in_services,leaked_stage3))
    output=root/'02-结果目录/03-最终回归与复现/delivery-reassessment-20261201/material-audit.json'
    output.parent.mkdir(parents=True,exist_ok=True)
    output.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps(report,ensure_ascii=False,indent=2))
    if not report['passed']:raise SystemExit(1)


if __name__=='__main__':main()
