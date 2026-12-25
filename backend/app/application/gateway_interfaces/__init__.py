"""ポート定義

外部サービスへのインターフェースを定義します。
"""

from app.application.gateway_interfaces.apple_maps_gateway import AppleMapsGateway
from app.application.gateway_interfaces.google_maps_gateway import (
    GoogleMapsGateway,
    StreetViewMetadata,
)

__all__ = ["AppleMapsGateway", "GoogleMapsGateway", "StreetViewMetadata"]
