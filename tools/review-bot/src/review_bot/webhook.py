"""GitHub からの通知を確かめて、仕事 (Job) に変える。"""

from __future__ import annotations

import hashlib
import hmac
import json
from typing import Any

from review_bot.models import Job, JobKind

REVIEW_ACTIONS = frozenset({"opened", "synchronize", "reopened", "ready_for_review"})


def verify_signature(secret: str, body: bytes, signature_header: str | None) -> bool:
    """X-Hub-Signature-256 を確かめる。比べ方は時間が一定の compare_digest。"""
    if not secret or not signature_header or not signature_header.startswith("sha256="):
        return False
    expected = "sha256=" + hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected, signature_header)


def job_from_event(event: str, payload: dict[str, Any], delivery_id: str = "") -> Job | None:
    """扱う通知なら Job を返し、扱わない通知なら None を返す。"""
    if event != "pull_request":
        return None
    if payload.get("action") not in REVIEW_ACTIONS:
        return None
    pr = payload.get("pull_request") or {}
    if pr.get("draft") or pr.get("state") != "open":
        return None
    repo = (payload.get("repository") or {}).get("full_name", "")
    number = pr.get("number")
    head_sha = (pr.get("head") or {}).get("sha", "")
    if not repo or not isinstance(number, int):
        return None
    return Job(
        kind=JobKind.REVIEW,
        repo=repo,
        pr_number=number,
        head_sha=head_sha,
        delivery_id=delivery_id,
    )


def parse_body(body: bytes) -> dict[str, Any]:
    """通知の本文を読む。JSON でなければ空。"""
    try:
        data = json.loads(body)
    except (ValueError, UnicodeDecodeError):
        return {}
    return data if isinstance(data, dict) else {}
