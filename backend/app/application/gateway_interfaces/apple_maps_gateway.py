"""Apple Maps Gatewayポート定義

Apple Maps Server APIへのアクセスを抽象化するポートです。
"""

from abc import ABC, abstractmethod

from app.domain.value_objects import Coordinate, Landmark

# Firestoreのルールが、写真の置き場所の `:` と `,` を `~` に置き換えて照合するため、`:` は使わない
APPLE_PLACE_ID_PREFIX = "apple~"


def is_apple_place_id(place_id: str) -> bool:
    """Apple Maps由来のPlace IDかどうかを返す"""
    return place_id.startswith(APPLE_PLACE_ID_PREFIX)


class AppleMapsGateway(ABC):
    """Apple Maps Server APIへのアクセスを提供するポート

    領域と地点を同時に指定するとAPIが400を返すため、メソッドを分けています。
    """

    @abstractmethod
    def search_landmarks_in_region(
        self, query: str, center: Coordinate, radius_m: float
    ) -> list[Landmark]:
        """中心と半径を囲む領域を指定してランドマークを検索

        領域はAPIにとって目安なので、範囲外の結果も含まれます。

        Args:
            query: 検索語
            center: 領域の中心座標
            radius_m: 領域に含める半径 (メートル)

        Returns:
            list[Landmark]: ランドマークのリスト

        Raises:
            ExternalServiceError: API呼び出しエラーが発生した場合
        """
        ...

    @abstractmethod
    def search_landmarks_near(self, query: str, location: Coordinate) -> list[Landmark]:
        """地点を指定してランドマークを検索

        地点はAPIにとって目安なので、離れた結果も含まれます。

        Args:
            query: 検索語
            location: 検索の中心座標

        Returns:
            list[Landmark]: ランドマークのリスト

        Raises:
            ExternalServiceError: API呼び出しエラーが発生した場合
        """
        ...
