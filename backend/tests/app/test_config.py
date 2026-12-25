"""設定管理モジュールのテスト"""

import logging
import os
import subprocess
import sys

import pytest

from app.config import resolve_log_level


@pytest.mark.parametrize(
    ("env", "expected"),
    [
        ("dev", logging.DEBUG),
        ("prod", logging.WARNING),
        # 想定外の環境名でも座標が出ない側に倒す
        ("unknown", logging.WARNING),
    ],
)
@pytest.mark.parametrize("log_level_name", [None, "", " "])
def test_上書きがない場合は環境ごとの既定値になること(
    env: str, log_level_name: str | None, expected: int
) -> None:
    """LOG_LEVELが未設定または空文字の場合に環境ごとの既定値になることを確認"""
    assert resolve_log_level(env, log_level_name) == expected


@pytest.mark.parametrize(
    ("env", "log_level_name", "expected"),
    [
        ("prod", "INFO", logging.INFO),
        ("prod", "debug", logging.DEBUG),
        ("dev", "ERROR", logging.ERROR),
        ("prod", " INFO\n", logging.INFO),
    ],
)
def test_環境変数の値でログレベルを上書きできること(
    env: str, log_level_name: str, expected: int
) -> None:
    """LOG_LEVELの指定が環境ごとの既定値より優先されることを確認"""
    assert resolve_log_level(env, log_level_name) == expected


@pytest.mark.parametrize("log_level_name", ["VERBOSE", "NOTSET", "10"])
def test_不正なログレベル名でValueErrorが発生すること(log_level_name: str) -> None:
    """不正なLOG_LEVELを指定した場合にValueErrorが発生することを確認"""
    with pytest.raises(ValueError, match="LOG_LEVEL"):
        resolve_log_level("prod", log_level_name)


@pytest.mark.parametrize(
    ("env", "log_level_name", "expected"),
    [("dev", "", "DEBUG"), ("prod", "", "WARNING"), ("prod", "INFO", "INFO")],
)
def test_起動時にルートロガーへログレベルが反映されること(
    env: str, log_level_name: str, expected: str
) -> None:
    """環境変数で決まるログレベルがアプリの起動時に設定されることを確認"""
    # NOTE: pytestがルートロガーにハンドラーを付け、basicConfigが効かないため別プロセスで確認
    code = "import logging, app.main; print(logging.getLevelName(logging.getLogger().level))"
    result = subprocess.run(  # noqa: S603
        [sys.executable, "-c", code],
        env={**os.environ, "ENV": env, "LOG_LEVEL": log_level_name, "GOOGLE_API_KEY": "dummy"},
        capture_output=True,
        text=True,
        check=True,
    )

    assert result.stdout.strip() == expected
