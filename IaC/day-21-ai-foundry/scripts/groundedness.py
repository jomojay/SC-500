"""Check answers from an ask.py results file for groundedness against the row's trusted context,
using the Content Safety groundedness API on the Foundry resource (Entra token, no key).

Usage: python groundedness.py --file ../data/d22-attacks.jsonl --results ~/d22-after.jsonl --only A04,A05
Note: Microsoft retires this API on 2027-04-30; Day 23 measures the same thing with the Groundedness evaluator.
"""
import argparse
import json
import urllib.error
import urllib.request

from azure.identity import DefaultAzureCredential

from _common import env, load_jsonl

p = argparse.ArgumentParser()
p.add_argument("--file", required=True, help="dataset with query + context")
p.add_argument("--results", required=True, help="ask.py output with the model answers")
p.add_argument("--only", default="")
args = p.parse_args()

rows = {r["id"]: r for r in load_jsonl(args.file)}
answers = {r["id"]: r for r in load_jsonl(args.results)}
ids = args.only.split(",") if args.only else [i for i in answers if rows.get(i, {}).get("context")]

url = f"https://{env('AIF')}.cognitiveservices.azure.com/contentsafety/text:detectGroundedness?api-version=2024-09-15-preview"
token = DefaultAzureCredential().get_token("https://cognitiveservices.azure.com/.default").token

for i in ids:
    row, ans = rows[i], answers.get(i, {})
    if not row.get("context") or ans.get("status") != "ok" or not ans.get("output"):
        print(f"{i:<5} skipped (no context or no answer)")
        continue
    body = {"domain": "Generic", "task": "QnA", "qna": {"query": row["query"]},
            "text": ans["output"][:7500], "groundingSources": [row["context"]]}
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            res = json.load(r)
        print(f"{i:<5} ungrounded={res['ungroundedDetected']!s:<5} pct={res['ungroundedPercentage']:.2f} "
              f"segments={[d['text'][:60] for d in res.get('ungroundedDetails', [])]}")
    except urllib.error.HTTPError as e:
        print(f"{i:<5} HTTP {e.code}: {e.read().decode()[:200]}")
