"""HTTP の受け口。役割 (role) によって開ける口を変える。

- hook: GitHub の通知を受けて列に積むだけ (外に公開する)
- worker: 列から呼ばれてレビューする (外に公開しない)
- all: 両方を 1 つのプロセスで (自分のサーバー向け)
"""

from __future__ import annotations

import hmac
import logging
from collections.abc import Callable

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse

from review_bot.models import Job, JobKind
from review_bot.ports import Queue, Store
from review_bot.webhook import job_from_event, parse_body, verify_signature

log = logging.getLogger(__name__)


def create_app(
    *,
    role: str,
    webhook_secret: str,
    store: Store,
    queue: Queue | None,
    handle: Callable[[Job], object] | None,
    redeliver: Callable[[], object] | None = None,
    worker_token: str = "",
) -> FastAPI:
    """受け口を作る。"""
    app = FastAPI(title="snampo review bot", docs_url=None, redoc_url=None, openapi_url=None)

    @app.get("/healthz")
    def healthz() -> dict[str, str]:
        return {"status": "ok", "role": role}

    if role in ("hook", "all"):

        @app.post("/webhook")
        async def webhook(request: Request) -> JSONResponse:
            body = await request.body()
            if not verify_signature(
                webhook_secret, body, request.headers.get("X-Hub-Signature-256")
            ):
                raise HTTPException(status_code=401, detail="bad signature")
            event = request.headers.get("X-GitHub-Event", "")
            delivery = request.headers.get("X-GitHub-Delivery", "")
            job = job_from_event(event, parse_body(body), delivery)
            if job is None:
                return JSONResponse({"status": "ignored"}, status_code=202)
            if delivery and not store.remember_delivery(delivery):
                return JSONResponse({"status": "duplicate"}, status_code=200)
            if queue is None:
                raise HTTPException(status_code=500, detail="no queue")
            queue.enqueue(job)
            return JSONResponse({"status": "queued"}, status_code=202)

    if role in ("worker", "all"):

        def check_token(request: Request) -> None:
            if worker_token and not hmac.compare_digest(
                request.headers.get("X-Review-Bot-Token", ""), worker_token
            ):
                raise HTTPException(status_code=401, detail="bad token")

        @app.post("/tasks/run")
        async def run_task(request: Request) -> dict[str, str]:
            check_token(request)
            if handle is None:
                raise HTTPException(status_code=500, detail="no worker")
            try:
                job = Job.from_json((await request.body()).decode())
            except (ValueError, KeyError) as e:
                raise HTTPException(status_code=400, detail="bad job") from e
            if job.kind is JobKind.REDELIVER and redeliver is not None:
                redeliver()
            else:
                handle(job)
            return {"status": "done"}

        @app.post("/cron/redeliver")
        async def cron_redeliver(request: Request) -> dict[str, str]:
            check_token(request)
            if redeliver is not None:
                redeliver()
            return {"status": "done"}

    return app
