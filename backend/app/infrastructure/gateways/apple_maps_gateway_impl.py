"""Apple Maps Gateway実装

Apple Maps Server APIへのアクセスを実装するGatewayです。
"""

import logging
import math
from typing import Any

import requests

from app.application.gateway_interfaces.apple_maps_gateway import (
    APPLE_PLACE_ID_PREFIX,
    AppleMapsGateway,
)
from app.config import APPLE_MAPS_REQUEST_TIMEOUT_SECONDS
from app.domain.exceptions import (
    ExternalServiceError,
    ExternalServiceTimeoutError,
    ExternalServiceValidationError,
)
from app.domain.value_objects import Coordinate, Landmark
from app.infrastructure.gateways.apple_maps_auth import (
    APPLE_MAPS_BASE_URL,
    APPLE_MAPS_SERVICE_NAME,
    AppleMapsTokenProvider,
)

logger = logging.getLogger(__name__)

_METERS_PER_DEGREE_LAT = 111_000.0

# AppleのPoiCategoryを、画面のジャンル名の表にあるキーへ変換する
_POI_CATEGORY_TO_TYPE = {
    "AmusementPark": "amusement_park",
    "Aquarium": "aquarium",
    "Bakery": "bakery",
    "Beach": "beach",
    "Brewery": "brewery",
    "Cafe": "cafe",
    "Campground": "campground",
    "Castle": "castle",
    "FoodMarket": "market",
    "Golf": "golf_course",
    "Hiking": "hiking_area",
    "Hotel": "hotel",
    "Landmark": "landmark",
    "Library": "library",
    "Marina": "marina",
    "MiniGolf": "miniature_golf_course",
    "MovieTheater": "movie_theater",
    "Museum": "museum",
    "MusicVenue": "concert_hall",
    "NationalMonument": "monument",
    "NationalPark": "national_park",
    "Nightlife": "night_club",
    "Park": "park",
    "Planetarium": "planetarium",
    "Playground": "playground",
    "ReligiousSite": "place_of_worship",
    "Restaurant": "restaurant",
    "School": "school",
    "SkatePark": "skateboard_park",
    "Spa": "spa",
    "Stadium": "stadium",
    "Store": "store",
    "Theater": "performing_arts_theater",
    "University": "university",
    "Winery": "winery",
    "Zoo": "zoo",
}


class AppleMapsGatewayImpl(AppleMapsGateway):
    """Apple Maps Server APIへのアクセスを実装するGateway"""

    def __init__(self, token_provider: AppleMapsTokenProvider) -> None:
        """初期化

        Args:
            token_provider: アクセストークンの提供元
        """
        self._token_provider = token_provider

    def search_landmarks_in_region(
        self, query: str, center: Coordinate, radius_m: float
    ) -> list[Landmark]:
        """中心と半径を囲む領域を指定してランドマークを検索"""
        return self._search(query, {"searchRegion": _to_search_region(center, radius_m)})

    def search_landmarks_near(self, query: str, location: Coordinate) -> list[Landmark]:
        """地点を指定してランドマークを検索"""
        lat, lng = location.to_float_tuple()
        return self._search(query, {"searchLocation": f"{lat:.6f},{lng:.6f}"})

    def _search(self, query: str, area: dict[str, str]) -> list[Landmark]:
        params = {
            "q": query,
            "resultTypeFilter": "Poi",
            "lang": "ja-JP",
            "limitToCountries": "JP",
            **area,
        }
        access_token = self._token_provider.get_access_token()
        response = self._get_search(params, access_token)
        if response.status_code == requests.codes.unauthorized:
            # 期限より前に無効になったトークンを、1回だけ取り直す
            self._token_provider.invalidate(access_token)
            response = self._get_search(params, self._token_provider.get_access_token())

        if response.status_code != requests.codes.ok:
            # 例外の文はログに残り、本文は送った座標を含みうるので、入れない
            raise ExternalServiceError(
                f"Failed to search Apple Maps: HTTP {response.status_code}",
                service_name=APPLE_MAPS_SERVICE_NAME,
            )
        try:
            results = response.json()["results"]
        except (ValueError, KeyError, TypeError) as error:
            raise ExternalServiceValidationError(
                "Invalid Apple Maps search response",
                service_name=APPLE_MAPS_SERVICE_NAME,
            ) from error
        if not isinstance(results, list):
            raise ExternalServiceValidationError(
                "Invalid Apple Maps search response",
                service_name=APPLE_MAPS_SERVICE_NAME,
            )
        return [landmark for item in results if (landmark := _to_landmark(item)) is not None]

    def _get_search(self, params: dict[str, str], access_token: str) -> requests.Response:
        try:
            return requests.get(
                f"{APPLE_MAPS_BASE_URL}/search",
                headers={"Authorization": f"Bearer {access_token}"},
                params=params,
                timeout=APPLE_MAPS_REQUEST_TIMEOUT_SECONDS,
            )
        except requests.exceptions.Timeout:
            # 元の例外は座標の入ったURLを含むため、連鎖させない
            raise ExternalServiceTimeoutError(
                "Request timeout: Failed to search Apple Maps",
                service_name=APPLE_MAPS_SERVICE_NAME,
            ) from None
        except requests.exceptions.RequestException as error:
            raise ExternalServiceError(
                f"Failed to search Apple Maps: {type(error).__name__}",
                service_name=APPLE_MAPS_SERVICE_NAME,
            ) from None


def _to_search_region(center: Coordinate, radius_m: float) -> str:
    """中心と半径を囲む領域を「北緯,東経,南緯,西経」の形にする"""
    lat, lng = center.to_float_tuple()
    delta_lat = radius_m / _METERS_PER_DEGREE_LAT
    delta_lng = delta_lat / max(math.cos(math.radians(lat)), 0.01)
    north, south = min(lat + delta_lat, 90.0), max(lat - delta_lat, -90.0)
    east, west = min(lng + delta_lng, 180.0), max(lng - delta_lng, -180.0)
    return f"{north:.6f},{east:.6f},{south:.6f},{west:.6f}"


def _to_landmark(item: Any) -> Landmark | None:  # noqa: ANN401
    """検索結果の1件をランドマークに変換する。必要な項目が無ければNoneを返す"""
    try:
        coordinate = Coordinate(
            latitude=item["coordinate"]["latitude"], longitude=item["coordinate"]["longitude"]
        )
        lat, lng = coordinate.to_float_tuple()
        # idは公式ドキュメントで任意の項目なので、無ければ座標で代用する
        apple_id = item.get("id") or f"{lat:.6f}~{lng:.6f}"
        return Landmark(
            place_id=f"{APPLE_PLACE_ID_PREFIX}{apple_id}",
            display_name=item["name"],
            coordinate=coordinate,
            primary_type=_POI_CATEGORY_TO_TYPE.get(item.get("poiCategory")),
        )
    except (AttributeError, KeyError, TypeError, ValueError):
        logger.warning("Skip invalid Apple Maps search result")
        return None
