"""判定の本体。PR を読み、AI に指摘を出させ、コードで出口を決める。

最初の版はコメントしか出さない。承認・変更依頼にする条件がそろっても、
「本番ならこうする」と本文の 1 行目に書くだけにする。
"""

from __future__ import annotations

import logging
import re
from dataclasses import dataclass, field
from fnmatch import fnmatchcase
from typing import Any

from review_bot.config import REPO_CONFIG_PATH, REPO_PROMPT_PATH, RepoConfig
from review_bot.diff import annotate
from review_bot.github import GitHubApi, PullRequest
from review_bot.models import (
    AiReview,
    ChangedFile,
    Decision,
    Finding,
    Flag,
    Job,
    Outcome,
    Severity,
)
from review_bot.ports import Ai, AiUnavailableError
from review_bot.prompt import DEFAULT_SYSTEM, build_prompt

log = logging.getLogger(__name__)

WRITE_PERMISSIONS = frozenset({"admin", "maintain", "write"})
DEPENDABOT_MAJOR_RE = re.compile(r"from v?(\d+)\S* to v?(\d+)\S*")
SECRET_PATTERNS = (
    re.compile(r"AKIA[0-9A-Z]{16}"),
    re.compile(r"AIza[0-9A-Za-z_\-]{35}"),
    re.compile(r"gh[pousr]_[0-9A-Za-z]{36,}"),
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"xox[baprs]-[0-9A-Za-z-]{10,}"),
    re.compile(r"sk-[0-9A-Za-z]{32,}"),
)
OUTCOME_LABEL = {
    Outcome.APPROVE: "承認",
    Outcome.REQUEST_CHANGES: "変更を依頼",
    Outcome.HUMAN: "人に回す",
    Outcome.COMMENT: "コメントだけ",
}
SEVERITY_LABEL = {Severity.HIGH: "重", Severity.MEDIUM: "中", Severity.LOW: "軽"}


@dataclass
class Checks:
    """AI を呼ぶ前に、コードだけで分かること。"""

    trusted_author: bool
    is_dependabot: bool
    risky_files: list[str] = field(default_factory=list)
    dependabot_major: bool = False
    too_big: bool = False
    secret_hits: list[tuple[str, int]] = field(default_factory=list)


@dataclass(frozen=True)
class Result:
    """1 回のレビューで起きたこと。"""

    posted: bool
    decision: Decision | None = None
    skipped_reason: str = ""


def matches(path: str, patterns: tuple[str, ...]) -> bool:
    """パスが型のどれかに当たるか。`**/x` は根元の `x` にも当てる。"""
    for p in patterns:
        if fnmatchcase(path, p):
            return True
        if p.startswith("**/") and fnmatchcase(path, p[3:]):
            return True
    return False


def precheck(pr: PullRequest, files: list[ChangedFile], permission: str, cfg: RepoConfig) -> Checks:
    """AI を呼ぶ前の確かめ。"""
    is_dependabot = pr.author == "dependabot[bot]"
    trusted = permission in WRITE_PERMISSIONS or pr.author in cfg.trusted_bots
    checks = Checks(trusted_author=trusted, is_dependabot=is_dependabot)
    checks.risky_files = [f.path for f in files if matches(f.path, cfg.risky_paths)]
    if is_dependabot:
        m = DEPENDABOT_MAJOR_RE.search(pr.title)
        checks.dependabot_major = bool(m and m.group(1) != m.group(2))
    reviewed = [f for f in files if not matches(f.path, cfg.ignore_paths)]
    lines = sum(f.additions + f.deletions for f in reviewed)
    checks.too_big = lines > cfg.max_changed_lines or len(reviewed) > cfg.max_files
    for f in files:
        for n, text in f.added_lines.items():
            if any(p.search(text) for p in SECRET_PATTERNS):
                checks.secret_hits.append((f.path, n))
    return checks


def decide(checks: Checks, ai: AiReview | None, ci_green: bool | None = None) -> Decision:
    """判定の 9 段のはしご。上から順に見て、最初に当たった段で決める。"""
    if not checks.trusted_author:
        return Decision(
            Outcome.COMMENT, "書き込み権限のない人の PR なので、コメントだけにします", 1
        )
    if checks.risky_files:
        return Decision(Outcome.HUMAN, "人の確認が要るファイルを変えています", 2)
    if checks.dependabot_major:
        return Decision(Outcome.HUMAN, "Dependabot のメジャー更新なので、人が確かめます", 3)
    if checks.too_big:
        return Decision(Outcome.COMMENT, "差分が大きすぎるので、自動では判定しません", 4)
    if ai is None:
        return Decision(Outcome.COMMENT, "AI が答えなかったので、承認しません", 5)
    flags = {f for x in ai.findings for f in x.flags}
    if checks.secret_hits:
        flags.add(Flag.SECRET)
    if ai.injection_suspected:
        return Decision(Outcome.HUMAN, "AI への指示らしい文が PR に入っているので、人に回します", 6)
    if flags:
        names = "・".join(sorted(_flag_label(f) for f in flags))
        return Decision(Outcome.HUMAN, f"{names}に関わる変更なので、人に回します", 6)
    if any(x.severity is Severity.HIGH for x in ai.findings):
        return Decision(Outcome.REQUEST_CHANGES, "重い指摘があります", 7)
    if any(x.severity is Severity.MEDIUM for x in ai.findings):
        return Decision(Outcome.COMMENT, "直したほうがよい指摘があります", 8)
    if ci_green is False:
        return Decision(Outcome.COMMENT, "CI が通っていません", 9)
    return Decision(Outcome.APPROVE, "重い指摘も中くらいの指摘もありません", 9)


