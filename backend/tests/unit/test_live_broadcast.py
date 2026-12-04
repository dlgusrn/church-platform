from datetime import date

import pytest
from pydantic import ValidationError

from app.models.live_broadcast import LiveBroadcast
from app.models.enums import LiveWorshipType
from app.schemas.live_broadcast import LiveBroadcastCreateRequest
from app.services.live_broadcast_service import live_display_title


def test_display_title_uses_date_weekday_and_live_worship_type() -> None:
    broadcast = LiveBroadcast(
        church_id=1,
        broadcast_date=date(2026, 9, 2),
        worship_type=LiveWorshipType.DAY,
        youtube_url="https://youtu.be/example",
    )

    assert live_display_title(broadcast) == "2026년 09월 02일(수) 낮예배 생방송"


def test_title_override_has_precedence() -> None:
    broadcast = LiveBroadcast(
        church_id=1,
        broadcast_date=date(2026, 9, 2),
        worship_type=LiveWorshipType.SPECIAL,
        title_override="특별 부흥회 생방송",
        youtube_url="https://youtu.be/example",
    )

    assert live_display_title(broadcast) == "특별 부흥회 생방송"


def test_custom_live_requires_name_and_youtube_url_is_validated() -> None:
    with pytest.raises(ValidationError, match="custom_worship_name is required"):
        LiveBroadcastCreateRequest(
            worship_type=LiveWorshipType.CUSTOM,
            broadcast_date=date(2026, 9, 2),
            youtube_url="https://youtu.be/example",
        )

    with pytest.raises(ValidationError, match="valid YouTube URL"):
        LiveBroadcastCreateRequest(
            worship_type=LiveWorshipType.SPECIAL,
            broadcast_date=date(2026, 9, 2),
            title_override="특별 방송",
            youtube_url="not-a-url",
        )


@pytest.mark.parametrize("url", [
    "https://www.youtube.com/live/abc-123_X?si=example",
    "https://youtube.com/watch?v=abc-123_X&t=5",
    "https://youtu.be/abc-123_X",
])
def test_playable_live_urls(url: str) -> None:
    from app.schemas.live_broadcast import validate_youtube_url

    assert validate_youtube_url(url) == url


def test_entry_password_format_and_update_semantics() -> None:
    from app.schemas.live_broadcast import LiveBroadcastUpdateRequest, LiveEntryRequest, LivePasswordUpdate

    assert LiveEntryRequest(password="012345").password == "012345"
    for value in ("", "12345", "1234567", "abcdef", "１２３４５６", 123456):
        with pytest.raises(ValidationError):
            LiveEntryRequest(password=value)
    assert LivePasswordUpdate(password=None).password is None
    with pytest.raises(ValidationError):
        LivePasswordUpdate()
    with pytest.raises(ValidationError):
        LiveBroadcastUpdateRequest(entry_password="123456")


def test_entry_limit_is_scoped_and_expires(monkeypatch) -> None:
    from app.services import live_entry_limit

    monkeypatch.setattr(live_entry_limit, "monotonic", lambda: 0)
    limit = live_entry_limit.LiveEntryLimit()
    assert all(limit.allow(1, 1) for _ in range(10))
    assert not limit.allow(1, 1)
    assert limit.allow(2, 1) and limit.allow(1, 2)
    monkeypatch.setattr(live_entry_limit, "monotonic", lambda: 60)
    assert limit.allow(1, 1)
