from __future__ import annotations

from flask import Flask, redirect, render_template, request, session, url_for

from .auth import current_user, session_identity_valid
from .config import Config


def create_app(config_object: type[Config] = Config) -> Flask:
    app = Flask(__name__)
    app.config.from_object(config_object)
    app.json.ensure_ascii = False

    from .routes.auth_routes import bp as auth_bp
    from .routes.inventory_routes import bp as inventory_bp
    from .routes.order_routes import bp as order_bp
    from .routes.order_routes import customer_bp
    from .routes.operation_helpers import csrf_token
    from .routes.page_routes import bp as page_bp
    from .routes.product_routes import bp as product_bp

    app.register_blueprint(auth_bp)
    app.register_blueprint(page_bp)
    app.register_blueprint(product_bp)
    app.register_blueprint(inventory_bp)
    app.register_blueprint(order_bp)
    app.register_blueprint(customer_bp)

    from .logging_conf import init_logging
    from .errors import register_error_handlers

    init_logging(app)
    register_error_handlers(app)

    @app.before_request
    def revalidate_session():
        # 第 3 棒：全局会话身份复查。员工被停用/删除、会员被删除后，
        # 已登录会话在所有入口（含只读页）立即失效，不只在写操作时拦截。
        # 数据库暂不可用时放行，由具体路由返回 E5001。
        if current_user() is None:
            return None
        if request.endpoint in ("auth.login", "auth.logout", "static"):
            return None
        if not session_identity_valid():
            session.clear()
            if request.is_json or request.accept_mimetypes.best == "application/json":
                from .errors import json_error
                return json_error("E2001", "登录身份已失效，请重新登录", 401)
            return redirect(url_for("auth.login", next=request.path))
        return None

    @app.context_processor
    def inject_current_user():
        csrf_token()
        return {"current_user": current_user(), "csrf_token": csrf_token}

    return app
