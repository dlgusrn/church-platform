from datetime import UTC, datetime
from itertools import count
from unittest import TestCase

from sqlalchemy import create_engine, event
from sqlalchemy.orm import Session

from app.core.exceptions import ForbiddenError, NotFoundError
from app.models.live_broadcast import LiveBroadcast
from app.models import Base, Church, ChurchMembership, Role, User
from app.models.enums import MembershipStatus
from app.schemas.live_broadcast import LiveBroadcastCreateRequest, LiveBroadcastUpdateRequest
from app.services.live_broadcast_service import LiveBroadcastService


class LiveEntryTest(TestCase):
    def test_entry_and_membership_changes(self) -> None:
        engine = create_engine("sqlite://")
        self.addCleanup(engine.dispose)
        Base.metadata.create_all(engine)
        with Session(engine) as session:
            member = ChurchMembership(
                id=1, user_id=1, church_id=1, role_id=1,
                requested_at=datetime.now(UTC), status=MembershipStatus.PENDING,
            )
            session.add_all([
                Church(id=1, name="A", code="a"), Church(id=2, name="B", code="b"),
                User(id=1, name="회원", password_hash="unused"),
                Role(id=1, name="성도", code="member"),
                member,
            ])
            session.commit()
            # SQLite only auto-generates IDs for INTEGER, not BIGINT.
            ids = count(1)

            @event.listens_for(session, "before_flush")
            def assign_id(session, _context, _instances):
                for item in session.new:
                    if isinstance(item, LiveBroadcast) and item.id is None:
                        item.id = next(ids)

            service = LiveBroadcastService(session)
            video = "https://youtu.be/example"
            live = service.create(1, LiveBroadcastCreateRequest(
                broadcast_date="2026-12-04", worship_type="special", status="live",
                youtube_url=video,
            ))
            self.assertFalse(live.has_entry_password)
            service.set_password(1, "012345")
            self.assertFalse(service.password_status(2).has_entry_password)
            second = service.create(1, LiveBroadcastCreateRequest(
                broadcast_date="2026-12-03", worship_type="special", status="live",
                youtube_url=video,
            ))
            self.assertEqual(service.enter(1, second.id, 1, "012345"), video)
            self.assertTrue(service.current(1, 1).has_entry_password)
            self.assertEqual(service.current(1, 1).youtube_url, "")
            self.assertEqual(service.enter(1, live.id, 1, "012345"), video)
            with self.assertRaises(ForbiddenError):
                service.enter(2, live.id, 1, "012345")
            member.status = MembershipStatus.APPROVED
            session.commit()
            self.assertTrue(service.current(1, 1).viewer_approved)
            self.assertEqual(service.current(1, 1).youtube_url, video)
            service.set_password(1, None)
            self.assertEqual(service.current(1, 1).youtube_url, video)
            service.set_password(1, "012345")
            member.status = MembershipStatus.REJECTED
            session.commit()
            with self.assertRaises(ForbiddenError):
                service.enter(1, live.id, 1, "012345")
            member.status = MembershipStatus.PENDING
            session.commit()
            service.update(1, live.id, LiveBroadcastUpdateRequest(title_override="새 제목"))
            self.assertEqual(service.enter(1, live.id, 1, "012345"), video)
            service.set_password(1, "654321")
            self.assertEqual(service.enter(1, second.id, 1, "654321"), video)
            with self.assertRaises(ForbiddenError):
                service.enter(1, live.id, 1, "012345")
            self.assertEqual(service.enter(1, live.id, 1, "654321"), video)
            service.set_password(1, None)
            self.assertFalse(service.current(1, 1).has_entry_password)
            with self.assertRaises(ForbiddenError):
                service.enter(1, live.id, 1, "654321")
            service.update(1, live.id, LiveBroadcastUpdateRequest(status="ended"))
            with self.assertRaises(NotFoundError):
                service.enter(1, live.id, 1, "654321")
