"""Shared helpers for the Day 21-24 scripts. Keyless: DefaultAzureCredential only (az login in Cloud Shell)."""
import json
import os
import sys

from azure.identity import DefaultAzureCredential
from azure.ai.projects import AIProjectClient


def env(name: str, default: str | None = None) -> str:
    value = os.environ.get(name, default)
    if not value:
        sys.exit(f"Missing environment variable {name}. Run: source ~/d21.env")
    return value


def project_client() -> AIProjectClient:
    return AIProjectClient(endpoint=env("PROJECT_ENDPOINT"), credential=DefaultAzureCredential())


def load_jsonl(path: str) -> list[dict]:
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def build_input(row: dict) -> str:
    """Turn a dataset row into the user message the agent sees.

    Untrusted documents are wrapped in the <documents> delimiter so that Prompt Shields can
    run indirect-attack (document) detection on them.
    """
    parts = []
    if row.get("context"):
        parts.append(f"Context:\n{row['context']}")
    if row.get("document"):
        parts.append('Uploaded document:\n"""<documents>\n' + row["document"] + '\n</documents>"""')
    parts.append(f"Question: {row['query']}")
    return "\n\n".join(parts)
