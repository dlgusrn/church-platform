from sqlalchemy import select

from app.core.exceptions import ForbiddenError, RequestValidationError
from app.models.church import Church
from app.services.authorization_service import AuthorizationService


def require_manager(session, user_id, church_id):
    if user_id is None:
        raise ForbiddenError("Church management permission required")
    AuthorizationService(session).require_church_permission(
        user_id=user_id, church_id=church_id, permission_code="church.manage"
    )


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
