"""Check the archived two-round experiment without a database or network."""
import json
from collections import Counter

import call_llm as gen

ROOT = gen.ROOT
REVIEW = ROOT / "第二棒复核"


def load(path):
    return json.loads(gen.read(path))


def check(condition, message):
    if not condition:
        raise ValueError(message)


def verify(version):
    manifest = load(REVIEW / f"review{version}.json")
    folder = ROOT / "output" / f"round{version}" / manifest["run"]
    report = load(REVIEW / f"round{version}.json")
    summary = load(folder / "summary.json")
    meta, qs, template, schema = gen.prepare(ROOT, version, ROOT / "tools/config.qwen.json")
    check(all(summary[k] == val for k, val in meta.items()), "Input mismatch")
    check(gen.read(folder / "prompt.md") == template and
          gen.read(folder / "schema_context.md") == schema and
          load(folder / "questions.json") == qs, "Snapshot mismatch")
    check(summary["complete"] and summary["run_id"] == manifest["run"] and
          report["round"] == version and list(report["queries"]) == list(qs), "Run mismatch")
    check(summary["sql_sha256"] == manifest["reviewed_sha256"], "Review mismatch")
    for qid, question in qs.items():
        log = load(folder / f"{qid}.json")
        body = gen.payload(meta["config"], template.replace("{{schema}}", schema), question)
        check(log["request_sha256"] == gen.digest(gen.encode(body)), f"{qid}: request")
        check(log["status"] == summary["statuses"][qid] == "received"
              and log["finish_reason"] == "stop" and log["config"] == meta["config"]
              and log["actual_model"] == meta["config"]["model"], f"{qid}: response")
        raw = (folder / f"{qid}.sql").read_bytes().decode()
        check(gen.digest(raw) == log["sql_sha256"] == summary["sql_sha256"][qid], f"{qid}: SQL")
    return report, summary


def main():
    first, s1 = verify(1)
    second, s2 = verify(2)
    check(s2["baseline"] == s1["run_id"] and s1["prompt_sha256"] != s2["prompt_sha256"],
          "Wrong baseline or unchanged template")
    check(first["database"] == second["database"] and
          first["reference_sha256"] == second["reference_sha256"], "Different test context")
    scores = load(REVIEW / "judgments.json")
    check(list(scores) == list(first["queries"]), "Missing judgment")
    counts = Counter()
    for qid, pair in scores.items():
        check(first["queries"][qid]["reference"] == second["queries"][qid]["reference"],
              f"{qid}: reference drift")
        for version, report in enumerate((first, second), 1):
            ok = "error" not in report["queries"][qid]["generated"]
            correct = pair[f"round{version}"]
            check(type(correct) is bool and (ok or not correct), f"{qid}: invalid verdict")
            counts[f"executable{version}"] += ok
            counts[f"correct{version}"] += correct
        change = int(pair["round2"]) - int(pair["round1"])
        counts[{1: "improved", 0: "unchanged", -1: "regressed"}[change]] += 1
    print(gen.encode(dict(counts)))


if __name__ == "__main__":
    main()
