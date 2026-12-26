"""Contest banner visibility regression tests."""
from dedication_service import STATUS_COMPLETED
from routers.dedication_routes import _banner, _maintaining_percentage


def test_no_banner_exists_without_admin_created_contest():
    assert _banner(None, None, None) is None


def test_coming_soon_requires_an_upcoming_contest():
    poll = {
        "_id": "contest-1",
        "title": "January Contest",
        "is_active": True,
        "registration_start_date": "2099-01-01",
        "registration_start_time": "00:00",
        "registration_end_date": "2099-01-02",
        "registration_end_time": "23:59",
        "contest_start_date": "2099-01-03",
        "contest_start_time": "09:00",
    }

    banner = _banner(None, None, poll)

    assert banner is not None
    assert banner["state"] in {"registration_open", "coming_soon"}
    assert banner["upcoming"]["label"] == "COMING SOON"


def test_maintaining_percentage_uses_all_joined_students():
    assert _maintaining_percentage(100, 35) == 35.0
    assert _maintaining_percentage(3, 2) == 66.7
    assert _maintaining_percentage(0, 0) == 0.0


def test_completed_student_banner_does_not_announce_a_winner():
    poll = {"_id": "contest-1", "title": "Consistency League"}

    banner = _banner(
        poll,
        {"status": STATUS_COMPLETED, "consecutive_participation_days": 12},
        None,
        {"maintaining_percentage": 10.0},
    )

    assert banner["state"] == "completed"
    assert banner["status_label"] == "Contest Completed"
    assert "winner" not in banner["message"].lower()
    assert banner["maintaining_percentage"] == 10.0


def test_joined_upcoming_contest_is_not_offered_twice():
    poll = {
        "_id": "contest-2",
        "title": "Next Contest",
        "is_active": True,
        "registration_start_date": "2099-01-01",
        "registration_start_time": "00:00",
        "registration_end_date": "2099-01-02",
        "registration_end_time": "23:59",
        "contest_start_date": "2099-01-03",
        "contest_start_time": "09:00",
    }

    banner = _banner(None, None, poll, None, {"status": "active"})

    assert banner["state"] == "joined_upcoming"
    assert banner["button_enabled"] is False
    assert banner["upcoming"]["joined"] is True
    assert banner["upcoming"]["registration_open"] is False
