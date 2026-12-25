"""Apple Maps Gatewayのテスト"""

import traceback
from collections.abc import Iterator
from typing import Any
from unittest.mock import MagicMock, patch

import jwt
import pytest
import requests
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec

from app.domain.exceptions import (
    ExternalServiceError,
    ExternalServiceTimeoutError,
    ExternalServiceValidationError,
)
from app.domain.value_objects import Coordinate
from app.infrastructure.gateways.apple_maps_auth import AppleMapsTokenProvider
from app.infrastructure.gateways.apple_maps_gateway_impl import AppleMapsGatewayImpl

CENTER = Coordinate(latitude=35.0, longitude=139.0)
NOW = 1_800_000_000.0
_KEY = ec.generate_private_key(ec.SECP256R1())
PRIVATE_KEY = _KEY.private_bytes(
    serialization.Encoding.PEM,
    serialization.PrivateFormat.PKCS8,
    serialization.NoEncryption(),
).decode()


def _response(status: int = 200, body: Any = None, text: str = "") -> MagicMock:  # noqa: ANN401
    response = MagicMock(status_code=status, text=text)
    response.json.return_value = body
    return response


def _token(value: str = "access-1", expires_in: int = 1800) -> MagicMock:
    return _response(body={"accessToken": value, "expiresInSeconds": expires_in})


def _place(**overrides: Any) -> dict[str, Any]:  # noqa: ANN401
    return {
        "id": "I1",
        "name": "テスト公園",
        "coordinate": {"latitude": 35.01, "longitude": 139.02},
        "poiCategory": "Park",
        **overrides,
    }


@pytest.fixture
def http_get() -> Iterator[MagicMock]:
    """HTTPのGETと現在時刻を差し替える"""
    with patch("requests.get") as mock, patch("time.time", return_value=NOW):
        yield mock


@pytest.fixture
def provider() -> AppleMapsTokenProvider:
    """テスト用の鍵を使うトークンの提供元"""
    return AppleMapsTokenProvider("TEAM123456", "KEY1234567", PRIVATE_KEY)


@pytest.fixture
def gateway(provider: AppleMapsTokenProvider) -> AppleMapsGatewayImpl:
    """テスト対象のGateway"""
    return AppleMapsGatewayImpl(provider)


def _bearer(call: Any) -> str:  # noqa: ANN401
    return call.kwargs["headers"]["Authorization"].removeprefix("Bearer ")


def test_署名したJWTをアクセストークンに交換する(
    http_get: MagicMock, provider: AppleMapsTokenProvider
) -> None:
    """公式ドキュメントどおりのヘッダーとクレームで署名することを確認"""
    http_get.return_value = _token()

    assert provider.get_access_token() == "access-1"

    call = http_get.call_args
    assert call.args[0] == "https://maps-api.apple.com/v1/token"
    signed = _bearer(call)
    assert jwt.get_unverified_header(signed) == {"alg": "ES256", "kid": "KEY1234567", "typ": "JWT"}
    claims = jwt.decode(
        signed,
        _KEY.public_key(),
        algorithms=["ES256"],
        options={"verify_exp": False, "verify_iat": False},
    )
    assert claims == {
        "iss": "TEAM123456",
        "iat": int(NOW),
        "exp": int(NOW) + 600,
        "scope": "server_api",
    }


def test_トークンは期限の手前まで使い回す(
    http_get: MagicMock, provider: AppleMapsTokenProvider
) -> None:
    """期限の60秒前に取り直すことを確認"""
    http_get.side_effect = [_token("access-1"), _token("access-2")]

    assert provider.get_access_token() == "access-1"
    with patch("time.time", return_value=NOW + 1739):
        assert provider.get_access_token() == "access-1"
    with patch("time.time", return_value=NOW + 1740):
        assert provider.get_access_token() == "access-2"
    assert http_get.call_count == 2


