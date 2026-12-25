"""Apple Mapsを使うランドマーク検索サービスのテスト"""

from unittest.mock import MagicMock

import pytest
from geopy.distance import distance

from app.application.gateway_interfaces.apple_maps_gateway import AppleMapsGateway
from app.application.gateway_interfaces.google_maps_gateway import GoogleMapsGateway
from app.application.services.apple_landmark_search_service import AppleLandmarkSearchService
from app.config import APPLE_LANDMARK_CIRCLE_QUERIES, APPLE_LANDMARK_SEARCH_QUERIES
from app.domain.exceptions import ExternalServiceError
from app.domain.services.coordinate_service import calculate_distance
from app.domain.value_objects import Coordinate, Landmark

CENTER = Coordinate(latitude=35.0, longitude=139.0)
TARGET_DISTANCE_M = 1000


def _landmark(place_id: str, distance_m: float = TARGET_DISTANCE_M) -> Landmark:
    point = distance(meters=distance_m).destination((35.0, 139.0), bearing=90)
    return Landmark(
        place_id=place_id,
        display_name=place_id,
        coordinate=Coordinate(latitude=point.latitude, longitude=point.longitude),
    )


@pytest.fixture
def apple() -> MagicMock:
    """何も見つからないApple Maps Gateway"""
    mock = MagicMock(spec=AppleMapsGateway)
    mock.search_landmarks_in_region.return_value = []
    mock.search_landmarks_near.return_value = []
    return mock


def _search(apple: MagicMock, max_calls: int = 8) -> list[str]:
    google = MagicMock(spec=GoogleMapsGateway)
    landmarks = AppleLandmarkSearchService(google, apple).search_landmarks(
        CENTER, TARGET_DISTANCE_M, target_count=5, max_calls=max_calls
    )
    assert google.mock_calls == []
    return [landmark.place_id for landmark in landmarks]


def test_検索語は17語で重複しない() -> None:
    """案7の語の数を確認"""
    assert len(set(APPLE_LANDMARK_SEARCH_QUERIES)) == len(APPLE_LANDMARK_SEARCH_QUERIES) == 17


def test_5件集まったら残りの語を検索しない(apple: MagicMock) -> None:
    """重複を除いて数え、円周の検索にも進まないことを確認"""
    apple.search_landmarks_in_region.side_effect = [
        [_landmark("a"), _landmark("b")],
        [_landmark("b"), _landmark("c")],
        [_landmark("d"), _landmark("e")],
    ]

    assert _search(apple) == ["a", "b", "c", "d", "e"]

    calls = apple.search_landmarks_in_region.call_args_list
    assert [call.args[0] for call in calls] == list(APPLE_LANDMARK_SEARCH_QUERIES[:3])
    assert calls[0].args[1] == CENTER
    assert calls[0].args[2] == pytest.approx(1150)
    apple.search_landmarks_near.assert_not_called()


def test_距離の範囲外を除く(apple: MagicMock) -> None:
    """指定距離の±15%だけを残すことを確認"""
    apple.search_landmarks_in_region.side_effect = [
        [
            _landmark("near", 845),
            _landmark("min", 855),
            _landmark("max", 1145),
            _landmark("far", 1155),
        ],
        *[[]] * 16,
    ]

    assert _search(apple) == ["min", "max"]


def test_17語で足りないときだけ円周上の点で検索する(apple: MagicMock) -> None:
    """円周の検索も5件で止め、点と語を順に変えることを確認"""
    apple.search_landmarks_in_region.side_effect = [
        [_landmark(place_id) for place_id in "abc"],
        *[[]] * 16,
    ]
    apple.search_landmarks_near.side_effect = [[_landmark("c")], [_landmark("d")], [_landmark("e")]]

    assert _search(apple) == ["a", "b", "c", "d", "e"]

    assert apple.search_landmarks_in_region.call_count == 17
    calls = apple.search_landmarks_near.call_args_list
    assert [call.args[0] for call in calls] == list(APPLE_LANDMARK_CIRCLE_QUERIES[:3])
    points = [call.args[1] for call in calls]
    assert len(set(points)) == 3
    for point in points:
        assert calculate_distance(CENTER, point) == pytest.approx(TARGET_DISTANCE_M, rel=0.01)


def test_円周の検索は上限の回数で止める(apple: MagicMock) -> None:
    """何も見つからないとき、合計25回で終わることを確認"""
    assert _search(apple, max_calls=8) == []

    assert apple.search_landmarks_in_region.call_count == 17
    queries = [call.args[0] for call in apple.search_landmarks_near.call_args_list]
    assert queries == [*APPLE_LANDMARK_CIRCLE_QUERIES, *APPLE_LANDMARK_CIRCLE_QUERIES[:2]]


def test_制限時間を過ぎたら見つかった分を返す(
    apple: MagicMock, monkeypatch: pytest.MonkeyPatch, caplog: pytest.LogCaptureFixture
) -> None:
    """1回4秒かかる検索は、10秒を過ぎた3回目で止めることを確認"""
    now = 0.0

    def search(query: str, *_: object) -> list[Landmark]:
        nonlocal now
        now += 4
        return [_landmark(query)]

    monkeypatch.setattr(
        "app.application.services.apple_landmark_search_service.time.monotonic", lambda: now
    )
    apple.search_landmarks_in_region.side_effect = search

    assert _search(apple) == list(APPLE_LANDMARK_SEARCH_QUERIES[:3])
    apple.search_landmarks_near.assert_not_called()
    assert "制限時間" in caplog.text


def test_途中で失敗したら見つかった分を返す(
    apple: MagicMock, caplog: pytest.LogCaptureFixture
) -> None:
    """失敗した後は検索を続けず、原因をトレースバックなしで残すことを確認"""
    apple.search_landmarks_in_region.side_effect = [
        [_landmark("a")],
        ExternalServiceError("HTTP 429"),
    ]

    assert _search(apple) == ["a"]
    assert apple.search_landmarks_in_region.call_count == 2
    apple.search_landmarks_near.assert_not_called()
    assert "ExternalServiceError: HTTP 429" in caplog.text
    assert "Traceback" not in caplog.text


def test_1件も無いまま失敗したら例外にする(
    apple: MagicMock, caplog: pytest.LogCaptureFixture
) -> None:
    """上限超過を「見つからない」と取り違えず、原因を残すことを確認"""
    apple.search_landmarks_in_region.side_effect = ExternalServiceError("HTTP 429")

    with pytest.raises(ExternalServiceError, match="429"):
        _search(apple)
    assert apple.search_landmarks_in_region.call_count == 1
    assert "ExternalServiceError: HTTP 429" in caplog.text
