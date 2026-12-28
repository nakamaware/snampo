"""ランドマーク検索に使うサービスの切り替えのテスト"""

import os
import subprocess
import sys

import pytest

from app import container
from app.application.gateway_interfaces.apple_maps_gateway import AppleMapsGateway
from app.application.services.apple_landmark_search_service import AppleLandmarkSearchService
from app.application.services.landmark_search_service import LandmarkSearchService
from app.application.usecases.generate_route_usecase import GenerateRouteUseCase


def test_googleのときは今までのサービスを使う(monkeypatch: pytest.MonkeyPatch) -> None:
    """Apple Mapsの部品が登録されないことを確認"""
    monkeypatch.setattr(container, "LANDMARK_SEARCH_PROVIDER", "google")

    injector = container.create_container()

    assert type(injector.get(LandmarkSearchService)) is LandmarkSearchService
    assert not injector.binder.has_explicit_binding_for(AppleMapsGateway)


def test_appleのときはgatewayを使い回す(monkeypatch: pytest.MonkeyPatch) -> None:
    """リクエストごとの取得でもトークンのキャッシュが残ることを確認"""
    monkeypatch.setattr(container, "LANDMARK_SEARCH_PROVIDER", "apple")

    injector = container.create_container()

    usecase = injector.get(GenerateRouteUseCase)
    assert isinstance(usecase.landmark_search_service, AppleLandmarkSearchService)
    assert injector.get(AppleMapsGateway) is injector.get(AppleMapsGateway)


def _load_config(**env: str) -> subprocess.CompletedProcess[str]:
    # 空文字を渡して、手元の.envの値が使われないようにする
    names = (
        "LANDMARK_SEARCH_PROVIDER",
        "APPLE_TEAM_ID",
        "APPLE_MAPS_KEY_ID",
        "APPLE_MAPS_PRIVATE_KEY",
    )
    code = "from app import config; print(config.LANDMARK_SEARCH_PROVIDER)"
    return subprocess.run(  # noqa: S603
        [sys.executable, "-c", code],
        env={**os.environ, **dict.fromkeys(names, ""), "GOOGLE_API_KEY": "dummy", **env},
        capture_output=True,
        text=True,
        check=False,
    )


def test_設定が無ければgoogleになる() -> None:
    """既定ではAppleの認証情報が無くても起動することを確認"""
    assert _load_config().stdout.strip() == "google"


def test_appleは認証情報が揃わなければ起動しない() -> None:
    """足りない環境変数の名前だけを示すことを確認"""
    result = _load_config(LANDMARK_SEARCH_PROVIDER="apple", APPLE_TEAM_ID="T")
    assert result.returncode != 0
    assert "APPLE_MAPS_KEY_ID, APPLE_MAPS_PRIVATE_KEY" in result.stderr

    result = _load_config(
        LANDMARK_SEARCH_PROVIDER="apple",
        APPLE_TEAM_ID="T",
        APPLE_MAPS_KEY_ID="K",
        APPLE_MAPS_PRIVATE_KEY="P",
    )
    assert result.stdout.strip() == "apple"


def test_知らない値は起動時に分かる() -> None:
    """打ち間違いがgoogleとして動かないことを確認"""
    result = _load_config(LANDMARK_SEARCH_PROVIDER="aple")
    assert result.returncode != 0
    assert "LANDMARK_SEARCH_PROVIDER" in result.stderr
