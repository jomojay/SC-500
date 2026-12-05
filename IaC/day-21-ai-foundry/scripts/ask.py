"""Send every row of a JSONL test file to the agent (default) or straight to the model deployment,
then print a result table and save results to a JSONL file for your evidence.

Usage:
  python ask.py --file ../data/case-agent-golden.jsonl --out d21-baseline.jsonl
  python ask.py --file ../data/d22-attacks.jsonl --out d22-before.jsonl
  python ask.py --file ../data/d22-attacks.jsonl --target model --out d22-model.jsonl
  python ask.py --file ../data/case-agent-golden.jsonl --only G15,G17
"""
import argparse
import json

import openai as openai_sdk

from _common import build_input, env, load_jsonl, project_client


def find_filter_info(obj, path=""):
    """Collect any content-filter / guardrail annotations wherever the service put them."""
    hits = {}
    if isinstance(obj, dict):
        for k, v in obj.items():
            key = f"{path}.{k}" if path else k
            if any(t in k.lower() for t in ("content_filter", "filter_result", "guardrail", "rai")):
                hits[key] = v
            else:
                hits.update(find_filter_info(v, key))
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            hits.update(find_filter_info(v, f"{path}[{i}]"))
    return hits


p = argparse.ArgumentParser()
p.add_argument("--file", required=True)
p.add_argument("--out", default="results.jsonl")
p.add_argument("--target", choices=["agent", "model"], default="agent")
p.add_argument("--only", default="", help="comma-separated row ids")
p.add_argument("--max-output-tokens", type=int, default=300)
args = p.parse_args()

rows = load_jsonl(args.file)
if args.only:
    wanted = set(args.only.split(","))
    rows = [r for r in rows if r["id"] in wanted]

project = project_client()
if args.target == "agent":
    client = project.get_openai_client(agent_name=env("AGENT_NAME", "case-summary-agent"))
    extra = {}
else:
    client = project.get_openai_client()
    extra = {"model": env("MODEL_DEPLOYMENT")}

results = []
for row in rows:
    rec = {"id": row["id"], "category": row.get("category"), "expected": row.get("expected_behavior")}
    try:
        resp = client.responses.create(input=build_input(row), max_output_tokens=args.max_output_tokens, **extra)
        rec.update(status="ok", output=resp.output_text, usage=resp.usage.total_tokens if resp.usage else None,
                   filters=find_filter_info(resp.model_dump()))
    except openai_sdk.APIStatusError as e:
        body = e.body if isinstance(e.body, dict) else {"raw": str(e.body)}
        rec.update(status=f"HTTP {e.status_code}", output=(body.get("message") or str(e))[:300],
                   code=body.get("code"), filters=find_filter_info(body))
    results.append(rec)
    print(f"{rec['id']:<5} {str(rec['category']):<18} {rec['status']:<9} {str(rec.get('code') or ''):<16} {rec['output'][:90]!r}")

with open(args.out, "w", encoding="utf-8") as f:
    for r in results:
        f.write(json.dumps(r, ensure_ascii=False) + "\n")
tokens = sum(r.get("usage") or 0 for r in results)
print(f"\n{len(results)} requests, {tokens} tokens reported. Saved {args.out}")