def _flag_label(flag: Flag) -> str:
    return {
        Flag.PERSONAL_DATA: "個人情報",
        Flag.DELETION: "データの削除",
        Flag.SECRET: "鍵や秘密",
        Flag.COST: "費用",
    }[flag]


def build_review(
    decision: Decision,
    checks: Checks,
    ai: AiReview | None,
    files: list[ChangedFile],
) -> tuple[str, list[dict[str, Any]]]:
    """本文と行ごとのコメントを作る。差分の外の行への指摘は本文に回す。"""
    by_path = {f.path: f for f in files}
    comments: list[dict[str, Any]] = []
    leftovers: list[Finding] = []
    for x in ai.findings if ai else ():
        f = by_path.get(x.path)
        if f is None or x.line not in f.commentable_lines:
            leftovers.append(x)
            continue
        comments.append({"path": x.path, "line": x.line, "side": "RIGHT", "body": _comment_body(x)})

    lines = [
        f"**本番ならこうする: {OUTCOME_LABEL[decision.outcome]}** ({decision.reason})",
        "",
        "> いまは試しの版なので、承認や変更の依頼は出さず、コメントだけを返しています。",
        "",
    ]
    if ai and ai.summary:
        lines += [ai.summary, ""]
    if checks.risky_files:
        shown = ", ".join(f"`{p}`" for p in checks.risky_files[:10])
        lines += [f"人の確認が要るファイル: {shown}", ""]
    if checks.secret_hits:
        shown = ", ".join(f"`{p}` {n} 行目" for p, n in checks.secret_hits[:10])
        lines += [f"鍵のように見える文字列: {shown}", ""]
    if leftovers:
        lines.append("差分の外の行への指摘:")
        lines += [
            f"- [{SEVERITY_LABEL[x.severity]}] `{x.path}` {x.line} 行目: {x.title}"
            for x in leftovers
        ]
        lines.append("")
    if ai is not None and not ai.findings:
        lines += ["指摘はありません。", ""]
    lines.append("<sub>スナんぽ レビューボット (コメントだけの版)</sub>")
    return "\n".join(lines).strip(), comments


def _comment_body(x: Finding) -> str:
    text = f"**[{SEVERITY_LABEL[x.severity]}] {x.title}**\n\n{x.body}"
    if x.suggestion:
        text += f"\n\n```suggestion\n{x.suggestion}\n```"
    return text


class Reviewer:
    """1 本の PR をレビューする。"""

    def __init__(self, gh: GitHubApi, ai: Ai) -> None:
        self.gh = gh
        self.ai = ai

    def run(self, job: Job) -> Result:
        """Job を受け取ってレビューを出す。"""
        pr = self.gh.get_pull(job.repo, job.pr_number)
        if pr.state != "open" or pr.draft:
            return Result(False, skipped_reason="閉じているか下書き")
        if job.head_sha and pr.head_sha != job.head_sha:
            return Result(False, skipped_reason="新しい push があった")

        eyes = self.gh.add_eyes(job.repo, job.pr_number)
        try:
            return self._review(pr)
        finally:
            if eyes is not None:
                self.gh.remove_reaction(job.repo, job.pr_number, eyes)

    def _review(self, pr: PullRequest) -> Result:
        cfg = RepoConfig.from_yaml(self.gh.read_file(pr.repo, REPO_CONFIG_PATH, pr.base_ref))
        system = self.gh.read_file(pr.repo, REPO_PROMPT_PATH, pr.base_ref) or DEFAULT_SYSTEM
        files = [annotate(f) for f in self.gh.list_files(pr.repo, pr.number)]
        permission = "none" if pr.author_type == "Bot" else self.gh.permission(pr.repo, pr.author)
        checks = precheck(pr, files, permission, cfg)

        ai_result: AiReview | None = None
        run_ai = (checks.trusted_author or cfg.review_outsiders) and not checks.too_big
        if run_ai:
            targets = [f for f in files if not matches(f.path, cfg.ignore_paths)]
            try:
                ai_result = self.ai.review(system, build_prompt(pr, targets))
            except AiUnavailableError as e:
                log.warning("AI unavailable for %s#%s: %s", pr.repo, pr.number, e)
        decision = decide(checks, ai_result)

        latest = self.gh.get_pull(pr.repo, pr.number)
        if latest.head_sha != pr.head_sha:
            return Result(False, decision, "読んでいるあいだに新しい push があった")
        body, comments = build_review(decision, checks, ai_result, files)
        self.gh.create_review(pr.repo, pr.number, pr.head_sha, body, comments)
        return Result(True, decision)
