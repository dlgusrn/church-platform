from datetime import UTC, datetime, timedelta
from sqlalchemy import select

from app.core.exceptions import ForbiddenError
from app.models.church import Church
from app.models.operations import AppVisit, WebBroadcast
from app.services.display_names import display_names


def writable(session, church_id):
    # Serialize handover with a concurrent start or password change, even under
    # MySQL REPEATABLE READ. Always lock church before broadcast.
    session.scalar(select(Church.id).where(Church.id == church_id).with_for_update())
    if session.scalar(select(WebBroadcast.church_id).where(
        WebBroadcast.church_id == church_id).with_for_update()) is not None:
        raise ForbiddenError("생방송은 기존 관리자 웹에서 관리해주세요.")


def available(bridge, broadcast_id):
    return bridge is None or (
        bridge.broadcast_id == broadcast_id
        and bridge.checked_at >= datetime.now(UTC).replace(tzinfo=None) - timedelta(seconds=20)
    )


def record_visit(session, live, user_id, now, timeout):
    # The caller holds the broadcast row lock, including the first heartbeat.
    visit = session.scalar(select(AppVisit).where(
        AppVisit.broadcast_id == live.id, AppVisit.run_number == live.run_number,
        AppVisit.user_id == user_id
    ).order_by(AppVisit.id.desc()).limit(1).with_for_update())
    if visit is None or visit.seen_at < now - timeout:
        visit = AppVisit(church_id=live.church_id, broadcast_id=live.id,
            run_number=live.run_number, user_id=user_id,
            name=display_names(session, [user_id])[user_id], entered_at=now)
        session.add(visit)
    visit.seen_at = now
    visit.pending = True