def test_トークンの取得に失敗した直後は待たずに失敗し時間をおいて取り直す(
    http_get: MagicMock, provider: AppleMapsTokenProvider
) -> None:
    """待っていた要求が同じタイムアウトをくり返さないことを確認"""
    http_get.side_effect = [requests.exceptions.Timeout(), _token("access-1")]

    with pytest.raises(ExternalServiceTimeoutError):
        provider.get_access_token()
    with patch("time.time", return_value=NOW + 4), pytest.raises(ExternalServiceError):
        provider.get_access_token()
    assert http_get.call_count == 1

    with patch("time.time", return_value=NOW + 5):
        assert provider.get_access_token() == "access-1"


def test_取り直した後のトークンは古い拒否で捨てない(
    http_get: MagicMock, provider: AppleMapsTokenProvider
) -> None:
    """別スレッドで取り直したトークンが残ることを確認"""
    http_get.return_value = _token("access-2")
    provider.get_access_token()

    provider.invalidate("access-1")

    assert provider.get_access_token() == "access-2"
    assert http_get.call_count == 1


def test_不正な鍵の中身を例外に出さない(http_get: MagicMock) -> None:
    """署名に失敗したとき、鍵の文字列がメッセージに入らないことを確認"""
    provider = AppleMapsTokenProvider("TEAM123456", "KEY1234567", "broken-secret")

    with pytest.raises(ExternalServiceError) as error:
        provider.get_access_token()

    assert "broken-secret" not in str(error.value)
    assert error.value.__cause__ is None
    http_get.assert_not_called()


@pytest.mark.parametrize("status", [401, 429, 500])
def test_トークン交換のHTTPエラー(
    http_get: MagicMock, provider: AppleMapsTokenProvider, status: int
) -> None:
    """例外にし、時間をおけば取り直せることを確認"""
    http_get.side_effect = [_response(status), _token()]

    with pytest.raises(ExternalServiceError, match=str(status)):
        provider.get_access_token()
    with patch("time.time", return_value=NOW + 5):
        assert provider.get_access_token() == "access-1"


@pytest.mark.parametrize(
    "body", [{}, [], {"accessToken": "", "expiresInSeconds": 1}, {"accessToken": "a"}]
)
def test_トークン応答の項目が足りない(
    http_get: MagicMock,
    provider: AppleMapsTokenProvider,
    body: Any,  # noqa: ANN401
) -> None:
    """不完全な応答を例外にすることを確認"""
    http_get.return_value = _response(body=body)

    with pytest.raises(ExternalServiceValidationError):
        provider.get_access_token()


def test_領域検索はsearchRegionだけを送る(
    http_get: MagicMock, gateway: AppleMapsGatewayImpl
) -> None:
    """北緯,東経,南緯,西経の順で送り、searchLocationを付けないことを確認"""
    http_get.side_effect = [_token(), _response(body={"results": [_place()]})]

    landmarks = gateway.search_landmarks_in_region("公園", CENTER, 1110)

    call = http_get.call_args
    assert call.args[0] == "https://maps-api.apple.com/v1/search"
    assert _bearer(call) == "access-1"
    params = call.kwargs["params"]
    region = [float(value) for value in params.pop("searchRegion").split(",")]
    assert region == pytest.approx([35.01, 139.012208, 34.99, 138.987792], abs=1e-6)
    assert params == {
        "q": "公園",
        "resultTypeFilter": "Poi",
        "lang": "ja-JP",
        "limitToCountries": "JP",
    }
    assert landmarks[0].model_dump(exclude={"types"}) == {
        "place_id": "apple~I1",
        "display_name": "テスト公園",
        "coordinate": {"latitude": 35.01, "longitude": 139.02},
        "primary_type": "park",
    }


def test_地点検索はsearchLocationだけを送る(
    http_get: MagicMock, gateway: AppleMapsGatewayImpl
) -> None:
    """searchRegionを付けないことを確認"""
    http_get.side_effect = [_token(), _response(body={"results": []})]

    assert gateway.search_landmarks_near("神社", CENTER) == []

    params = http_get.call_args.kwargs["params"]
    assert params["searchLocation"] == "35.000000,139.000000"
    assert "searchRegion" not in params


