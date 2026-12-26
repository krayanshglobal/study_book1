"""Tests for optional test end-window scheduling."""
from datetime import datetime

from routers.test_routes import _normalise_and_validate_schedule, _parse_scheduled


def _test_document(**overrides):
    document = {
        "test_type": "practice",
        "start_date": "2099-01-05",
        "start_time": "23:30",
        "end_date": None,
        "end_time": None,
        "duration_minutes": 90,
    }
    document.update(overrides)
    return document


def test_missing_end_window_is_derived_from_duration():
    result = _normalise_and_validate_schedule(_test_document())

    assert result["end_date"] == "2099-01-06"
    assert result["end_time"] == "01:00"


def test_explicit_end_window_is_preserved():
    result = _normalise_and_validate_schedule(
        _test_document(end_date="2099-01-06", end_time="02:15")
    )

    assert result["end_date"] == "2099-01-06"
    assert result["end_time"] == "02:15"


def test_legacy_missing_end_window_uses_duration_when_read():
    start, end = _parse_scheduled(_test_document())

    assert start == datetime.fromisoformat("2099-01-05T23:30:00+05:30")
    assert end == datetime.fromisoformat("2099-01-06T01:00:00+05:30")
