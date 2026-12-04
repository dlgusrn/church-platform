from datetime import UTC, datetime

from sqlalchemy.orm import Session

from app.services.notifications import publish
from app.core.exceptions import ForbiddenError, NotFoundError, RequestValidationError
from app.models.church import Church
from app.core.security import hash_password, verify_password
from app.models.enums import LiveBroadcastStatus, LiveWorshipType, MembershipStatus
from app.models.live_broadcast import LiveBroadcast
from app.models.membership import ChurchMembership
from app.repositories.church_repository import ChurchRepository
from app.repositories.live_broadcast_repository import LiveBroadcastRepository
from app.repositories.membership_repository import MembershipRepository
from app.schemas.live_broadcast import (
    LivePasswordStatus,
    LiveBroadcastCreateRequest,
    LiveBroadcastResponse,
    LiveBroadcastUpdateRequest,
    validate_youtube_url,
)

KOREAN_WEEKDAYS = ("월", "화", "수", "목", "금", "토", "일")
WORSHIP_TYPE_LABELS = {
    LiveWorshipType.DAY: "낮예배",
    LiveWorshipType.NIGHT: "밤예배",
    LiveWorshipType.PRAYER_11: "11시기도",
    LiveWorshipType.SPECIAL: "특별성회",
}


def worship_type_label(broadcast: LiveBroadcast) -> str:
    if broadcast.worship_type is LiveWorshipType.CUSTOM:
        if not broadcast.custom_worship_name:
            raise RequestValidationError("custom_worship_name is required for custom worship_type")
        return broadcast.custom_worship_name
    return WORSHIP_TYPE_LABELS[broadcast.worship_type]


def live_display_title(broadcast: LiveBroadcast) -> str:
    if broadcast.title_override:
        return broadcast.title_override
    day = broadcast.broadcast_date
    return (
        f"{day.year:04d}년 {day.month:02d}월 {day.day:02d}일"
        f"({KOREAN_WEEKDAYS[day.weekday()]}) {worship_type_label(broadcast)} 생방송"
    )


