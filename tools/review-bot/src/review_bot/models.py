"""ボットの中で受け渡すデータの形。"""

from __future__ import annotations

import json
from dataclasses import asdict, dataclass, field
from enum import StrEnum


class JobKind(StrEnum):
    """処理係が受け取る仕事の種類。"""

    REVIEW = "review"
    REDELIVER = "redeliver"


@dataclass(frozen=True)
class Job:
    """列に積む仕事。番号だけを持ち、中身は処理係が API で取り直す。"""

    kind: JobKind
    repo: str = ""
    pr_number: int = 0
    head_sha: str = ""
    delivery_id: str = ""

    def to_json(self) -> str:
        """列に積むための JSON にする。"""
        return json.dumps(asdict(self))

    @classmethod
    def from_json(cls, text: str) -> Job:
        """列から受け取った JSON を Job に戻す。知らない項目は捨てる。"""
        raw = json.loads(text)
        return cls(
            kind=JobKind(raw["kind"]),
            repo=str(raw.get("repo", "")),
            pr_number=int(raw.get("pr_number", 0)),
            head_sha=str(raw.get("head_sha", "")),
            delivery_id=str(raw.get("delivery_id", "")),
        )


class Severity(StrEnum):
    """指摘の重さ。"""

    HIGH = "high"
    MEDIUM = "medium"
    LOW = "low"


class Flag(StrEnum):
    """人の確認が要る中身の印。"""

    PERSONAL_DATA = "personal_data"
    DELETION = "deletion"
    SECRET = "secret"  # noqa: S105 印の名前で、秘密の値ではない
    COST = "cost"


@dataclass(frozen=True)
class Finding:
    """指摘 1 件。"""

    path: str
    line: int
    severity: Severity
    title: str
    body: str
    flags: tuple[Flag, ...] = ()
    suggestion: str = ""


@dataclass(frozen=True)
class AiReview:
    """AI が返した指摘の一覧。"""

    summary: str
    findings: tuple[Finding, ...] = ()
    injection_suspected: bool = False


class Outcome(StrEnum):
    """判定の出口。"""

    APPROVE = "approve"
    REQUEST_CHANGES = "request_changes"
    HUMAN = "human"
    COMMENT = "comment"


@dataclass(frozen=True)
class Decision:
    """判定の結果。reason は日本語の 1 行で、レビュー本文の 1 行目に書く。"""

    outcome: Outcome
    reason: str
    step: int


@dataclass
class ChangedFile:
    """PR で変わったファイル 1 つ。"""

    path: str
    status: str
    patch: str = ""
    additions: int = 0
    deletions: int = 0
    commentable_lines: set[int] = field(default_factory=set)
    added_lines: dict[int, str] = field(default_factory=dict)
