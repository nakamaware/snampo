"""Apple Maps Server APIの認証

秘密鍵で署名したJWTをアクセストークンに交換し、期限までキャッシュします。
"""

import time
from threading import Lock

import jwt
import requests

from app.config import APPLE_MAPS_REQUEST_TIMEOUT_SECONDS
from app.domain.exceptions import (
    ExternalServiceError,
    ExternalServiceTimeoutError,
    ExternalServiceValidationError,
)

APPLE_MAPS_BASE_URL = "https://maps-api.apple.com/v1"
APPLE_MAPS_SERVICE_NAME = "Apple Maps Server API"

_AUTH_TOKEN_TTL_SECONDS = 600
_EXPIRY_MARGIN_SECONDS = 60
_FAILURE_COOLDOWN_SECONDS = 5


class AppleMapsTokenProvider:
    """アクセストークンの取得とキャッシュ"""

    def __init__(self, team_id: str, key_id: str, private_key: str) -> None:
        """初期化

        Args:
            team_id: Apple DeveloperのTeam ID
            key_id: Maps用の秘密鍵のKey ID
            private_key: 秘密鍵 (.p8) の中身
        """
        self._team_id = team_id
        self._key_id = key_id
        self._private_key = private_key
        self._lock = Lock()
        self._access_token: str | None = None
        self._expires_at = 0.0
        self._failed_at: float | None = None

    def get_access_token(self) -> str:
        """有効なアクセストークンを返す

        Returns:
            str: アクセストークン

        Raises:
            ExternalServiceError: 署名またはトークンの交換に失敗した場合 (直後の呼び出しを含む)
        """
        with self._lock:
            now = time.time()
            if self._access_token is None or now >= self._expires_at - _EXPIRY_MARGIN_SECONDS:
                # ロックを待っていた要求が、同じ失敗を1つずつ待ち直さないようにする
                if (
                    self._failed_at is not None
                    and 0 <= now - self._failed_at < _FAILURE_COOLDOWN_SECONDS
                ):
                    raise ExternalServiceError(
                        "Apple Maps access token is unavailable: the last request just failed",
                        service_name=APPLE_MAPS_SERVICE_NAME,
                    )
                try:
                    self._access_token, expires_in = self._exchange_token(now)
                except ExternalServiceError:
                    self._failed_at = time.time()
                    raise
                self._failed_at = None
                self._expires_at = now + expires_in
            return self._access_token

    def invalidate(self, access_token: str) -> None:
        """拒否されたアクセストークンをキャッシュから捨てる

        Args:
            access_token: 拒否されたアクセストークン
        """
        with self._lock:
            # 別のスレッドが先に取り直していれば、新しいトークンは捨てない
            if self._access_token == access_token:
                self._access_token = None

    def _create_auth_token(self, now: float) -> str:
        issued_at = int(now)
        payload = {
            "iss": self._team_id,
            "iat": issued_at,
            "exp": issued_at + _AUTH_TOKEN_TTL_SECONDS,
            "scope": "server_api",
        }
        try:
            return jwt.encode(
                payload, self._private_key, algorithm="ES256", headers={"kid": self._key_id}
            )
        except (ValueError, TypeError, jwt.PyJWTError):
            # 元の例外に鍵の一部が入りうるため、連鎖させない
            raise ExternalServiceError(
                "Failed to sign Apple Maps auth token: invalid APPLE_MAPS_PRIVATE_KEY",
                service_name=APPLE_MAPS_SERVICE_NAME,
            ) from None

    def _exchange_token(self, now: float) -> tuple[str, float]:
        auth_token = self._create_auth_token(now)
        try:
            response = requests.get(
                f"{APPLE_MAPS_BASE_URL}/token",
                headers={"Authorization": f"Bearer {auth_token}"},
                timeout=APPLE_MAPS_REQUEST_TIMEOUT_SECONDS,
            )
        except requests.exceptions.Timeout as error:
            raise ExternalServiceTimeoutError(
                "Request timeout: Failed to get Apple Maps access token",
                service_name=APPLE_MAPS_SERVICE_NAME,
            ) from error
        except requests.exceptions.RequestException as error:
            raise ExternalServiceError(
                f"Failed to get Apple Maps access token: {error}",
                service_name=APPLE_MAPS_SERVICE_NAME,
            ) from error

        if response.status_code != requests.codes.ok:
            raise ExternalServiceError(
                f"Failed to get Apple Maps access token: HTTP {response.status_code}",
                service_name=APPLE_MAPS_SERVICE_NAME,
            )
        try:
            data = response.json()
            access_token = data["accessToken"]
            expires_in = float(data["expiresInSeconds"])
        except (ValueError, KeyError, TypeError):
            access_token, expires_in = None, 0.0
        if not isinstance(access_token, str) or not access_token:
            raise ExternalServiceValidationError(
                "Invalid Apple Maps token response",
                service_name=APPLE_MAPS_SERVICE_NAME,
            )
        return access_token, expires_in
