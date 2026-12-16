from __future__ import annotations

from dataclasses import replace
from typing import Any

import pytest

from review_bot.github import PullRequest
from review_bot.models import AiReview, ChangedFile
from review_bot.ports import AiUnavailableError

PATCH = """@@ -1,3 +1,4 @@
 import os
-x = 1
+x = 2
+y = os.getenv("Y")
 print(x)
"""


def make_pr(**kw: Any) -> PullRequest:
    base = PullRequest(
        repo="nakamaware/snampo",
        number=7,
        title="feat: 何かを足す",
        body="本文",
        author="kawayama",
        author_type="User",
        head_sha="sha1",
        base_ref="main",
        state="open",
        draft=False,
        additions=2,
        deletions=1,
        changed_files=1,
    )
    return replace(base, **kw)


class FakeGitHub:
    def __init__(self, pr: PullRequest | None = None, files: list[ChangedFile] | None = None):
        self.pr = pr or make_pr()
        self.prs_after: list[PullRequest] = []
        self.files = files or [ChangedFile("backend/app/main.py", "modified", PATCH, 2, 1)]
        self.perm = "write"
        self.repo_files: dict[str, str] = {}
        self.reviews: list[dict[str, Any]] = []
        self.reactions: list[tuple[str, int]] = []

    def get_pull(self, repo: str, number: int) -> PullRequest:
        if self.prs_after:
            return self.prs_after.pop(0)
        return self.pr

    def list_files(self, repo: str, number: int) -> list[ChangedFile]:
        return [
            ChangedFile(f.path, f.status, f.patch, f.additions, f.deletions) for f in self.files
        ]

    def permission(self, repo: str, login: str) -> str:
        return self.perm

    def read_file(self, repo: str, path: str, ref: str) -> str | None:
        return self.repo_files.get(path)

    def add_eyes(self, repo: str, number: int) -> int | None:
        self.reactions.append(("add", 99))
        return 99

    def remove_reaction(self, repo: str, number: int, reaction_id: int) -> None:
        self.reactions.append(("remove", reaction_id))

    def create_review(self, repo, number, commit_id, body, comments) -> None:
        self.reviews.append({"commit_id": commit_id, "body": body, "comments": comments})


class FakeAi:
    def __init__(self, result: AiReview | None = None, fail: bool = False):
        self.result = result or AiReview(summary="よさそうです")
        self.fail = fail
        self.prompts: list[str] = []

    def review(self, system: str, prompt: str) -> AiReview:
        self.prompts.append(prompt)
        if self.fail:
            raise AiUnavailableError("down")
        return self.result


@pytest.fixture
def gh() -> FakeGitHub:
    return FakeGitHub()
