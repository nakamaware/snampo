import hashlib
import hmac

from review_bot.models import JobKind
from review_bot.webhook import job_from_event, verify_signature


def sign(secret: str, body: bytes) -> str:
    return "sha256=" + hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()


def test_signature_ok_and_ng():
    body = b'{"a":1}'
    assert verify_signature("s", body, sign("s", body))
    assert not verify_signature("s", body, sign("other", body))
    assert not verify_signature("s", body, None)
    assert not verify_signature("", body, sign("", body))
    assert not verify_signature("s", body, "sha1=abc")


def payload(action="opened", draft=False, state="open"):
    return {
        "action": action,
        "repository": {"full_name": "nakamaware/snampo"},
        "pull_request": {"number": 3, "draft": draft, "state": state, "head": {"sha": "abc"}},
    }


def test_job_from_pr_events():
    job = job_from_event("pull_request", payload(), "d1")
    assert job is not None
    assert job.kind is JobKind.REVIEW
    assert (job.repo, job.pr_number, job.head_sha, job.delivery_id) == (
        "nakamaware/snampo",
        3,
        "abc",
        "d1",
    )


def test_ignored_events():
    assert job_from_event("issues", payload()) is None
    assert job_from_event("pull_request", payload(action="closed")) is None
    assert job_from_event("pull_request", payload(draft=True)) is None
    assert job_from_event("pull_request", payload(state="closed")) is None
