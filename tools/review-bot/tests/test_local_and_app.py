import hashlib
import hmac
import json
from datetime import UTC, datetime

from fastapi.testclient import TestClient

from review_bot.adapters.local import EnvSecrets, open_local
from review_bot.app import create_app
from review_bot.models import Job, JobKind
from review_bot.redeliver import redeliver_failed

SECRET = "hook-secret"


def pr_event() -> bytes:
    return json.dumps(
        {
            "action": "opened",
            "repository": {"full_name": "nakamaware/snampo"},
            "pull_request": {"number": 1, "state": "open", "head": {"sha": "s"}},
        }
    ).encode()


def post(client: TestClient, body: bytes, delivery: str, secret: str = SECRET):
    sig = "sha256=" + hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()
    return client.post(
        "/webhook",
        content=body,
        headers={
            "X-Hub-Signature-256": sig,
            "X-GitHub-Event": "pull_request",
            "X-GitHub-Delivery": delivery,
        },
    )


def test_webhook_queues_once_and_rejects_bad_signature():
    store, queue = open_local(":memory:")
    client = TestClient(
        create_app(role="hook", webhook_secret=SECRET, store=store, queue=queue, handle=None)
    )
    assert post(client, pr_event(), "d1").json()["status"] == "queued"
    assert post(client, pr_event(), "d1").json()["status"] == "duplicate"
    assert post(client, pr_event(), "d2", secret="wrong").status_code == 401
    item = queue.take()
    assert item is not None
    assert item[1].pr_number == 1
    queue.done(item[0])
    assert queue.take() is None


def test_hook_role_has_no_worker_route():
    store, queue = open_local(":memory:")
    client = TestClient(
        create_app(role="hook", webhook_secret=SECRET, store=store, queue=queue, handle=None)
    )
    assert client.post("/tasks/run", content=b"{}").status_code == 404


def test_worker_token():
    store, _ = open_local(":memory:")
    seen: list[Job] = []
    client = TestClient(
        create_app(
            role="worker",
            webhook_secret="",
            store=store,
            queue=None,
            handle=seen.append,
            worker_token="tok",
        )
    )
    body = Job(JobKind.REVIEW, "a/b", 1).to_json()
    assert client.post("/tasks/run", content=body).status_code == 401
    ok = client.post("/tasks/run", content=body, headers={"X-Review-Bot-Token": "tok"})
    assert ok.status_code == 200
    assert seen[0].repo == "a/b"
    assert client.post("/webhook", content=b"{}").status_code == 404


def test_queue_retries_then_drops():
    _, queue = open_local(":memory:")
    queue.RETRY_DELAYS = (0.0, 0.0, 0.0)
    queue.enqueue(Job(JobKind.REVIEW, "a/b", 1))
    calls = []

    def boom(job: Job) -> None:
        calls.append(job)
        raise RuntimeError

    while queue.run_once(boom):
        pass
    assert len(calls) == 4


def test_env_secrets(tmp_path):
    f = tmp_path / "key"
    f.write_text("from-file\n")
    s = EnvSecrets({"A": "direct", "B_FILE": str(f)})
    assert s.get("A") == "direct"
    assert s.get("B") == "from-file"


class FakeDeliveries:
    def __init__(self, items):
        self.items = items
        self.redelivered: list[int] = []

    def list(self, cursor=None):
        return self.items, None

    def redeliver(self, delivery_id: int) -> None:
        self.redelivered.append(delivery_id)


def test_redeliver_only_failed_once():
    now = datetime(2026, 12, 16, 12, tzinfo=UTC)
    items = [
        {"id": 5, "guid": "g1", "status_code": 502, "delivered_at": "2026-12-16T11:00:00Z"},
        {"id": 4, "guid": "g1", "status_code": 500, "delivered_at": "2026-12-16T10:00:00Z"},
        {"id": 3, "guid": "g2", "status_code": 500, "delivered_at": "2026-12-16T10:00:00Z"},
        {"id": 6, "guid": "g2", "status_code": 202, "delivered_at": "2026-12-16T10:30:00Z"},
        {"id": 1, "guid": "g3", "status_code": 500, "delivered_at": "2026-12-15T01:00:00Z"},
    ]
    store, _ = open_local(":memory:")
    api = FakeDeliveries(items)
    assert redeliver_failed(api, store, now) == [5]
    assert redeliver_failed(api, store, now) == []
