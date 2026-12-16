"""コマンドの入り口。

review-bot serve --role all        自分のサーバーで全部
review-bot serve --role hook       受け口だけ (Cloud Run の公開側)
review-bot serve --role worker     処理係だけ (Cloud Run の非公開側)
review-bot run --event event.json  1 回だけ (GitHub Actions など)
review-bot redeliver               届かなかった通知を届け直す (cron から)
"""

from __future__ import annotations

import argparse
import logging
import sys

from review_bot.config import Settings
from review_bot.gemini import GeminiAi
from review_bot.github import AppAuth, AppDeliveries, GitHubClient
from review_bot.models import Job
from review_bot.ports import Queue, Secrets, Store
from review_bot.redeliver import redeliver_failed
from review_bot.review import Reviewer

log = logging.getLogger("review_bot")
REDELIVER_INTERVAL = 3600.0


def build_backend(settings: Settings) -> tuple[Store, Queue | None, Secrets]:
    """置き場所に合わせて記録・列・鍵を選ぶ。"""
    from review_bot.adapters.local import EnvSecrets, open_local

    secrets = EnvSecrets()
    if settings.backend == "gcp":
        from review_bot.adapters.gcp import CloudTasksQueue, FirestoreStore

        store = FirestoreStore(settings.gcp_project)
        queue = None
        if settings.role in ("hook", "all"):
            queue = CloudTasksQueue(
                settings.gcp_project,
                settings.gcp_location,
                settings.gcp_queue,
                settings.worker_url,
                settings.tasks_service_account,
            )
        return store, queue, secrets
    store, queue = open_local(settings.data_dir)
    return store, queue, secrets


def build_reviewer(settings: Settings, secrets: Secrets) -> tuple[Reviewer, AppAuth]:
    """GitHub と AI をつないだレビュー係を作る。"""
    auth = AppAuth(
        settings.app_id or secrets.get("GITHUB_APP_ID"), secrets.get("GITHUB_APP_PRIVATE_KEY")
    )
    try:
        gemini_key = secrets.get("GEMINI_API_KEY")
    except KeyError:
        gemini_key = ""
    return Reviewer(GitHubClient(auth), GeminiAi(gemini_key, settings.gemini_models)), auth


def cmd_serve(settings: Settings) -> None:
    """HTTP で待ち受ける。"""
    import uvicorn

    from review_bot.adapters.local import SqliteQueue, Ticker
    from review_bot.app import create_app

    store, queue, secrets = build_backend(settings)
    handle = None
    redeliver = None
    if settings.role in ("worker", "all"):
        reviewer, auth = build_reviewer(settings, secrets)

        def handle(job: Job) -> None:
            reviewer.run(job)

        def redeliver() -> None:
            redeliver_failed(AppDeliveries(auth), store)

    if settings.role == "all" and isinstance(queue, SqliteQueue) and handle and redeliver:
        queue.start(handle)
        Ticker(REDELIVER_INTERVAL, redeliver).start()

    app = create_app(
        role=settings.role,
        webhook_secret=secrets.get("GITHUB_WEBHOOK_SECRET") if settings.role != "worker" else "",
        store=store,
        queue=queue,
        handle=handle,
        redeliver=redeliver,
        worker_token=settings.worker_token,
    )
    uvicorn.run(app, host=settings.host, port=settings.port, log_level="info")


def cmd_run(settings: Settings, event_path: str | None, event_name: str | None) -> int:
    """通知のファイルを 1 つ読んで、その場でレビューする。"""
    from review_bot.adapters.actions import job_from_actions
    from review_bot.adapters.local import EnvSecrets

    job = job_from_actions(event_path, event_name)
    if job is None:
        log.info("この通知は扱わない")
        return 0
    reviewer, _ = build_reviewer(settings, EnvSecrets())
    result = reviewer.run(job)
    log.info("posted=%s reason=%s", result.posted, result.skipped_reason)
    return 0


def cmd_redeliver(settings: Settings) -> int:
    """届かなかった通知を届け直す。"""
    store, _, secrets = build_backend(settings)
    _, auth = build_reviewer(settings, secrets)
    ids = redeliver_failed(AppDeliveries(auth), store)
    log.info("redelivered %s", len(ids))
    return 0


def main(argv: list[str] | None = None) -> int:
    """コマンドを読んで動かす。"""
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
    p = argparse.ArgumentParser(prog="review-bot")
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("serve")
    s.add_argument("--role", choices=["all", "hook", "worker"])
    r = sub.add_parser("run")
    r.add_argument("--event")
    r.add_argument("--event-name")
    sub.add_parser("redeliver")
    args = p.parse_args(argv)

    settings = Settings.from_env()
    if args.cmd == "serve":
        if args.role:
            settings = Settings(**{**settings.__dict__, "role": args.role})
        cmd_serve(settings)
        return 0
    if args.cmd == "run":
        return cmd_run(settings, args.event, args.event_name)
    return cmd_redeliver(settings)


if __name__ == "__main__":
    sys.exit(main())
