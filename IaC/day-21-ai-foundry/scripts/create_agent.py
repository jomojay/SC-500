"""Create (or add a new version of) the prompt agent from an instructions file.

Usage: python create_agent.py [--instructions ../prompts/agent-instructions-v1.md]
"""
import argparse
import pathlib

from azure.ai.projects.models import PromptAgentDefinition

from _common import env, project_client

here = pathlib.Path(__file__).parent
p = argparse.ArgumentParser()
p.add_argument("--instructions", default=str(here.parent / "prompts" / "agent-instructions-v1.md"))
p.add_argument("--agent", default=env("AGENT_NAME", "case-summary-agent"))
p.add_argument("--model", default=env("MODEL_DEPLOYMENT"))
args = p.parse_args()

instructions = pathlib.Path(args.instructions).read_text(encoding="utf-8")
agent = project_client().agents.create_version(
    agent_name=args.agent,
    definition=PromptAgentDefinition(model=args.model, instructions=instructions),
)
print(f"agent={agent.name} version={agent.version} model={args.model} instructions={pathlib.Path(args.instructions).name}")
