"""Apple Mapsを使うランドマーク検索アプリケーションサービス"""

import logging
import time
from collections.abc import Iterator
from itertools import cycle

from injector import inject

from app.application.gateway_interfaces.apple_maps_gateway import AppleMapsGateway
from app.application.gateway_interfaces.google_maps_gateway import GoogleMapsGateway
from app.application.services.landmark_search_service import LandmarkSearchService
from app.config import (
    APPLE_LANDMARK_CIRCLE_QUERIES,
    APPLE_LANDMARK_SEARCH_QUERIES,
    APPLE_LANDMARK_SEARCH_TIME_LIMIT_SECONDS,
    LANDMARK_DISTANCE_TOLERANCE_PERCENT,
    MIN_SEARCH_RADIUS_M,
)
from app.domain.exceptions import ExternalServiceError
from app.domain.services.landmark_service import (
    calculate_search_radius,
    generate_equidistant_circle_points,
)
from app.domain.value_objects import Coordinate, Landmark

logger = logging.getLogger(__name__)


class AppleLandmarkSearchService(LandmarkSearchService):
    """Apple Mapsを使うランドマーク検索サービス"""

    @inject
    def __init__(self, gateway: GoogleMapsGateway, apple_maps_gateway: AppleMapsGateway) -> None:
        """初期化

        Args:
            gateway: GoogleMapsGatewayのインスタンス
            apple_maps_gateway: AppleMapsGatewayのインスタンス
        """
        super().__init__(gateway)
        self._apple_maps_gateway = apple_maps_gateway

    def search_landmarks(
        self,
        center: Coordinate,
        target_distance_m: int,
        target_count: int,
        max_calls: int,
    ) -> list[Landmark]:
        """ランドマーク検索

        1. 検索語を順に変えて、中心地の周りの領域を検索
        2. 検索語を使い切っても足りないときだけ、円周上の点に中心をずらして検索

        どちらも、目標件数に達するか制限時間を過ぎた時点で止めます。

        Args:
            center: 中心座標
            target_distance_m: 指定距離 (メートル)。
                ±LANDMARK_DISTANCE_TOLERANCE_PERCENT%の範囲でフィルタリング
            target_count: 目標件数
            max_calls: 円周上の点での最大API呼び出し回数。
                1の呼び出し (最大で検索語の数) は含みません

        Returns:
            ランドマークのリスト (重複排除済み、距離フィルタリング適用済み)

        Raises:
            ExternalServiceError: 1件も見つからないうちにAPI呼び出しが失敗した場合
        """
        tolerance = LANDMARK_DISTANCE_TOLERANCE_PERCENT / 100.0
        min_distance = target_distance_m * (1 - tolerance)
        max_distance = target_distance_m * (1 + tolerance)

        deadline = time.monotonic() + APPLE_LANDMARK_SEARCH_TIME_LIMIT_SECONDS
        seen: dict[str, Landmark] = {}
        try:
            for landmarks in self._search_in_order(center, target_distance_m, max_calls):
                seen = self._add_landmarks(seen, landmarks, min_distance, max_distance, center)
                if len(seen) >= target_count:
                    break
                if time.monotonic() >= deadline:
                    logger.warning(
                        "Apple Mapsの検索が制限時間を過ぎたため、残りを省略: %s件", len(seen)
                    )
                    break
        except ExternalServiceError as error:
            # 上限超過や認証の失敗は次の検索でも続くため、残りの検索はしない
            if not seen:
                logger.error("Apple Mapsの検索に失敗: %s: %s", type(error).__name__, error)
                raise
            logger.warning(
                "Apple Mapsの検索が途中で失敗したため、残りを省略: %s: %s",
                type(error).__name__,
                error,
            )
        return list(seen.values())

    def _search_in_order(
        self, center: Coordinate, target_distance_m: int, max_circle_calls: int
    ) -> Iterator[list[Landmark]]:
        """検索を1回ずつ実行して結果を返す。呼び出し側が止めれば残りは実行しない"""
        tolerance = LANDMARK_DISTANCE_TOLERANCE_PERCENT / 100.0
        for query in APPLE_LANDMARK_SEARCH_QUERIES:
            yield self._apple_maps_gateway.search_landmarks_in_region(
                query, center, target_distance_m * (1 + tolerance)
            )

        search_radius = calculate_search_radius(target_distance_m, tolerance, MIN_SEARCH_RADIUS_M)
        circle_points = generate_equidistant_circle_points(center, target_distance_m, search_radius)
        for (lat, lng), query in zip(
            circle_points[:max_circle_calls], cycle(APPLE_LANDMARK_CIRCLE_QUERIES), strict=False
        ):
            yield self._apple_maps_gateway.search_landmarks_near(
                query, Coordinate(latitude=lat, longitude=lng)
            )
