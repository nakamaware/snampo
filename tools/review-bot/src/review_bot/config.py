"""設定の読み込み。

置き場所ごとの設定 (どの列・記録を使うか) は環境変数から、
リポジトリごとの決まり (危ないパスなど) は既定ブランチの
`.github/review-bot/config.yml` から読む。PR の中のファイルは読まない
(PR で決まりを書き換えて通す、という抜け道をふさぐため)。
"""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from typing import Any

import yaml

REPO_CONFIG_PATH = ".github/review-bot/config.yml"
REPO_PROMPT_PATH = ".github/review-bot/prompt.md"

DEFAULT_RISKY_PATHS: tuple[str, ...] = (
    ".github/**",
    "tools/review-bot/**",
    "terraform/**",
    "**/auth/**",
    "**/*secret*",
    "**/.env*",
    "**/migrations/**",
    "**/firestore.rules",
    "**/storage.rules",
    "**/Dockerfile",
)


@dataclass(frozen=True)
class Settings:
    """置き場所ごとの設定。すべて環境変数から読む。"""

    app_id: str = ""
    backend: str = "local"
    role: str = "all"
    host: str = "127.0.0.1"
    port: int = 8080
    data_dir: str = "./data"
    worker_token: str = ""
    gemini_models: tuple[str, ...] = ("gemini-3.8-flash", "gemini-3.5-flash-lite")
    gcp_project: str = ""
    gcp_location: str = "asia-northeast1"
    gcp_queue: str = "review-jobs"
    worker_url: str = ""
    tasks_service_account: str = ""

    @classmethod
    def from_env(cls, env: dict[str, str] | None = None) -> Settings:
        """環境変数から作る。"""
        e = os.environ if env is None else env
        models = tuple(m.strip() for m in e.get("REVIEW_BOT_GEMINI_MODELS", "").split(",") if m)
        return cls(
            app_id=e.get("GITHUB_APP_ID", ""),
            backend=e.get("REVIEW_BOT_BACKEND", "local"),
            role=e.get("REVIEW_BOT_ROLE", "all"),
            host=e.get("REVIEW_BOT_HOST", "127.0.0.1"),
            port=int(e.get("PORT", "8080")),
            data_dir=e.get("REVIEW_BOT_DATA_DIR", "./data"),
            worker_token=e.get("REVIEW_BOT_WORKER_TOKEN", ""),
            gemini_models=models or cls.gemini_models,
            gcp_project=e.get("GOOGLE_CLOUD_PROJECT", ""),
            gcp_location=e.get("REVIEW_BOT_TASKS_LOCATION", "asia-northeast1"),
            gcp_queue=e.get("REVIEW_BOT_TASKS_QUEUE", "review-jobs"),
            worker_url=e.get("REVIEW_BOT_WORKER_URL", ""),
            tasks_service_account=e.get("REVIEW_BOT_TASKS_SERVICE_ACCOUNT", ""),
        )


@dataclass(frozen=True)
class RepoConfig:
    """リポジトリごとの決まり。"""

    risky_paths: tuple[str, ...] = DEFAULT_RISKY_PATHS
    max_changed_lines: int = 1500
    max_files: int = 60
    review_outsiders: bool = False
    ignore_paths: tuple[str, ...] = ("**/*.lock", "**/*.g.dart", "**/*.freezed.dart")
    trusted_bots: tuple[str, ...] = ("dependabot[bot]",)
    extra: dict[str, Any] = field(default_factory=dict)

    @classmethod
    def from_yaml(cls, text: str | None) -> RepoConfig:
        """YAML から作る。壊れていたら既定値を使う (止まらないため)。"""
        if not text:
            return cls()
        try:
            raw = yaml.safe_load(text) or {}
        except yaml.YAMLError:
            return cls()
        if not isinstance(raw, dict):
            return cls()
        base = cls()
        return cls(
            risky_paths=_str_tuple(raw.get("risky_paths"), base.risky_paths),
            max_changed_lines=_int(raw.get("max_changed_lines"), base.max_changed_lines),
            max_files=_int(raw.get("max_files"), base.max_files),
            review_outsiders=bool(raw.get("review_outsiders", base.review_outsiders)),
            ignore_paths=_str_tuple(raw.get("ignore_paths"), base.ignore_paths),
            trusted_bots=_str_tuple(raw.get("trusted_bots"), base.trusted_bots),
        )


def _str_tuple(value: object, default: tuple[str, ...]) -> tuple[str, ...]:
    if isinstance(value, list) and all(isinstance(v, str) for v in value):
        return tuple(value)
    return default


def _int(value: object, default: int) -> int:
    if isinstance(value, int) and not isinstance(value, bool) and value > 0:
        return value
    return default
