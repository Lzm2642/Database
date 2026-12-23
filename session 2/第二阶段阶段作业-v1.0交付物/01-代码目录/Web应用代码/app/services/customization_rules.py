"""Teaching rules confirmed by the user on 2026-10-29; quantities use material.unit."""
import json
import re
from decimal import Decimal

from .operation_error import OperationError, positive_integer, text

CUP_MULTIPLIERS = {'中杯': Decimal('1'), '大杯': Decimal('1.3')}
ADDONS = {
    '芝士奶盖': ('M007', '克', Decimal('30')),
    '黑糖珍珠': ('M016', '克', Decimal('30')),
    '芋圆': ('M019', '克', Decimal('30')),
    '芋头泥': ('M020', '克', Decimal('30')),
    '椰椰雪糕': ('M021', '个', Decimal('1')),
    '桂花冻': ('M022', '克', Decimal('30')),
    '脆啵啵': ('M017', '克', Decimal('30')),
}
ALLOWED = {
    '杯型': set(CUP_MULTIPLIERS),
    '温度': {'热', '少冰', '去冰', '正常冰'},
    '甜度': {'无糖', '三分糖', '半糖', '全糖'},
    '加料': set(ADDONS),
}


def addon_ids(value):
    if value is None:
        return []
    if not isinstance(value,list) or len(value)>len(ADDONS):
        raise OperationError('E1001','加料须为选项ID列表，每种每杯最多一份')
    values = [positive_integer(v,'加料选项ID') for v in value]
    if len(values)!=len(set(values)):
        raise OperationError('E1001','同一种加料每杯只能选择一份')
    return sorted(values)


def decode_snapshot(raw):
    snapshot = json.loads(raw)
    base = {'v','cup','temperature','sweetness'}
    if not isinstance(snapshot,dict) or type(snapshot.get('v')) is not int:
        raise ValueError('Unrecognized snapshot')
    if snapshot['v']==3 and set(snapshot)=={'v','o'}:
        packed=snapshot['o']
        if not isinstance(packed,str) or not re.fullmatch(r'[0-9a-z]{1,6}(?:\.[0-9a-z]{1,6}){2,9}',packed):
            raise ValueError('Invalid compact snapshot')
        values=[int(value,36) for value in packed.split('.')]
        snapshot={'v':3,'cup':values[0],'temperature':values[1],'sweetness':values[2],'addons':values[3:]}
    if not (snapshot['v']==1 and set(snapshot)==base or snapshot['v'] in (2,3) and set(snapshot)==base|{'addons'}):
        raise ValueError('Unrecognized snapshot version')
    for key in ('cup','temperature','sweetness'):
        if type(snapshot[key]) is not int or not 0<snapshot[key]<=2147483647:
            raise ValueError('Invalid option ID')
    snapshot.setdefault('addons',[])
    if not isinstance(snapshot['addons'],list) or any(type(v) is not int or not 0<v<=2147483647 for v in snapshot['addons']):
        raise ValueError('Invalid addon IDs')
    if len(snapshot['addons'])>len(ADDONS) or len(set(snapshot['addons']))!=len(snapshot['addons']):
        raise ValueError('Invalid addon IDs')
    return snapshot


def encode_snapshot(cup,temperature,sweetness,addons):
    try:
        raw = json.dumps({'v':2,'cup':cup,'temperature':temperature,'sweetness':sweetness,'addons':addons},separators=(',',':'))
        # Validate before base conversion; malformed negative IDs must never enter it.
        decode_snapshot(raw)
    except (ValueError,TypeError):
        raise OperationError('E1001','规格快照包含无效的选项编号')
    if len(raw)>100:
        # Keep legal large database IDs within the existing NVARCHAR(100), without DDL.
        def base36(number):
            digits='0123456789abcdefghijklmnopqrstuvwxyz'
            result=''
            while number:
                number,remainder=divmod(number,36)
                result=digits[remainder]+result
            return result or '0'
        raw=json.dumps({'v':3,'o':'.'.join(base36(value) for value in [cup,temperature,sweetness,*addons])},separators=(',',':'))
    return text(raw,'规格快照',100,True)