def test_任意の項目が無い結果と不正な結果(
    http_get: MagicMock, gateway: AppleMapsGatewayImpl
) -> None:
    """IDが無ければ座標で代用し、名前や座標が無い結果は飛ばすことを確認"""
    without_optional = _place()
    del without_optional["id"], without_optional["poiCategory"]
    results = [
        without_optional,
        _place(id="I2", poiCategory="Unknown"),
        _place(name=""),
        _place(coordinate=None),
        "broken",
    ]
    http_get.side_effect = [_token(), _response(body={"results": results})]

    landmarks = gateway.search_landmarks_near("公園", CENTER)

    assert [(item.place_id, item.primary_type) for item in landmarks] == [
        ("apple~35.010000~139.020000", None),
        ("apple~I2", None),
    ]


def test_検索の401はトークンを取り直して1回だけ再試行する(
    http_get: MagicMock, gateway: AppleMapsGatewayImpl
) -> None:
    """再試行で新しいトークンを使うことを確認"""
    http_get.side_effect = [
        _token("access-1"),
        _response(401),
        _token("access-2"),
        _response(body={"results": [_place()]}),
    ]

    assert len(gateway.search_landmarks_near("公園", CENTER)) == 1
    assert _bearer(http_get.call_args) == "access-2"


def test_401が続けば例外にする(http_get: MagicMock, gateway: AppleMapsGatewayImpl) -> None:
    """再試行を繰り返さないことを確認"""
    http_get.side_effect = [_token("a"), _response(401), _token("b"), _response(401)]

    with pytest.raises(ExternalServiceError, match="HTTP 401"):
        gateway.search_landmarks_near("公園", CENTER)
    assert http_get.call_count == 4


@pytest.mark.parametrize("status", [400, 429, 500])
def test_401以外のHTTPエラーは再試行しない(
    http_get: MagicMock, gateway: AppleMapsGatewayImpl, status: int
) -> None:
    """本文を含めずに例外にすることを確認"""
    http_get.side_effect = [_token(), _response(status, text="35.000000,139.000000")]

    with pytest.raises(ExternalServiceError, match=f"HTTP {status}") as error:
        gateway.search_landmarks_near("公園", CENTER)
    assert "35.000000" not in str(error.value)
    assert http_get.call_count == 2


def test_通信の失敗(http_get: MagicMock, gateway: AppleMapsGatewayImpl) -> None:
    """タイムアウトと接続エラーをドメイン例外に変換することを確認"""
    http_get.side_effect = [
        _token(),
        requests.exceptions.Timeout(),
        requests.exceptions.ConnectionError(),
    ]

    with pytest.raises(ExternalServiceTimeoutError):
        gateway.search_landmarks_near("公園", CENTER)
    with pytest.raises(ExternalServiceError):
        gateway.search_landmarks_near("公園", CENTER)


@pytest.mark.parametrize(
    "error_type", [requests.exceptions.ConnectTimeout, requests.exceptions.ConnectionError]
)
def test_通信の失敗に座標を残さない(
    http_get: MagicMock, gateway: AppleMapsGatewayImpl, error_type: type[Exception]
) -> None:
    """URLに入る座標が、トレースバックにも出ないことを確認"""
    http_get.side_effect = [_token(), error_type("/v1/search?searchLocation=35.000000,139.000000")]

    with pytest.raises(ExternalServiceError) as error:
        gateway.search_landmarks_near("公園", CENTER)

    assert "35.000000" not in "".join(traceback.format_exception(error.value))


@pytest.mark.parametrize("body", [{}, [], {"results": None}])
def test_検索応答の形が違う(
    http_get: MagicMock,
    gateway: AppleMapsGatewayImpl,
    body: Any,  # noqa: ANN401
) -> None:
    """結果なしと取り違えず、例外にすることを確認"""
    http_get.side_effect = [_token(), _response(body=body)]

    with pytest.raises(ExternalServiceValidationError):
        gateway.search_landmarks_near("公園", CENTER)


def test_1回の要求は5秒で打ち切る(http_get: MagicMock, gateway: AppleMapsGatewayImpl) -> None:
    """アプリが待つ30秒に収まるよう、トークンと検索のどちらも共通の15秒より短く待つことを確認"""
    http_get.side_effect = [_token(), _response(body={"results": []})]

    gateway.search_landmarks_near("公園", CENTER)

    assert [call.kwargs["timeout"] for call in http_get.call_args_list] == [5, 5]
