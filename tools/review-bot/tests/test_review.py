from conftest import PATCH, FakeAi, FakeGitHub, make_pr

from review_bot.config import REPO_CONFIG_PATH
from review_bot.gemini import parse_review
from review_bot.models import AiReview, ChangedFile, Finding, Flag, Job, JobKind, Outcome, Severity
from review_bot.review import Reviewer

JOB = Job(JobKind.REVIEW, "nakamaware/snampo", 7, "sha1")


def finding(sev=Severity.MEDIUM, line=2, path="backend/app/main.py", flags=()):
    return Finding(path=path, line=line, severity=sev, title="t", body="b", flags=flags)


def test_comment_only_and_eyes(gh: FakeGitHub):
    res = Reviewer(gh, FakeAi()).run(JOB)
    assert res.posted
    assert res.decision is not None
    assert res.decision.outcome is Outcome.APPROVE
    assert "本番ならこうする: 承認" in gh.reviews[0]["body"]
    assert gh.reactions == [("add", 99), ("remove", 99)]


def test_inline_and_leftover(gh: FakeGitHub):
    ai = FakeAi(AiReview("s", (finding(line=3), finding(line=40))))
    Reviewer(gh, ai).run(JOB)
    review = gh.reviews[0]
    assert [c["line"] for c in review["comments"]] == [3]
    assert review["comments"][0]["side"] == "RIGHT"
    assert "40 行目" in review["body"]


def test_ladder_high_finding_requests_changes(gh: FakeGitHub):
    res = Reviewer(gh, FakeAi(AiReview("s", (finding(Severity.HIGH),)))).run(JOB)
    assert res.decision.outcome is Outcome.REQUEST_CHANGES


def test_flag_goes_to_human(gh: FakeGitHub):
    ai = FakeAi(AiReview("s", (finding(Severity.LOW, flags=(Flag.PERSONAL_DATA,)),)))
    res = Reviewer(gh, ai).run(JOB)
    assert res.decision.outcome is Outcome.HUMAN


def test_injection_goes_to_human(gh: FakeGitHub):
    res = Reviewer(gh, FakeAi(AiReview("s", (), injection_suspected=True))).run(JOB)
    assert res.decision.outcome is Outcome.HUMAN


def test_risky_path_goes_to_human():
    gh = FakeGitHub(files=[ChangedFile(".github/workflows/x.yml", "modified", PATCH, 2, 1)])
    res = Reviewer(gh, FakeAi()).run(JOB)
    assert res.decision.outcome is Outcome.HUMAN
    assert res.decision.step == 2


def test_repo_config_from_base_branch():
    gh = FakeGitHub()
    gh.repo_files[REPO_CONFIG_PATH] = "risky_paths:\n  - backend/**\n"
    res = Reviewer(gh, FakeAi()).run(JOB)
    assert res.decision.outcome is Outcome.HUMAN


def test_outsider_is_comment_only_without_ai():
    gh = FakeGitHub()
    gh.perm = "read"
    ai = FakeAi()
    res = Reviewer(gh, ai).run(JOB)
    assert res.decision.outcome is Outcome.COMMENT
    assert ai.prompts == []


def test_dependabot_minor_is_trusted_and_major_goes_to_human():
    pr = make_pr(author="dependabot[bot]", author_type="Bot", title="Bump x from 1.2.0 to 1.3.0")
    res = Reviewer(FakeGitHub(pr=pr), FakeAi()).run(JOB)
    assert res.decision.outcome is Outcome.APPROVE
    pr = make_pr(author="dependabot[bot]", author_type="Bot", title="Bump x from 1.2.0 to 2.0.0")
    res = Reviewer(FakeGitHub(pr=pr), FakeAi()).run(JOB)
    assert res.decision.outcome is Outcome.HUMAN
    assert res.decision.step == 3


def test_ai_failure_never_approves(gh: FakeGitHub):
    res = Reviewer(gh, FakeAi(fail=True)).run(JOB)
    assert res.posted
    assert res.decision.outcome is Outcome.COMMENT
    assert res.decision.step == 5


def test_secret_in_added_line_goes_to_human():
    patch = "@@ -0,0 +1 @@\n+KEY = 'AKIAABCDEFGHIJKLMNOP'\n"
    gh = FakeGitHub(files=[ChangedFile("backend/app/k.py", "added", patch, 1, 0)])
    res = Reviewer(gh, FakeAi()).run(JOB)
    assert res.decision.outcome is Outcome.HUMAN
    assert "鍵のように見える" in gh.reviews[0]["body"]


def test_too_big_skips_ai():
    gh = FakeGitHub(files=[ChangedFile("backend/a.py", "modified", PATCH, 1000, 900)])
    ai = FakeAi()
    res = Reviewer(gh, ai).run(JOB)
    assert res.decision.step == 4
    assert ai.prompts == []


def test_stale_job_is_skipped(gh: FakeGitHub):
    res = Reviewer(gh, FakeAi()).run(Job(JobKind.REVIEW, "nakamaware/snampo", 7, "old"))
    assert not res.posted
    assert gh.reviews == []


def test_push_during_review_is_not_posted(gh: FakeGitHub):
    gh.prs_after = [make_pr(), make_pr(head_sha="sha2")]
    res = Reviewer(gh, FakeAi()).run(JOB)
    assert not res.posted
    assert gh.reviews == []
    assert gh.reactions[-1] == ("remove", 99)


def test_parse_review_rejects_bad_json():
    import pytest

    from review_bot.ports import AiUnavailableError

    for bad in ["not json", "[]", '{"findings": [{"path": "a"}]}', '{"findings": "x"}']:
        with pytest.raises(AiUnavailableError):
            parse_review(bad)
    ok = parse_review(
        '{"summary": "s", "findings": [{"path": "a", "line": 1, '
        '"severity": "low", "title": "t", "body": "b", "flags": ["cost"]}]}'
    )
    assert ok.findings[0].flags == (Flag.COST,)
