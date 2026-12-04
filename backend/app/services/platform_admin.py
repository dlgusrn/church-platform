from datetime import UTC, datetime

from sqlalchemy import select
from sqlalchemy.dialects.mysql import insert
from sqlalchemy.orm import Session

from app.models.church import Church
from app.models.enums import MembershipStatus
from app.models.membership import ChurchMembership
from app.models.user import User


def ensure_contexts(session: Session, user: User) -> bool:
    """Keep stable author IDs without granting a permanent local role."""
    existing = select(ChurchMembership.church_id).where(ChurchMembership.user_id == user.id)
    missing = select(Church.id).where(Church.is_active, Church.id.not_in(existing))
    rows = [
        dict(user_id=user.id, church_id=church_id, platform_only=True,
             status=MembershipStatus.REJECTED, requested_at=datetime.now(UTC))
        for church_id in session.scalars(missing)
    ]
    if not rows:
        return False
    # Concurrent logins may create the same context. Preserve any local membership.
    table = ChurchMembership.__table__
    session.execute(insert(table).values(rows).on_duplicate_key_update(id=table.c.id))
    return True


def set_platform_admin(session: Session, user: User, enabled: bool) -> None:
    if user.is_platform_admin != enabled:
        user.clear_reset()
    user.is_platform_admin = enabled
    if enabled:
        ensure_contexts(session, user)
    session.commit()
