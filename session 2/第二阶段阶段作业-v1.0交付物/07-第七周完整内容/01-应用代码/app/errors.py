"""全局统一异常层：错误码、统一响应结构与全局处理器注册（第 3 棒）。

所有路由抛出的 OperationError / AuthError / ProductError 以及未捕获异常
都在这里统一转换，保证：
- JSON 响应固定为 {ok, data, error, request_id}；
- 页面响应固定渲染 error.html，只含友好提示与 request_id；
- 前端永不接触 SQL、表名、连接串、堆栈等内部细节，细节只进后端日志。
"""

from __future__ import annotations

import logging

from flask import Flask, g, jsonify, render_template, request
from werkzeug.exceptions import HTTPException

from .services.operation_error import OperationError

log = logging.getLogger("app.errors")


class AppError(Exception):
    """应用错误的统一基类。

    第 1、2 棒的业务错误统一使用 OperationError（含错误码/友好文案/HTTP 状态），
    本类作为同一错误族的名义基类，供全局处理器按「代码 + 文案 + 状态」统一兜底；
    现有代码无需改动，新增自定义错误类型时继承本类即可被全局层接管。
    """

    def __init__(self, code: str, message: str, status: int = 400) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.status = status


def json_error(code: str, message: str, status: int) -> tuple:
    """统一 JSON 错误响应结构：{ok, data, error, request_id}。"""
    return (
        jsonify(
            ok=False,
            data=None,
            error={"code": code, "message": message},
            request_id=g.get("request_id", ""),
        ),
        status,
    )


def _page_error(code: str, message: str, status: int) -> tuple:
    g.error_code = code
    return (
        render_template("error.html", code=code, message=message,
                        request_id=g.get("request_id", "")),
        status,
    )


def _respond(code: str, message: str, status: int) -> tuple:
    """同一入口决定 JSON 或页面响应，并把错误码留给请求日志。"""
    g.error_code = code
    if request.is_json or request.accept_mimetypes.best == "application/json":
        return json_error(code, message, status)
    return (
        render_template("error.html", code=code, message=message,
                        request_id=g.get("request_id", "")),
        status,
    )


_HTTP_MESSAGES = {
    401: ("E2001", "请先登录"),
    403: ("E2002", "没有权限执行该操作"),
    404: ("E3001", "页面不存在"),
    405: ("E1001", "请求方式不支持"),
}


def register_error_handlers(app: Flask) -> None:
    """注册全局错误处理器；调用时机在蓝图注册之后、首次请求之前。"""

    @app.errorhandler(OperationError)
    def operation_error(error: OperationError):
        log.warning(
            "request_id=%s 业务错误结束 code=%s status=%s",
            g.get("request_id", "-"), error.code, error.status,
        )
        return _respond(error.code, error.message, error.status)

    @app.errorhandler(AppError)
    def app_error(error: AppError):
        log.warning(
            "request_id=%s 应用错误结束 code=%s status=%s",
            g.get("request_id", "-"), error.code, error.status,
        )
        return _respond(error.code, error.message, error.status)

    from .services.auth_service import AuthError

    @app.errorhandler(AuthError)
    def auth_error(error: AuthError):
        status = 403 if error.code == "E2002" else 401
        log.warning("request_id=%s 认证失败 code=%s", g.get("request_id", "-"), error.code)
        return _respond(error.code, error.message, status)

    from .services.product_service import ProductError

    @app.errorhandler(ProductError)
    def product_error(error: ProductError):
        log.warning("request_id=%s 商品参数错误: %s", g.get("request_id", "-"), error)
        return _respond("E1001", str(error), 400)

    @app.errorhandler(HTTPException)
    def http_error(error: HTTPException):
        code, message = _HTTP_MESSAGES.get(error.code or 500,
                                           ("E5003", "系统暂时无法完成操作，请稍后重试"))
        if error.code and error.code >= 500:
            log.error("request_id=%s HTTP %s: %s", g.get("request_id", "-"), error.code, error)
        return _respond(code, message, error.code or 500)

    @app.errorhandler(Exception)
    def unexpected_error(error: Exception):
        # 详细异常只进后端日志；前端只见统一友好提示与 request_id。
        log.exception(
            "request_id=%s 未捕获异常 path=%s",
            g.get("request_id", "-"), request.path,
        )
        return _respond("E5003", "系统暂时无法完成操作，请稍后重试", 500)
