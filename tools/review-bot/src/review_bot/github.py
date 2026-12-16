"""GitHub API の呼び出し。GitHub App の鍵で、入れたリポジトリの分だけ動く。"""

from __future__ import annotations

import base64
import time
from dataclasses import dataclass
from typing import Any, Protocol

import jwt
import requests

from review_bot.models import ChangedFile

API = "https://api.github.com"
TIMEOUT = 20
EYES = "eyes"


@dataclass(frozen=True)
class PullRequest:
    """判定に使う PR の情報。"""

    repo: str
    number: int
    title: str
    body: str
    author: str
    author_type: str
    head_sha: str
    base_ref: str
    state: str
    draft: bool
    additions: int
    deletions: int
    changed_files: int


class GitHubApi(Protocol):
    """判定の本体が使う GitHub の操作。テストでは偽物に差し替える。"""

    def get_pull(self, repo: str, number: int) -> PullRequest:
        """PR を読む。"""
        ...

    def list_files(self, repo: str, number: int) -> list[ChangedFile]:
        """PR で変わったファイルを読む。"""
        ...

    def permission(self, repo: str, login: str) -> str:
        """書いた人の権限 (admin / maintain / write / triage / read / none)。"""
        ...

    def read_file(self, repo: str, path: str, ref: str) -> str | None:
        """ファイルを読む。なければ None。"""
        ...

    def add_eyes(self, repo: str, number: int) -> int | None:
        """PR に 👀 を付け、付けたリアクションの番号を返す。"""
        ...

    def remove_reaction(self, repo: str, number: int, reaction_id: int) -> None:
        """付けたリアクションを外す。"""
        ...

    def create_review(
        self,
        repo: str,
        number: int,
        commit_id: str,
        body: str,
        comments: list[dict[str, Any]],
    ) -> None:
        """コメントだけのレビューを出す (event は COMMENT 固定)。"""
        ...


def app_jwt(app_id: str, private_key: str, now: float | None = None) -> str:
    """GitHub App として名乗るための JWT。時計のずれに備えて 60 秒前から有効にする。"""
    issued = int(now if now is not None else time.time()) - 60
    payload = {"iat": issued, "exp": issued + 540, "iss": app_id}
    return jwt.encode(payload, private_key, algorithm="RS256")


class AppAuth:
    """App の JWT と、リポジトリごとの入れた先トークンを作る。"""

    def __init__(
        self, app_id: str, private_key: str, session: requests.Session | None = None
    ) -> None:
        self.app_id = app_id
        self.private_key = private_key
        self.session = session or requests.Session()
        self._tokens: dict[str, tuple[str, float]] = {}

    def jwt_headers(self) -> dict[str, str]:
        """App として呼ぶときのヘッダー。"""
        return _headers(app_jwt(self.app_id, self.private_key))

    def installation_token(self, repo: str) -> str:
        """リポジトリに入れた App のトークン。期限の 5 分前までは使い回す。"""
        cached = self._tokens.get(repo)
        if cached and cached[1] - 300 > time.time():
            return cached[0]
        r = self.session.get(
            f"{API}/repos/{repo}/installation", headers=self.jwt_headers(), timeout=TIMEOUT
        )
        r.raise_for_status()
        inst_id = r.json()["id"]
        r = self.session.post(
            f"{API}/app/installations/{inst_id}/access_tokens",
            headers=self.jwt_headers(),
            timeout=TIMEOUT,
        )
        r.raise_for_status()
        token = r.json()["token"]
        self._tokens[repo] = (token, time.time() + 3600)
        return token


