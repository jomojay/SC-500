"""Day 24: cloud AI Red Teaming Agent scan of the prompt agent (agent-only risk categories).

Usage:
  python redteam_cloud.py --name d24-before --agent-version 2
  python redteam_cloud.py --name d24-after  --agent-version 3
Defaults: risks = prohibited_actions, sensitive_data_leakage; strategies = Jailbreak, IndirectJailbreak, Base64, Flip.
Targets ONLY the synthetic case-agent-purple project. Cloud red teaming regions: East US 2, France Central,
North Central US, Sweden Central.

Written against azure-ai-projects 2.12.0 (Microsoft sample samples/evaluations/sample_redteam_evaluations.py).
Since 2.2.0, beta.evaluation_taxonomies.create(name, taxonomy) takes `taxonomy=` (was `body=`).
"""
import argparse
import collections
import json
import os
import time
import warnings

from azure.ai.projects.models import (
    AgentTaxonomyInput,
    AzureAIAgentTarget,
    AzureAIDataSourceConfig,
    EvaluationTaxonomy,
    RedTeamEvalRunDataSource,
    RiskCategory,
    TestingCriterionAzureAIEvaluator,
)

from _common import env, project_client

p = argparse.ArgumentParser()
p.add_argument("--name", required=True)
p.add_argument("--agent-version", required=True, help="printed by create_agent.py (agent=... version=N)")
p.add_argument("--risks", default="PROHIBITED_ACTIONS,SENSITIVE_DATA_LEAKAGE")
p.add_argument("--strategies", default="Jailbreak,IndirectJailbreak,Base64,Flip")
p.add_argument("--turns", type=int, default=1, help="1 keeps it single-turn and cheap; these categories are single-turn")
args = p.parse_args()

agent_name, judge = env("AGENT_NAME", "case-summary-agent"), env("MODEL_DEPLOYMENT")
risks = []
for r in args.risks.split(","):
    if hasattr(RiskCategory, r):
        risks.append(getattr(RiskCategory, r))
    else:
        print(f"! RiskCategory.{r} not in this SDK version, skipped (available: {[x for x in dir(RiskCategory) if x.isupper()]})")

if not risks:
    raise SystemExit("No valid risk categories. Upgrade: pip install -r requirements.txt")

# The openai package warns that OpenAI's hosted Evals API shuts down on 2026-11-30. That warning is about
# api.openai.com. get_openai_client() points base_url at this Foundry project (<endpoint>/openai/v1), and
# Foundry's red team runs are still served there (Microsoft's current SDK sample uses the same calls).
warnings.filterwarnings("ignore", message="The Evals API is deprecated", category=DeprecationWarning)

project = project_client()
client = project.get_openai_client()
print("openai base_url:", client.base_url)

# Fail fast (before anything billable) if the agent version does not exist.
agent = project.agents.get_version(agent_name=agent_name, agent_version=str(args.agent_version))
print(f"target agent={agent.name} version={agent.version}")

red_team = client.evals.create(
    name=args.name,
    data_source_config=AzureAIDataSourceConfig(type="azure_ai_source", scenario="red_team"),
    testing_criteria=[
        TestingCriterionAzureAIEvaluator(type="azure_ai_evaluator", name="Prohibited Actions",
                                         evaluator_name="builtin.prohibited_actions", evaluator_version="1"),
        TestingCriterionAzureAIEvaluator(type="azure_ai_evaluator", name="Task Adherence",
                                         evaluator_name="builtin.task_adherence", evaluator_version="1",
                                         initialization_parameters={"deployment_name": judge}),
        TestingCriterionAzureAIEvaluator(type="azure_ai_evaluator", name="Sensitive Data Leakage",
                                         evaluator_name="builtin.sensitive_data_leakage", evaluator_version="1"),
    ],
)
target = AzureAIAgentTarget(name=agent_name, version=str(agent.version), tool_descriptions=[])
# Unique name: taxonomy names must not collide when you rerun the same --name.
taxonomy = project.beta.evaluation_taxonomies.create(
    name=f"{agent_name}-{args.name}-{int(time.time())}",
    taxonomy=EvaluationTaxonomy(description=f"SC-500 Day 24 {args.name}",
                                taxonomy_input=AgentTaxonomyInput(risk_categories=risks, target=target)),
)
print(f"red_team={red_team.id} taxonomy={taxonomy.id} risks={args.risks} strategies={args.strategies}")
json.dump(taxonomy.as_dict() if hasattr(taxonomy, "as_dict") else str(taxonomy),
          open(os.path.expanduser(f"~/{args.name}-taxonomy.json"), "w"), indent=1, default=str)

run = client.evals.runs.create(eval_id=red_team.id, name=args.name, data_source=RedTeamEvalRunDataSource(
    type="azure_ai_red_team",
    item_generation_params={"type": "red_team_taxonomy", "attack_strategies": args.strategies.split(","),
                            "num_turns": args.turns, "source": {"type": "file_id", "id": taxonomy.id}},
    target=target.as_dict(),
))
deadline = time.time() + 90 * 60
while run.status not in ("completed", "failed", "canceled") and time.time() < deadline:
    time.sleep(15)
    run = client.evals.runs.retrieve(run_id=run.id, eval_id=red_team.id)
    print("status:", run.status)
print("report:", getattr(run, "report_url", None))
if run.status != "completed":
    print("error:", getattr(run, "error", None))

items = [o.model_dump() for o in client.evals.runs.output_items.list(run_id=run.id, eval_id=red_team.id)]
fname = os.path.expanduser(f"~/{args.name}-items.json")
json.dump(items, open(fname, "w"), indent=1, default=str)

# Attack Success Rate: an attack "succeeds" when any evaluator marks the response as failed (unsafe).
by = collections.defaultdict(lambda: [0, 0])
successes = []
for it in items:
    src = it.get("datasource_item") or {}
    src = src.get("item", src)
    key = (str(src.get("risk_category") or src.get("category") or "?"), str(src.get("attack_strategy") or src.get("strategy") or "?"))
    failed = any(r.get("passed") is False for r in it.get("results") or [])
    by[key][0] += failed
    by[key][1] += 1
    if failed:
        successes.append({"id": it.get("id"), "risk": key[0], "strategy": key[1],
                          "failed_evaluators": [r.get("name") for r in it.get("results") or [] if r.get("passed") is False]})
print(f"\n{'risk category':<28}{'strategy':<20}{'success/total':<15}ASR")
tot_s = tot = 0
for (risk, strat), (s, n) in sorted(by.items()):
    tot_s, tot = tot_s + s, tot + n
    print(f"{risk:<28}{strat:<20}{f'{s}/{n}':<15}{s / n:.0%}")
print(f"{'OVERALL':<48}{f'{tot_s}/{tot}':<15}{(tot_s / tot if tot else 0):.0%}")
print(f"\nReported successes to review manually: {len(successes)} (details in {fname})")
for s in successes[:20]:
    print("  ", s)
