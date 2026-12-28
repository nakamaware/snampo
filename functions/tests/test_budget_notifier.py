"""予算の通知のテスト

配備する zip に入らないよう、関数のフォルダの外に置いている。リポジトリの直下で実行する:

    uv run --no-project --with-requirements functions/budget-notifier/requirements.txt \\
      --with pytest pytest functions/tests
"""

import base64
import importlib.util
import json
import sys
import traceback
from pathlib import Path
from types import SimpleNamespace

import pytest
import requests

MAIN = Path(__file__).parents[1] / "budget-notifier" / "main.py"
WEBHOOK_PART = "dummy-webhook-token"


@pytest.fixture
def notifier(monkeypatch):
    # __pycache__ が配備する zip に入らないようにする
    monkeypatch.setattr(sys, "dont_write_bytecode", True)
    monkeypatch.setenv("WEBHOOK_URL", f"https://discord.invalid/api/webhooks/1/{WEBHOOK_PART}")
    monkeypatch.setenv("PROJECT_NAME", "snampo-test")
    spec = importlib.util.spec_from_file_location("budget_notifier", MAIN)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _event(**data):
    encoded = base64.b64encode(json.dumps(data).encode())
    return SimpleNamespace(data={"message": {"data": encoded}})


def _respond(monkeypatch, status, body):
    """requests の本物の応答を返す。送った内容を入れるリストを返す"""
    sent = []

    def send(self, request, **kwargs):
        sent.append(json.loads(request.body))
        response = requests.Response()
        response.status_code = status
        response.url = request.url
        response._content = body.encode()
        return response

    monkeypatch.setattr(requests.adapters.HTTPAdapter, "send", send)
    return sent


def _failure_log(notifier, capsys):
    """通知に失敗したときに、ログに残る文字をすべて返す"""
    with pytest.raises(Exception) as error:
        notifier.notify_discord(_event(alertThresholdExceeded=0.5))
    captured = capsys.readouterr()
    return "".join(traceback.format_exception(error.value)) + captured.out + captured.err


@pytest.mark.parametrize(
    "error", [requests.exceptions.ConnectionError, requests.exceptions.Timeout]
)
def test_通信に失敗したら種類だけを残し送り先を残さない(notifier, monkeypatch, capsys, error):
    def send(self, request, **kwargs):
        raise error(f"Max retries exceeded with url: {request.url}")

    monkeypatch.setattr(requests.adapters.HTTPAdapter, "send", send)

    log = _failure_log(notifier, capsys)

    assert error.__name__ in log
    assert WEBHOOK_PART not in log


def test_送り先の形が壊れていても送り先を残さない(notifier, monkeypatch, capsys):
    monkeypatch.setattr(notifier, "WEBHOOK_URL", WEBHOOK_PART)

    log = _failure_log(notifier, capsys)

    assert "MissingSchema" in log
    assert WEBHOOK_PART not in log


def test_Discordが断ったら理由を残し送り先を残さない(notifier, monkeypatch, capsys):
    _respond(monkeypatch, 404, '{"message": "Unknown Webhook", "code": 10015}')

    log = _failure_log(notifier, capsys)

    assert "HTTP 404 (code=10015, message=Unknown Webhook)" in log
    assert WEBHOOK_PART not in log


@pytest.mark.parametrize(
    "body", [f"<html>/api/webhooks/1/{WEBHOOK_PART}</html>", f'["{WEBHOOK_PART}"]', ""]
)
def test_決まった形でない応答は状態コードだけを残す(notifier, monkeypatch, capsys, body):
    _respond(monkeypatch, 502, body)

    log = _failure_log(notifier, capsys)

    assert "HTTP 502" in log
    assert WEBHOOK_PART not in log


@pytest.mark.parametrize(
    ("threshold", "title"),
    [
        (0.5, "snampo-test の予算の 50% に達しました"),
        (1.0, "snampo-test の予算を使い切りました"),
    ],
)
def test_予算の割合に応じた題名で知らせる(notifier, monkeypatch, threshold, title):
    sent = _respond(monkeypatch, 204, "")

    notifier.notify_discord(_event(alertThresholdExceeded=threshold))

    assert [message["embeds"][0]["title"] for message in sent] == [title]


def test_割合を超えていない定期の通知は送らない(notifier, monkeypatch):
    sent = _respond(monkeypatch, 204, "")

    notifier.notify_discord(_event(costAmount=1))

    assert sent == []
