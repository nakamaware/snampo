"""座標を出すログにGoogleマップのリンクが含まれることのテスト"""

import logging
from unittest.mock import MagicMock, patch

import pytest

from app.application.services.landmark_search_service import LandmarkSearchService
from app.application.services.street_view_image_fetch_service import StreetViewImageFetchService
from app.application.usecases.generate_route_usecase import GenerateRouteUseCase
from app.domain.value_objects import Coordinate, Landmark, StreetViewImage
from app.infrastructure.gateways.google_maps_gateway_impl import GoogleMapsGatewayImpl

COORDINATE = Coordinate(latitude=35.6812, longitude=139.7671)
COORDINATE_URL = "https://www.google.com/maps?q=35.681200,139.767100"
ROAD_COORDINATE = Coordinate(latitude=35.6813, longitude=139.7672)
ROAD_COORDINATE_URL = "https://www.google.com/maps?q=35.681300,139.767200"


def _find_message(caplog: pytest.LogCaptureFixture, prefix: str) -> str:
    """指定した文字列で始まるログを1件だけ取得"""
    messages = [message for message in caplog.messages if message.startswith(prefix)]
    assert len(messages) == 1
    return messages[0]


@pytest.mark.parametrize(
    ("snapped_points", "prefix", "expected_urls"),
    [
        ([], "No road found near coordinate", [COORDINATE_URL]),
        (
            [{"location": {"latitude": 35.6813, "longitude": 139.7672}}],
            "Snapped coordinate",
            [COORDINATE_URL, ROAD_COORDINATE_URL],
        ),
    ],
)
def test_道路スナップのログにリンクが含まれること(
    caplog: pytest.LogCaptureFixture,
    snapped_points: list[dict],
    prefix: str,
    expected_urls: list[str],
) -> None:
    """Roads APIの結果のログにリンクが含まれることを確認"""
    caplog.set_level(logging.INFO)
    with patch("app.infrastructure.gateways.google_maps_gateway_impl.requests.get") as mock_get:
        mock_get.return_value.json.return_value = {"snappedPoints": snapped_points}
        GoogleMapsGatewayImpl().snap_to_road(COORDINATE)

    message = _find_message(caplog, prefix)
    for url in expected_urls:
        assert f"({url})" in message


@pytest.mark.parametrize(
    ("snapped_coordinate", "prefix", "expected_urls"),
    [
        (None, "No road found near", [COORDINATE_URL]),
        (ROAD_COORDINATE, "Using nearest road", [COORDINATE_URL, ROAD_COORDINATE_URL]),
    ],
)
def test_StreetView取得のログにリンクが含まれること(
    caplog: pytest.LogCaptureFixture,
    snapped_coordinate: Coordinate | None,
    prefix: str,
    expected_urls: list[str],
) -> None:
    """Street View画像取得のログにリンクが含まれることを確認"""
    caplog.set_level(logging.INFO)
    gateway = MagicMock()
    gateway.snap_to_road.return_value = snapped_coordinate
    gateway.get_street_view_metadata.return_value = MagicMock(status="OK", location=ROAD_COORDINATE)
    gateway.get_street_view_image.return_value = b"image"

    StreetViewImageFetchService(gateway).get_image(COORDINATE)

    message = _find_message(caplog, prefix)
    for url in expected_urls:
        assert f"({url})" in message
    heading_message = _find_message(caplog, "Calculated heading")
    assert f"({ROAD_COORDINATE_URL})" in heading_message
    assert f"({COORDINATE_URL})" in heading_message


def test_ランドマーク検索のログにリンクが含まれること(caplog: pytest.LogCaptureFixture) -> None:
    """中心点と円周上の点のログにリンクが含まれることを確認"""
    caplog.set_level(logging.DEBUG)
    gateway = MagicMock()
    gateway.search_landmarks_nearby.return_value = []

    with patch(
        "app.application.services.landmark_search_service.generate_equidistant_circle_points",
        return_value=[(35.6813, 139.7672)],
    ):
        LandmarkSearchService(gateway).search_landmarks(
            COORDINATE, target_distance_m=1000, target_count=5, max_calls=8
        )

    assert f"({COORDINATE_URL})" in _find_message(caplog, "Search landmarks around center")
    assert ROAD_COORDINATE_URL in _find_message(caplog, "Search landmarks around circle points")


def test_ミッション地点のログにリンクが含まれること(caplog: pytest.LogCaptureFixture) -> None:
    """見つかったミッション地点のログにリンクが含まれることを確認"""
    caplog.set_level(logging.INFO)
    destination = Coordinate(latitude=35.6895, longitude=139.6917)
    image = StreetViewImage(
        metadata_coordinate=ROAD_COORDINATE, original_coordinate=COORDINATE, image_data=b"image"
    )
    landmark = Landmark(
        place_id="place-1",
        display_name="テスト地点",
        coordinate=COORDINATE,
        primary_type="park",
        types=["park"],
    )
    gateway = MagicMock()
    gateway.get_directions.return_value = ([COORDINATE, destination], "polyline")
    gateway.search_landmarks_nearby.return_value = [landmark]
    selector = MagicMock()
    selector.select.return_value = (landmark, image)
    street_view_service = MagicMock()
    street_view_service.get_image.return_value = StreetViewImage(
        metadata_coordinate=destination, original_coordinate=destination, image_data=b"image"
    )
    usecase = GenerateRouteUseCase(
        google_maps_gateway=gateway,
        landmark_search_service=MagicMock(),
        landmark_selector=selector,
        street_view_image_fetch_service=street_view_service,
    )

    with patch(
        "app.application.usecases.generate_route_usecase.calculate_mission_point_count",
        return_value=1,
    ):
        usecase.execute(COORDINATE, destination_coordinate=destination)

    assert f"({ROAD_COORDINATE_URL})" in _find_message(caplog, "Mission point 1 found at")