class LiveBroadcastService:
    def __init__(self, session: Session) -> None:
        self.session = session
        self.churches = ChurchRepository(session)
        self.broadcasts = LiveBroadcastRepository(session)

    def list_broadcasts(self, church_id: int) -> list[LiveBroadcastResponse]:
        self._require_church(church_id)
        return [self._response(item) for item in self.broadcasts.list_for_church(church_id)]

    def password_status(self, church_id: int) -> LivePasswordStatus:
        church = self._require_church(church_id)
        return LivePasswordStatus(has_entry_password=bool(church.live_entry_password_hash))

    def set_password(self, church_id: int, password: str | None) -> LivePasswordStatus:
        church = self._require_church(church_id)
        church.live_entry_password_hash = hash_password(password) if password else None
        self.session.commit()
        return self.password_status(church_id)

    def _viewer(self, church_id: int, user_id: int) -> ChurchMembership:
        membership = MembershipRepository(self.session).get_by_user_and_church(user_id, church_id)
        if membership is None or membership.access_status == MembershipStatus.REJECTED:
            raise ForbiddenError("Church membership required")
        return membership

    def current(self, church_id: int, user_id: int) -> LiveBroadcastResponse | None:
        self._require_church(church_id)
        membership = self._viewer(church_id, user_id)
        broadcast = self.broadcasts.current(church_id)
        if broadcast is None:
            return None
        return self._response(broadcast, viewer_approved=membership.access_status == MembershipStatus.APPROVED)

    def enter(self, church_id: int, broadcast_id: int, user_id: int, password: str) -> str:
        church = self._require_church(church_id)
        membership = self._viewer(church_id, user_id)
        broadcast = self.broadcasts.get_for_church(broadcast_id, church_id)
        if broadcast is None or broadcast.status != LiveBroadcastStatus.LIVE:
            raise NotFoundError("현재 진행 중인 방송이 아닙니다.")
        if membership.access_status == MembershipStatus.APPROVED:
            return broadcast.youtube_url
        digest = church.live_entry_password_hash
        if not digest or not verify_password(password, digest):
            raise ForbiddenError("방송 입장 비밀번호를 확인해주세요.")
        return broadcast.youtube_url

    def create(
        self, church_id: int, request: LiveBroadcastCreateRequest
    ) -> LiveBroadcastResponse:
        self._require_church(church_id)
        now = datetime.now(UTC)
        values = request.model_dump(exclude_unset=True)
        values["status"] = request.status
        values["youtube_url"] = validate_youtube_url(request.youtube_url)
        broadcast = LiveBroadcast(church_id=church_id, **values)
        self._apply_status_timestamps(broadcast, now)
        live_display_title(broadcast)
        self.broadcasts.add(broadcast)
        if broadcast.status == LiveBroadcastStatus.LIVE:
            publish(self.session, "live", broadcast)
        self.session.commit()
        return self._response(broadcast)

    def update(
        self,
        church_id: int,
        broadcast_id: int,
        request: LiveBroadcastUpdateRequest,
    ) -> LiveBroadcastResponse:
        broadcast = self.broadcasts.get_for_church(
            broadcast_id, church_id, for_update=True
        )
        if broadcast is None:
            raise NotFoundError("Live broadcast not found")
        values = request.model_dump(exclude_unset=True)
        was_live = broadcast.status == LiveBroadcastStatus.LIVE
        if (values.get("status") is LiveBroadcastStatus.LIVE
                and broadcast.status is not LiveBroadcastStatus.LIVE):
            values.setdefault("started_at", datetime.now(UTC))
        if "youtube_url" in values:
            values["youtube_url"] = validate_youtube_url(values["youtube_url"])
        for field, value in values.items():
            setattr(broadcast, field, value)
        self._validate_worship_type_fields(broadcast)
        self._apply_status_timestamps(broadcast, datetime.now(UTC))
        live_display_title(broadcast)
        if not was_live and broadcast.status == LiveBroadcastStatus.LIVE:
            publish(self.session, "live", broadcast)
        self.session.commit()
        return self._response(broadcast)

    @staticmethod
    def _validate_worship_type_fields(broadcast: LiveBroadcast) -> None:
        if broadcast.worship_type is LiveWorshipType.CUSTOM:
            if not broadcast.custom_worship_name:
                raise RequestValidationError("custom_worship_name is required for custom worship_type")
        elif broadcast.custom_worship_name is not None:
            raise RequestValidationError(
                "custom_worship_name is only allowed for custom worship_type"
            )

    @staticmethod
    def _apply_status_timestamps(broadcast: LiveBroadcast, now: datetime) -> None:
        if broadcast.status is LiveBroadcastStatus.LIVE:
            broadcast.started_at = broadcast.started_at or now
            broadcast.ended_at = None
        elif broadcast.status is LiveBroadcastStatus.ENDED:
            broadcast.ended_at = broadcast.ended_at or now
        else:
            broadcast.ended_at = None

    @staticmethod
    def _response(broadcast: LiveBroadcast, *, viewer_approved: bool | None = None) -> LiveBroadcastResponse:
        return LiveBroadcastResponse(
            id=broadcast.id,
            church_id=broadcast.church_id,
            broadcast_date=broadcast.broadcast_date,
            worship_type=broadcast.worship_type,
            custom_worship_name=broadcast.custom_worship_name,
            title_override=broadcast.title_override,
            display_title=live_display_title(broadcast),
            has_entry_password=bool(broadcast.church.live_entry_password_hash),
            viewer_approved=viewer_approved,
            youtube_url="" if viewer_approved is False else broadcast.youtube_url,
            status=broadcast.status,
            started_at=broadcast.started_at,
            ended_at=broadcast.ended_at,
            created_at=broadcast.created_at,
            updated_at=broadcast.updated_at,
        )

    def _require_church(self, church_id: int) -> Church:
        church = self.churches.get_by_id(church_id)
        if church is None or not church.is_active:
            raise NotFoundError("Church not found")
        return church
