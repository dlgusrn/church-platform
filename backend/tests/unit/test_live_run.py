from app.models.operations import WebBroadcast
from datetime import date

from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session

from app.models import Base, Church, LiveBroadcast, LivePresence
from app.schemas.live_broadcast import LiveBroadcastUpdateRequest
from app.services.live_broadcast_service import LiveBroadcastService
from app.services.operations import ticket


def test_restart_clears_viewers_and_invalidates_previous_run(monkeypatch):
    from datetime import datetime
    monkeypatch.setattr("app.services.live_broadcast_service.publish", lambda *args: None)
    engine = create_engine("sqlite://")
    Base.metadata.create_all(engine, tables=[m.__table__ for m in (Church, LiveBroadcast, LivePresence, WebBroadcast)])
    with Session(engine) as db:
        db.add(Church(id=1, code="a", name="A"))
        db.add(LiveBroadcast(id=1, church_id=1, broadcast_date=date.today(),
                             worship_type="day", youtube_url="https://youtu.be/sample"))
        db.commit()
        service = LiveBroadcastService(db)
        def update(**fields):
            return service.update(1, 1, LiveBroadcastUpdateRequest(**fields))

        first = update(status="live")
        old_ticket = ticket(db.get(LiveBroadcast, 1), 2)
        now = datetime.now()
        db.add(LivePresence(broadcast_id=1, user_id=2, entered_at=now, seen_at=now))
        db.commit()
        assert update(title_override="새 제목").stream_revision == first.stream_revision
        assert update(status="live").stream_revision == first.stream_revision
        assert db.scalar(select(LivePresence)) is not None
        update(status="ended")
        assert db.scalar(select(LivePresence)) is None
        second = update(status="live", started_at=first.started_at)
        assert second.stream_revision != first.stream_revision
        assert ticket(db.get(LiveBroadcast, 1), 2) != old_ticket
        assert db.scalar(select(LivePresence)) is None
