from decimal import Decimal, InvalidOperation
from functools import wraps
import re

import pyodbc


class OperationError(Exception):
    def __init__(self, code, message, status=400):
        super().__init__(message)
        self.code, self.message, self.status = code, message, status


def database_errors(function):
    @wraps(function)
    def wrapped(*args, **kwargs):
        try:
            return function(*args, **kwargs)
        except pyodbc.Error as exc:
            # Match native diagnostic numbers, never expose SQL/connection details.
            numbers = set(re.findall(r'\((\d+)\)', ' '.join(map(str, exc.args))))
            if '229' in numbers:
                raise OperationError('E2002', '数据库权限不足，请联系管理员', 403) from exc
            if numbers & {'50001', '50003'}:
                raise OperationError('E5002', '库存记录未通过一致性校验，本次操作已回滚', 409) from exc
            if numbers & {'2627', '2601', '547', '8115'}:
                raise OperationError('E5002', '数据冲突或超出允许范围，本次操作已回滚', 409) from exc
            if numbers & {'1205', '1222'}:
                raise OperationError('E5003', '库存正在处理其他请求，本次操作已回滚，请稍后重试', 500) from exc
            state = str(exc.args[0]) if exc.args else ''
            if state.startswith(('08','IM','28')) or state in ('HYT00','HYT01') or numbers & {'18456','4060'}:
                raise OperationError('E5001', '数据库暂时无法连接，请稍后重试', 503) from exc
            raise OperationError('E5003', '数据库事务未能完成，本次操作已回滚', 500) from exc
    return wrapped


def require_role(actor, *roles):
    if actor is None:
        raise OperationError('E2001', '请先登录', 401)
    if actor.role not in roles:
        raise OperationError('E2002', '没有权限执行该操作', 403)


def positive_integer(value, label):
    if isinstance(value, bool) or not re.fullmatch(r'[1-9]\d{0,9}', str(value)):
        raise OperationError('E1001', label + '必须为正整数')
    number = int(value)
    if number > 2147483647:
        raise OperationError('E1001', label + '超出范围')
    return number


def text(value, label, limit, required=False):
    if value is None:
        value = ''
    if not isinstance(value, str):
        raise OperationError('E1001', label + '格式不正确')
    value = value.strip()
    # SQL Server NVARCHAR limits count UTF-16 code units.
    try:
        length = len(value.encode('utf-16-le')) // 2
    except UnicodeError:
        raise OperationError('E1001', label + '包含无效字符')
    if length > limit or (required and not value):
        raise OperationError('E1001', label + '为空或超过长度限制')
    return value


def resource_id(value):
    try:
        return positive_integer(value,'记录ID')
    except OperationError:
        raise OperationError('E3001','记录不存在',404)


def quantity(value):
    try:
        if isinstance(value, bool):
            raise ValueError()
        number = Decimal(str(value))
        if not number.is_finite() or number == 0 or abs(number) > Decimal('99999999.99'):
            raise ValueError()
        if number != number.quantize(Decimal('.01')):
            raise ValueError()
        return number
    except (ValueError, InvalidOperation):
        raise OperationError('E1001', '调整量须为非零数字，最多两位小数且不超范围')
