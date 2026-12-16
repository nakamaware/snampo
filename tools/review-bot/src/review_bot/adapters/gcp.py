"""Cloud Run で動かすときの部品 (Cloud Tasks と Firestore)。

`pip install snampo-review-bot[gcp]` で入れたときだけ使う。
"""

from __future__ import annotations

from typing import Any

from review_bot.models import Job


class CloudTasksQueue:
    """ports.Queue の Cloud Tasks 版。処理係の URL を、決まったサービスアカウントの名前で呼ぶ。"""

    def __init__(
        self, project: str, location: str, queue: str, worker_url: str, service_account: str
    ) -> None:
        from google.cloud import tasks_v2

        self._tasks_v2 = tasks_v2
        self.client = tasks_v2.CloudTasksClient()
        self.parent = self.client.queue_path(project, location, queue)
        self.worker_url = worker_url.rstrip("/") + "/tasks/run"
        self.service_account = service_account

    def enqueue(self, job: Job) -> None:
        """仕事を積む。"""
        t = self._tasks_v2
        task = t.Task(
            http_request=t.HttpRequest(
                http_method=t.HttpMethod.POST,
                url=self.worker_url,
                headers={"Content-Type": "application/json"},
                body=job.to_json().encode(),
                oidc_token=t.OidcToken(
                    service_account_email=self.service_account,
                    audience=self.worker_url.rsplit("/tasks/run", 1)[0],
                ),
            ),
        )
        self.client.create_task(parent=self.parent, task=task)


class FirestoreStore:
    """ports.Store の Firestore 版 (プロジェクトの既定のデータベースを使う)。"""

    def __init__(self, project: str) -> None:
        from google.cloud import firestore

        self.db: Any = firestore.Client(project=project or None)

    def remember_delivery(self, delivery_id: str) -> bool:
        """初めての通知なら記録して True。"""
        from google.api_core.exceptions import AlreadyExists
        from google.cloud import firestore

        try:
            self.db.collection("deliveries").document(delivery_id).create(
                {"at": firestore.SERVER_TIMESTAMP}
            )
        except AlreadyExists:
            return False
        return True

    def get_value(self, key: str) -> str | None:
        """値を読む。"""
        snap = self.db.collection("kv").document(_doc_id(key)).get()
        return snap.get("v") if snap.exists else None

    def set_value(self, key: str, value: str) -> None:
        """値を書く。"""
        self.db.collection("kv").document(_doc_id(key)).set({"v": value})


def _doc_id(key: str) -> str:
    return key.replace("/", "_")
