"""Week 14: generate SQL as text only. Never connect to a database."""
import argparse
import hashlib
from http.client import HTTPException
import json
import os
import re
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from urllib import error, parse, request

ROOT = Path(__file__).resolve().parents[1]


def read(path):
    return path.read_text(encoding="utf-8-sig")


def encode(obj):
    return json.dumps(obj, ensure_ascii=False, indent=2)


def save(path, content):
    with path.open("x", encoding="utf-8", newline="") as f:
        f.write(content)


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()


def now():
    return datetime.now(timezone.utc).isoformat()


def local_endpoint(cfg):
    return cfg["endpoint"] == "http://127.0.0.1:18414/v1/chat/completions"


def prepare(root, version, config):
    cfg = json.loads(read(config))
    if set(cfg) != {"endpoint", "model", "temperature", "max_tokens", "timeout_seconds"}:
        raise ValueError("配置字段应与 config.example 一致，密钥只能放在环境变量中")
    url = parse.urlsplit(cfg["endpoint"])
    if not local_endpoint(cfg) and (url.scheme != "https" or not url.hostname or url.username is not None
            or url.query or url.fragment or not url.path.endswith("/chat/completions")):
        raise ValueError("请使用不带凭据或查询参数的 HTTPS Chat Completions 地址")
    if (not cfg["model"].strip() or type(cfg["temperature"]) not in (int, float)
            or not 0 <= cfg["temperature"] <= 2
            or any(type(cfg[k]) != int or cfg[k] <= 0 for k in ("max_tokens", "timeout_seconds"))):
        raise ValueError("模型或生成参数无效")
    schema = read(root / "schema_context.md")
    rows = json.loads(read(root / "questions.json"))
    if not schema.strip() or not isinstance(rows, list) or not 12 <= len(rows) <= 15:
        raise ValueError("需要有效模式及 12–15 道题")
    questions = {}
    for row in rows:
        qid, question = row["id"], row["question"]
        if (not re.fullmatch(r"Q[0-9]{2}", qid) or qid in questions
                or not isinstance(question, str) or not question.strip()):
            raise ValueError("题号重复、格式错误或题目为空")
        questions[qid] = question
    prompt = read(root / "prompts" / f"prompt_v{version}.md")
    if prompt.count("{{schema}}") != 1:
        raise ValueError("模板应含一个 {{schema}} 占位符")
    meta = dict(version=version, config=cfg, schema_sha256=digest(schema),
                questions_sha256=digest(encode(questions)), prompt_sha256=digest(prompt))
    return meta, questions, prompt, schema


def payload(cfg, prompt, question):
    return {k: cfg[k] for k in ("model", "temperature", "max_tokens")} | {
        "messages": [{"role": "system", "content": prompt},
                     {"role": "user", "content": question}]}


class NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def send(cfg, body, key):
    headers = {"Content-Type": "application/json"}
    if local_endpoint(cfg):
        opener = request.build_opener(request.ProxyHandler({}), NoRedirect)
    else:
        headers["Authorization"] = "Bearer " + key
        opener = request.build_opener(NoRedirect)
    req = request.Request(cfg["endpoint"], data=encode(body).encode(), headers=headers)
    with opener.open(req, timeout=cfg["timeout_seconds"]) as response:
        raw = response.read().decode()
    if key and key in raw:
        raise ValueError("拒绝保存含密钥的响应")
    return json.loads(raw)


