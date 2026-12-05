from datetime import UTC, datetime

from sqlalchemy import select

from app.models.church import Church
from app.models.expense import Expense
from app.models.enums import LiveBroadcastStatus, MembershipStatus
from app.models.live_broadcast import LiveBroadcast
from app.models.membership import ChurchMembership
from app.models.notice import Notice
from app.models.notification import Delivery, Notification, PushDevice
from app.models.user import User
from app.repositories.membership_repository import membership_load_options
from app.services.permission_service import get_permission_breakdown


def now():
    return datetime.now(UTC).replace(tzinfo=None)


def memberships():
    return (select(ChurchMembership).join(ChurchMembership.church).join(ChurchMembership.user)
            .where(Church.is_active, User.is_active)
            .options(*membership_load_options()).order_by(ChurchMembership.church_id))


def describe(kind, source, member, *, sending=False):
    if source is None or member.access_status != MembershipStatus.APPROVED:
        return None
    if kind == "notice":
        if source.audience_scope != "all" and member.church_id not in source.audience["church_ids"]:
            return None
        if "notice.view" not in get_permission_breakdown(member).effective_permissions:
            return None
        title, body = "새 공지사항", source.title
    elif kind == "live" and member.church_id == source.church_id:
        if sending and source.status != LiveBroadcastStatus.LIVE:
            return None
        title = "생방송 시작"
        body = "예배 생방송이 시작되었습니다." if source.status == LiveBroadcastStatus.LIVE else "현재 방송 중이 아닙니다."
    elif kind == "expense" and member.church_id == source.church_id:
        codes = get_permission_breakdown(member).effective_permissions
        own = member.user_id == source.author_id
        if source.status == "pending" and not own and "expense.approve" in codes:
            title = "지출결의 승인 요청"
        elif own and source.status in ("approved", "rejected") and codes.intersection(
            {"expense.view", "expense.create", "expense.update", "expense.approve"}
        ):
            title = "지출결의 승인 완료" if source.status == "approved" else "지출결의 반려"
        else:
            return None
        body = f"#{source.id} {source.title}"
    elif kind == "approval" and member.id == source.id:
        title, body = "가입 승인", "교회 가입이 승인되었습니다."
    else:
        return None
    return dict(church_id=member.church_id, church=member.church.name, title=title, body=body)


sources = {"expense": Expense, "notice": Notice, "live": LiveBroadcast, "approval": ChurchMembership}


def recipients(session, kind, source_id, user_id=None, *, sending=False):
    source = session.get(sources[kind], source_id)
    if source is None:
        return {}
    query = memberships()
    if user_id is not None:
        query = query.where(ChurchMembership.user_id == user_id)
    if kind == "approval":
        query = query.where(ChurchMembership.id == source_id)
    elif kind in ("live", "expense"):
        query = query.where(Church.id == source.church_id)
    elif source.audience_scope != "all":
        query = query.where(Church.id.in_(source.audience["church_ids"]))
    result = {}
    for member in session.scalars(query):
        data = describe(kind, source, member, sending=sending)
        if data:
            result.setdefault(member.user_id, data)
    return result


def list_inbox(session, user_id):
    rows = list(session.scalars(select(Notification).where(Notification.user_id == user_id)
                                .order_by(Notification.id.desc()).limit(50)))
    if not rows:
        return []
    members = list(session.scalars(memberships().where(ChurchMembership.user_id == user_id)))
    objects = {}
    for kind, model in sources.items():
        ids = {row.source_id for row in rows if row.kind == kind}
        if ids:
            for obj in session.scalars(select(model).where(model.id.in_(ids))):
                objects[kind, obj.id] = obj
    items = []
    for row in rows:
        source = objects.get((row.kind, row.source_id))
        for member in members:
            data = describe(row.kind, source, member)
            if data:
                items.append(dict(id=row.id, kind=row.kind, source_id=row.source_id,
                                  created_at=row.created_at.isoformat() + "Z", read=row.read_at is not None, **data))
                break
    return items


def publish(session, kind, source):
    # Persist alongside the business change. Network delivery happens outside the request.
    session.flush()
    targets = recipients(session, kind, source.id)
    if not targets:
        return
    stamp = now().replace(microsecond=0)
    rows = {uid: Notification(user_id=uid, kind=kind, source_id=source.id, created_at=stamp)
            for uid in targets}
    session.add_all(rows.values())
    session.flush()
    for device in session.scalars(select(PushDevice).where(PushDevice.user_id.in_(targets))):
        session.add(Delivery(notification_id=rows[device.user_id].id, device_id=device.id, due=stamp))
