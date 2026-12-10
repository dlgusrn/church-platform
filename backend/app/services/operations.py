from app.models.operations import WebBroadcast
from app.services.web_broadcast import available, record_visit
import hmac
from datetime import UTC, datetime, timedelta

from sqlalchemy import case, event, func, inspect, select
from sqlalchemy.dialects.mysql import insert
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.exceptions import ForbiddenError, NotFoundError
from app.models import AdminEvent, Church, ChurchMembership, LiveBroadcast, LivePresence, User
from app.models.enums import MembershipStatus
from app.repositories.membership_repository import MembershipRepository
from app.services.display_names import display_names
from app.services.live_broadcast_service import LiveBroadcastService, stream_revision
from app.services.permission_service import get_permission_breakdown

# Allow one missed 3-second heartbeat plus network jitter.
TIMEOUT = timedelta(seconds=7)


def ticket(live, user_id):
    value = f"presence:{live.id}:{user_id}:{stream_revision(live)}"
    return hmac.digest(get_settings().jwt_secret_key.encode(), value.encode(), "sha256").hex()


def heartbeat(session, church_id, broadcast_id, user_id, revision, proof):
    service = LiveBroadcastService(session)
    service._require_church(church_id)
    member = service._viewer(church_id, user_id)
    live = service.broadcasts.get_for_church(broadcast_id, church_id, for_update=True)
    bridge = session.get(WebBroadcast, church_id)
    if not live or live.status != "live" or not available(bridge, live.id):
        raise NotFoundError("종료된 방송입니다.")
    if not hmac.compare_digest(stream_revision(live), revision):
        raise NotFoundError("방송이 변경되었습니다. 다시 입장해주세요.")
    if member.access_status != MembershipStatus.APPROVED and not hmac.compare_digest(
        ticket(live, user_id), proof or ""
    ):
        raise ForbiddenError("방송 입장이 필요합니다.")
    now = datetime.now(UTC).replace(tzinfo=None)
    if bridge:
        record_visit(session, live, user_id, now, TIMEOUT)
    stmt = insert(LivePresence).values(broadcast_id=live.id, user_id=user_id,
                                       entered_at=now, seen_at=now)
    session.execute(stmt.on_duplicate_key_update(
        entered_at=case((LivePresence.seen_at < now - TIMEOUT, now), else_=LivePresence.entered_at),
        seen_at=now,
    ))
    session.commit()


def dashboard(session, church_id, user_id):
    member = MembershipRepository(session).get_by_user_and_church(user_id, church_id)
    permissions = get_permission_breakdown(member).effective_permissions if member else set()
    if not member or not member.church.is_active or not permissions.intersection({"live.monitor", "live.manage", "member.view", "church.manage"}):
        raise ForbiddenError("관리 권한이 없습니다.")
    result = {}
    if "member.view" in permissions:
        counts = dict(session.execute(select(ChurchMembership.status, func.count())
            .join(User).where(ChurchMembership.church_id == church_id,
                ChurchMembership.removed_at.is_(None), ~ChurchMembership.platform_only,
                ~User.is_platform_admin, User.is_active).group_by(ChurchMembership.status)).all())
        result.update(approved=counts.get("approved", 0), pending=counts.get("pending", 0))
    if permissions.intersection({"live.monitor", "live.manage"}):
        service = LiveBroadcastService(session)
        live = service.broadcasts.current(church_id)
        result.update(live=service._response(live) if live else None, viewers=[])
        if live:
            cutoff = datetime.now(UTC).replace(tzinfo=None) - TIMEOUT
            rows = session.execute(select(LivePresence, ChurchMembership.status, User.is_platform_admin)
                .join(User, User.id == LivePresence.user_id)
                .join(ChurchMembership, ChurchMembership.user_id == User.id)
                .where(LivePresence.broadcast_id == live.id, LivePresence.seen_at >= cutoff,
                       ChurchMembership.church_id == church_id, User.is_active,
                       User.is_platform_admin | ((ChurchMembership.status != "rejected") &
                                                ChurchMembership.removed_at.is_(None)))
                .order_by(LivePresence.entered_at, User.id)).all()
            names = display_names(session, (p.user_id for p, _, _ in rows))
            result["viewers"] = [dict(name=names[p.user_id], status="approved" if admin else status,
                entered_at=p.entered_at.replace(tzinfo=UTC)) for p, status, admin in rows]
    return result


def history(session, church_id):
    events = session.scalars(select(AdminEvent).where(AdminEvent.church_id == church_id)
                              .order_by(AdminEvent.id.desc()).limit(100)).all()
    names = display_names(session, (e.actor_id for e in events))
    return [dict(actor=names.get(e.actor_id, "삭제된 계정"), actor_id=e.actor_id,
                 resource=e.resource, target_id=e.target_id, action=e.action,
                 created_at=e.created_at.replace(tzinfo=UTC)) for e in events]


def audit_flush(session, _context):
    # Write only identifiers and operation labels in the same transaction.
    actor = session.info.get("admin_actor")
    for obj in session.new | session.dirty | session.deleted:
        table = obj.__tablename__
        if table not in {"churches", "church_memberships", "live_broadcasts", "notices",
                         "popup_notices", "worship_schedules", "roles"}:
            continue
        created = obj in session.new
        deleted = obj in session.deleted
        changed = {a.key for a in inspect(obj).mapper.column_attrs
                   if inspect(obj).attrs[a.key].history.has_changes()}
        if table == "roles" and inspect(obj).attrs.permission_links.history.has_changes():
            changed.add("permissions")
        if not (created or deleted or changed):
            continue
        if not actor:
            continue
        church_id = obj.id if isinstance(obj, Church) else obj.church_id
        if not church_id or (isinstance(obj, ChurchMembership) and obj.user_id == actor and created):
            continue
        action = "등록" if created else "삭제" if deleted else "수정"
        if isinstance(obj, LiveBroadcast) and "status" in changed:
            action = {"live":"방송 시작", "ended":"방송 종료", "scheduled":"예정"}.get(obj.status, action)
        elif isinstance(obj, Church) and "live_entry_password_hash" in changed:
            action = "방송 비밀번호 변경"
        elif isinstance(obj, ChurchMembership):
            if created or obj.status == "pending":
                continue
            if "status" not in changed:
                # Explicitly recorded by the permissions service, including override-only edits.
                continue
            action = "가입 승인" if obj.status == "approved" else ("소속 해제" if obj.removed_at else "가입 거절")
        session.execute(AdminEvent.__table__.insert().values(
            actor_id=actor, church_id=church_id, resource=table, target_id=obj.id, action=action))


def track_changes(session: Session, user_id: int):
    session.info["admin_actor"] = user_id
    if not event.contains(session, "after_flush", audit_flush):
        event.listen(session, "after_flush", audit_flush)
