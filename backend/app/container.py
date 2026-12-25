"""DIコンテナ設定

依存性注入の設定を行います。
Infrastructure層の実装への依存は、この設定モジュールに集約されます。
"""

from injector import Injector

from app.application.gateway_interfaces.apple_maps_gateway import AppleMapsGateway
from app.application.gateway_interfaces.google_maps_gateway import GoogleMapsGateway
from app.application.services.apple_landmark_search_service import AppleLandmarkSearchService
from app.application.services.landmark_search_service import LandmarkSearchService
from app.config import (
    APPLE_MAPS_KEY_ID,
    APPLE_MAPS_PRIVATE_KEY,
    APPLE_TEAM_ID,
    LANDMARK_SEARCH_PROVIDER,
)
from app.infrastructure.gateways.apple_maps_auth import AppleMapsTokenProvider
from app.infrastructure.gateways.apple_maps_gateway_impl import AppleMapsGatewayImpl
from app.infrastructure.gateways.google_maps_gateway_impl import GoogleMapsGatewayImpl


def create_container() -> Injector:
    """DIコンテナを作成

    Returns:
        Injector: 設定済みのDIコンテナ
    """
    injector = Injector()
    injector.binder.bind(GoogleMapsGateway, to=GoogleMapsGatewayImpl)
    if LANDMARK_SEARCH_PROVIDER == "apple":
        # クラスで束縛するとリクエストごとに作り直され、トークンのキャッシュが効かない
        apple_maps_gateway = AppleMapsGatewayImpl(
            AppleMapsTokenProvider(APPLE_TEAM_ID, APPLE_MAPS_KEY_ID, APPLE_MAPS_PRIVATE_KEY)
        )
        injector.binder.bind(AppleMapsGateway, to=apple_maps_gateway)
        injector.binder.bind(LandmarkSearchService, to=AppleLandmarkSearchService)
    return injector


# シングルトンインスタンス
_container: Injector | None = None


def get_container() -> Injector:
    """DIコンテナのシングルトンインスタンスを取得

    Returns:
        Injector: DIコンテナインスタンス
    """
    global _container
    if _container is None:
        _container = create_container()
    return _container