def compare(root, meta, baseline, ids):
    if meta["version"] == 1:
        if baseline:
            raise ValueError("首轮无需指定对照")
        return
    if not baseline or Path(baseline).name != baseline or baseline in (".", ".."):
        raise ValueError("第二轮需要 --baseline 首轮运行目录名")
    folder = root / "output" / "round1" / baseline
    first = json.loads(read(folder / "summary.json"))
    if first["version"] != 1 or not first["complete"] or list(first["statuses"]) != list(ids):
        raise ValueError("首轮不完整或题号不一致")
    for qid in ids:
        if digest((folder / (qid + ".sql")).read_bytes().decode()) != first["sql_sha256"][qid]:
            raise ValueError(f"{qid} 首轮原文发生改动")
    for k in ("questions_sha256", "schema_sha256", "config"):
        if meta[k] != first[k]:
            raise ValueError(f"两轮输入不一致：{k}")
    if meta["prompt_sha256"] == first["prompt_sha256"]:
        raise ValueError("第二轮提示词没有变化")
    meta["baseline"] = baseline
    meta["baseline_models"] = first["actual_models"]


def run(root, version, config, baseline=None, live=False, transport=send):
    meta, questions, template, schema = prepare(root, version, config)
    compare(root, meta, baseline, questions)
    cfg = meta["config"]
    prompt = template.replace("{{schema}}", schema)
    bodies = {qid: payload(cfg, prompt, q) for qid, q in questions.items()}
    if not live:
        print(encode(meta | {"ids": list(bodies), "mode": "offline", "calls": 0}))
        return 0
    key = "" if local_endpoint(cfg) else os.getenv("W14_API_KEY", "").strip()
    if not key and not local_endpoint(cfg):
        raise ValueError("未设置 W14_API_KEY，未发起调用")
    run_id = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ-") + uuid.uuid4().hex[:8]
    folder = root / "output" / f"round{version}" / run_id
    folder.mkdir(parents=True, exist_ok=False)
    print(folder, flush=True)
    meta.update(run_id=run_id, started=now())
    save(folder / "run.json", encode(meta))
    save(folder / "prompt.md", template)
    save(folder / "questions.json", encode(questions))
    save(folder / "schema_context.md", schema)
    statuses, hashes, models = {}, {}, set()
    blocked = None
    for qid, body in bodies.items():
        record = dict(id=qid, started=now(), request_sha256=digest(encode(body)),
                      version=version, config=cfg)
        sql = ""
        if blocked:
            status = "skipped"
            record["reason"] = blocked
        else:
            try:
                response = transport(cfg, body, key)
                choice = response["choices"][0]
                reason = choice.get("finish_reason")
                model = response.get("model") or "unknown"
                models.add(model)
                record.update(actual_model=model, finish_reason=reason, usage=response.get("usage"))
                sql = choice["message"].get("content") or ""
                if not isinstance(sql, str):
                    sql = ""
                    raise TypeError
                if reason == "length":
                    status = "truncated"
                elif not sql.strip():
                    status = "empty"
                elif reason != "stop":
                    status = "abnormal_finish"
                else:
                    status = "received"
            except error.HTTPError as exc:
                status = f"http_{exc.code}"
                if exc.code in (400, 401, 403, 404, 429):
                    blocked = status
            except (OSError, HTTPException, ValueError, KeyError, IndexError, TypeError, AttributeError) as exc:
                status = "error"
                record["error_type"] = type(exc).__name__
        if sql:
            save(folder / f"{qid}.sql", sql)
            hashes[qid] = digest(sql)
        statuses[qid] = status
        record.update(finished=now(), status=status, sql_sha256=hashes.get(qid))
        save(folder / f"{qid}.json", encode(record))
        print(qid, status, flush=True)
    complete = all(s == "received" for s in statuses.values())
    save(folder / "summary.json", encode(meta | dict(finished=now(), complete=complete,
         statuses=statuses, sql_sha256=hashes, actual_models=sorted(models))))
    return 0 if complete else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--round", type=int, choices=(1, 2), required=True)
    parser.add_argument("--config", type=Path, default=ROOT / "tools/config.example")
    parser.add_argument("--baseline")
    parser.add_argument("--live", action="store_true", help="Send requests; may incur charges")
    args = parser.parse_args()
    try:
        sys.exit(run(ROOT, args.round, args.config, args.baseline, args.live))
    except (OSError, ValueError, TypeError, KeyError, AttributeError) as exc:
        sys.exit(f"运行失败：{exc}")
