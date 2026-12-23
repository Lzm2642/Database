"""结构化请求日志（第 3 棒）：request_id 贯穿一次请求，失败请求落盘可定位。

- before_request：为每次请求生成 request_id，记录开始时间与当前角色；
- after_request：每个请求输出一行结构化日志（时间、请求标识、操作、角色、状态、结果）；
- 错误细节（堆栈、原始数据库错误）由 app/errors.py 的处理器写入同一日志文件。

日志行采用 JSON（ensure_ascii=False），文件路径由配置 LOG_FILE 指定，默认 logs/app.log。
"""

from __future__ import annotations

import json
import logging
import time
import uuid
from datetime import datetime
from pathlib import Path

from flask import Flask, g, request

request_log = logging.getLogger("app.request")
request_log.setLevel(logging.INFO)
request_log.propagate = False


def _assign_request_id() -> None:
    from .auth import current_user

    g.request_id = uuid.uuid4().hex
    g.request_start = time.perf_counter()
    user = current_user()
    g.current_user_role = user.role if user is not None else None


def _log_request(response) -> object:
    entry = {
        "request_id": g.get("request_id", ""),
        "time": datetime.now().isoformat(timespec="milliseconds"),
        "method": request.method,
        "path": request.path,
        "operation": request.endpoint or "-",
        "role": g.get("current_user_role"),
        "status": response.status_code,
        "error_code": g.get("error_code"),
        "result": "ok" if response.status_code < 400 else "failed",
        "duration_ms": round(
            (time.perf_counter() - g.get("request_start", time.perf_counter())) * 1000, 1
        ),
    }
    request_log.info(json.dumps(entry, ensure_ascii=False))
    return response


def init_logging(app: Flask) -> None:
    log_file = Path(app.config.get("LOG_FILE", "logs/app.log"))
    log_file.parent.mkdir(parents=True, exist_ok=True)

    formatter = logging.Formatter("%(asctime)s %(levelname)s %(name)s %(message)s")
    # create_app 可能被多次调用（测试），先清掉旧 handler 避免重复写行。
    for target in (request_log, logging.getLogger("app.errors")):
        for handler in list(target.handlers):
            target.removeHandler(handler)
            handler.close()
        file_handler = logging.FileHandler(log_file, encoding="utf-8")
        file_handler.setFormatter(formatter)
        target.addHandler(file_handler)

    app.before_request(_assign_request_id)
    app.after_request(_log_request)
