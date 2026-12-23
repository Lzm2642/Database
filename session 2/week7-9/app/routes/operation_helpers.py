import secrets
from functools import wraps

from flask import flash, g, jsonify, redirect, request, session

from ..auth import current_user
from ..services.operation_error import OperationError, require_role


def csrf_token():
    if 'operation_csrf' not in session:
        session['operation_csrf'] = secrets.token_hex(32)
    return session['operation_csrf']


def check_csrf(required=True):
    """校验 CSRF 令牌（第 3 棒：登录/退出/商品写操作统一接入）。"""
    expected = session.get('operation_csrf')
    if expected is None:
        if required:
            raise OperationError('E2002', '页面已过期，请刷新后重试', 403)
        return
    actual = request.headers.get('X-CSRF-Token') or request.form.get('csrf_token', '')
    if (not isinstance(actual,str) or not isinstance(expected,str) or len(actual)!=64
        or not actual.isascii() or not secrets.compare_digest(actual,expected)):
        raise OperationError('E2002', '页面已过期，请刷新后重试', 403)


def write_operation(*roles):
    def decorator(function):
        @wraps(function)
        def wrapped(*args, **kwargs):
            require_role(current_user(), *roles)
            check_csrf()
            return function(*args, **kwargs)
        return wrapped
    return decorator


def payload():
    if request.is_json:
        data = request.get_json(silent=True)
        if not isinstance(data, dict):
            raise OperationError('E1001', '请求必须为JSON对象')
        return data
    return request.form.to_dict()


def success(data, location, status=200):
    if request.is_json or request.accept_mimetypes.best == 'application/json':
        return jsonify(ok=True, data=data, error=None,
                       request_id=g.get('request_id', ''), redirect=location), status
    flash('操作成功', 'success')
    return redirect(location, code=303)
