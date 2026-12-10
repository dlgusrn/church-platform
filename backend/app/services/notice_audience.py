from sqlalchemy import select

from app.core.exceptions import ForbiddenError, RequestValidationError
from app.models.user import User
from app.models.church import Church
from app.services.authorization_service import AuthorizationService


def require_manager(session, user_id, church_id):
    user = session.get(User, user_id) if user_id is not None else None
    if user is None or not user.is_platform_admin:
        raise ForbiddenError("다른 교회 대상 공지는 최상위 관리자만 관리할 수 있습니다.")
    AuthorizationService(session).require_approved_membership(user_id=user_id, church_id=church_id)


def set_audience(session, user_id, notice, audience):
    if audience is None:
        return
    if audience.is_local(notice.church_id):
        notice.audience_scope, notice.targets = "local", []
        return
    require_manager(session, user_id, notice.church_id)
    if audience.all_churches:
        notice.audience_scope, notice.targets = "all", []
        return
    churches = list(session.scalars(select(Church).where(
        Church.id.in_(audience.church_ids), Church.is_active.is_(True)
    )))
    if len(churches) != len(audience.church_ids):
        raise RequestValidationError("Select active churches only")
    notice.audience_scope, notice.targets = "selected", churches