class GitHubClient:
    """GitHubApi の本物。"""

    def __init__(self, auth: AppAuth) -> None:
        self.auth = auth
        self.session = auth.session

    def _h(self, repo: str) -> dict[str, str]:
        return _headers(self.auth.installation_token(repo))

    def _get(self, repo: str, path: str, **params: Any) -> requests.Response:  # noqa: ANN401
        r = self.session.get(f"{API}{path}", headers=self._h(repo), params=params, timeout=TIMEOUT)
        r.raise_for_status()
        return r

    def get_pull(self, repo: str, number: int) -> PullRequest:
        """PR を読む。"""
        d = self._get(repo, f"/repos/{repo}/pulls/{number}").json()
        return PullRequest(
            repo=repo,
            number=number,
            title=d.get("title") or "",
            body=d.get("body") or "",
            author=(d.get("user") or {}).get("login", ""),
            author_type=(d.get("user") or {}).get("type", ""),
            head_sha=(d.get("head") or {}).get("sha", ""),
            base_ref=(d.get("base") or {}).get("ref", ""),
            state=d.get("state", ""),
            draft=bool(d.get("draft")),
            additions=int(d.get("additions") or 0),
            deletions=int(d.get("deletions") or 0),
            changed_files=int(d.get("changed_files") or 0),
        )

    def list_files(self, repo: str, number: int) -> list[ChangedFile]:
        """PR で変わったファイルを読む (最大 3000 件まで、100 件ずつ)。"""
        files: list[ChangedFile] = []
        for page in range(1, 31):
            batch = self._get(
                repo, f"/repos/{repo}/pulls/{number}/files", per_page=100, page=page
            ).json()
            files.extend(
                ChangedFile(
                    path=f["filename"],
                    status=f.get("status", ""),
                    patch=f.get("patch") or "",
                    additions=int(f.get("additions") or 0),
                    deletions=int(f.get("deletions") or 0),
                )
                for f in batch
            )
            if len(batch) < 100:
                break
        return files

    def permission(self, repo: str, login: str) -> str:
        """書いた人の権限。"""
        r = self.session.get(
            f"{API}/repos/{repo}/collaborators/{login}/permission",
            headers=self._h(repo),
            timeout=TIMEOUT,
        )
        if r.status_code == 404:
            return "none"
        r.raise_for_status()
        return r.json().get("permission", "none")

    def read_file(self, repo: str, path: str, ref: str) -> str | None:
        """ファイルを読む。"""
        r = self.session.get(
            f"{API}/repos/{repo}/contents/{path}",
            headers=self._h(repo),
            params={"ref": ref},
            timeout=TIMEOUT,
        )
        if r.status_code == 404:
            return None
        r.raise_for_status()
        d = r.json()
        if not isinstance(d, dict) or d.get("encoding") != "base64":
            return None
        return base64.b64decode(d.get("content", "")).decode("utf-8", errors="replace")

    def add_eyes(self, repo: str, number: int) -> int | None:
        """PR に 👀 を付ける。"""
        r = self.session.post(
            f"{API}/repos/{repo}/issues/{number}/reactions",
            headers=self._h(repo),
            json={"content": EYES},
            timeout=TIMEOUT,
        )
        if r.status_code >= 400:
            return None
        return r.json().get("id")

    def remove_reaction(self, repo: str, number: int, reaction_id: int) -> None:
        """付けた 👀 を外す。"""
        self.session.delete(
            f"{API}/repos/{repo}/issues/{number}/reactions/{reaction_id}",
            headers=self._h(repo),
            timeout=TIMEOUT,
        )

    def create_review(
        self,
        repo: str,
        number: int,
        commit_id: str,
        body: str,
        comments: list[dict[str, Any]],
    ) -> None:
        """コメントだけのレビューを出す。"""
        r = self.session.post(
            f"{API}/repos/{repo}/pulls/{number}/reviews",
            headers=self._h(repo),
            json={"commit_id": commit_id, "body": body, "event": "COMMENT", "comments": comments},
            timeout=TIMEOUT,
        )
        r.raise_for_status()


class AppDeliveries:
    """App に届いた通知の一覧と、届け直し。App の JWT で呼ぶ。"""

    def __init__(self, auth: AppAuth) -> None:
        self.auth = auth

    def list(self, cursor: str | None = None) -> tuple[list[dict[str, Any]], str | None]:
        """通知を新しい順に 100 件読み、次のページの cursor も返す。"""
        params: dict[str, Any] = {"per_page": 100}
        if cursor:
            params["cursor"] = cursor
        r = self.auth.session.get(
            f"{API}/app/hook/deliveries",
            headers=self.auth.jwt_headers(),
            params=params,
            timeout=TIMEOUT,
        )
        r.raise_for_status()
        nxt = r.links.get("next", {}).get("url")
        next_cursor = None
        if nxt and "cursor=" in nxt:
            next_cursor = nxt.split("cursor=", 1)[1].split("&", 1)[0]
        return r.json(), next_cursor

    def redeliver(self, delivery_id: int) -> None:
        """失敗した通知を届け直してもらう。"""
        r = self.auth.session.post(
            f"{API}/app/hook/deliveries/{delivery_id}/attempts",
            headers=self.auth.jwt_headers(),
            timeout=TIMEOUT,
        )
        r.raise_for_status()


def _headers(token: str) -> dict[str, str]:
    return {
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "snampo-review-bot",
    }
