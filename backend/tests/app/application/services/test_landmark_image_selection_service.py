"""画像付きランドマーク選択サービスのテスト"""

import logging
from unittest.mock import MagicMock

import pytest

from app.application.services.landmark_image_selection_service import (
    LandmarkImageSelectionService,
)
from app.application.services.street_view_image_fetch_service import StreetViewImageFetchService
from app.domain.exceptions import ExternalServiceValidationError
from app.domain.value_objects import Coordinate, Landmark


def test_画像を取れない候補の場所を警告のログに出さない(caplog: pytest.LogCaptureFixture) -> None:
    """IDの代わりに座標が入る候補でも、警告以上のログに座標が残らないことを確認"""
    street_view = MagicMock(spec=StreetViewImageFetchService)
    street_view.get_image.side_effect = ExternalServiceValidationError(
        "画像なし", service_name="Street View API"
    )
    candidate = Landmark(
        place_id="apple~35.123456~139.654321",
        display_name="テスト公園",
        coordinate=Coordinate(latitude=35.123456, longitude=139.654321),
    )

    with (
        caplog.at_level(logging.WARNING),
        pytest.raises(ExternalServiceValidationError),
    ):
        LandmarkImageSelectionService(street_view).select([candidate])

    assert "candidate 1/1" in caplog.text
    assert "35.123456" not in caplog.text
