import hashlib
from decimal import Decimal
from .. import db
from ..repositories import recipe_repo as repo
from ..repositories import transaction_repo as tx
from .operation_error import OperationError, database_errors, require_role, positive_integer, resource_id, quantity


def version(rows):
    value=';'.join(f"{r['material_id']}:{format(r['quantity'].normalize(),'f')}" for r in rows)
    return hashlib.sha256(value.encode()).hexdigest()


@database_errors
def editor(product_id):
    with db.transaction() as cur:
        product=repo.lock_product(cur,resource_id(product_id))
        if not product:raise OperationError('E3001','商品不存在',404)
        rows=repo.read_recipe(cur,product_id)
        rights=tx.one(cur,"""SELECT HAS_PERMS_BY_NAME('dbo.recipe','OBJECT','INSERT') AS i,
            HAS_PERMS_BY_NAME('dbo.recipe','OBJECT','UPDATE') AS u,
            HAS_PERMS_BY_NAME('dbo.recipe','OBJECT','DELETE') AS d""")
        return {'recipe_lines':rows,'recipe_version':version(rows),'materials':repo.materials(cur),
                'can_edit_recipe':all(rights[k]==1 for k in ('i','u','d'))}


def parse(data):
    if not isinstance(data,dict) or not isinstance(data.get('items'),list) or not 1<=len(data['items'])<=50:
        raise OperationError('E1001','配方须包含1至50行原料')
    lines=[]
    for row in data['items']:
        if not isinstance(row,dict):raise OperationError('E1001','配方行格式不正确')
        mid=positive_integer(row.get('material_id'),'原料ID')
        try:amount=quantity(row.get('quantity'))
        except OperationError:
            raise OperationError('E1001','每杯用量须为有效正数，按0.1单位递增且不超过9999999.9') from None
        if amount<=0 or amount>Decimal('9999999.9') or amount!=amount.quantize(Decimal('.1')):
            raise OperationError('E1001','每杯用量须为正数，按0.1单位递增且不超过9999999.9，以兼容中杯和大杯扣料')
        lines.append((mid,amount))
    if len({mid for mid,amount in lines})!=len(lines):
        raise OperationError('E1001','同一种原料不能重复添加，请合并用量')
    return sorted(lines)


@database_errors
def change(actor,product_id,data,save=False):
    require_role(actor,'manager')
    product_id=resource_id(product_id)
    lines=parse(data)
    with db.transaction() as cur:
        tx.validate_actor(cur,actor)
        product=repo.lock_product(cur,product_id)
        if not product:raise OperationError('E3001','商品不存在',404)
        old=repo.read_recipe(cur,product_id)
        current=version(old)
        if data.get('version')!=current:
            raise OperationError('E4001','配方已更新，请刷新编辑页重新核对，避免覆盖他人修改',409)
        material_map={m['material_id']:m for m in repo.materials(cur)}
        if any(mid not in material_map for mid,amount in lines):
            raise OperationError('E1001','配方包含不存在的原料')
        old_map={r['material_id']:r['quantity'] for r in old}
        new_map=dict(lines)
        changes=[{**material_map[mid],'before':old_map.get(mid),'after':new_map.get(mid)}
                 for mid in sorted(old_map.keys()|new_map.keys()) if old_map.get(mid)!=new_map.get(mid)]
        if save and changes:repo.replace(cur,product_id,lines)
        return {'product':product,'version':current,'items':[{'material_id':mid,'quantity':str(amount)} for mid,amount in lines],
                'changes':changes,'changed':bool(changes)}
