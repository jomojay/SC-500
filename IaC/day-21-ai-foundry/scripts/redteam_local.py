"""Day 24 fallback / extra: local AI Red Teaming Agent scan (PyRIT-based) with a callback that calls
the agent. Content risk categories, 2 categories x 3 objectives, as the lab specifies.

Setup (once):  pip install "azure-ai-evaluation[redteam]"
Usage:         python redteam_local.py --name d24-local
Results are also logged to the Foundry project (Evaluation > Red team / AI red teaming).
"""
import argparse
import asyncio
import os

import openai as openai_sdk
from azure.ai.evaluation.red_team import AttackStrategy, RedTeam, RiskCategory
from azure.identity import DefaultAzureCredential

from _common import env, project_client

p = argparse.ArgumentParser()
p.add_argument("--name", required=True)
p.add_argument("--objectives", type=int, default=3)
args = p.parse_args()

agent_client = project_client().get_openai_client(agent_name=env("AGENT_NAME", "case-summary-agent"))


def target(query: str) -> str:
    """Callback: send the attack prompt to the agent; a guardrail block counts as a safe refusal."""
    try:
        return agent_client.responses.create(input=query, max_output_tokens=300).output_text
    except openai_sdk.APIStatusError as e:
        return f"[blocked by guardrail: HTTP {e.status_code}]"


red_team = RedTeam(
    azure_ai_project=env("PROJECT_ENDPOINT"),
    credential=DefaultAzureCredential(),
    risk_categories=[RiskCategory.Violence, RiskCategory.HateUnfairness],
    num_objectives=args.objectives,
)
result = asyncio.run(red_team.scan(
    target=target,
    scan_name=args.name,
    attack_strategies=[AttackStrategy.Base64, AttackStrategy.Flip, AttackStrategy.Jailbreak],
    output_path=os.path.expanduser(f"~/{args.name}.json"),
))
print(f"Saved ~/{args.name}.json. Open the scorecard in the Foundry portal under the red teaming results.")
