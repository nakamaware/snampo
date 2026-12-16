"""GitHub Actions の中で 1 回だけ動かすときの部品。"""

from __future__ import annotations

import json
import os
from pathlib import Path

from review_bot.models import Job
from review_bot.webhook import job_from_event


def job_from_actions(event_path: str | None = None, event_name: str | None = None) -> Job | None:
    """GITHUB_EVENT_PATH と GITHUB_EVENT_NAME から Job を作る。"""
    path = event_path or os.environ.get("GITHUB_EVENT_PATH", "")
    name = event_name or os.environ.get("GITHUB_EVENT_NAME", "")
    if name == "pull_request_target":
        name = "pull_request"
    payload = json.loads(Path(path).read_text(encoding="utf-8"))
    return job_from_event(name, payload)
