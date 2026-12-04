from uuid import uuid4

from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from app.core.exceptions import ConflictError, ForbiddenError, NotFoundError, RequestValidationError
from app.models.church import Church
from app.models.membership import ChurchMembership
from app.models.role import Role, RolePermission
from app.repositories.membership_repository import MembershipRepository
from app.repositories.permission_repository import PermissionRepository
from app.schemas.role import RoleResponse, RoleWrite
from app.services.permission_service import get_permission_breakdown


class RoleService:
    def __init__(self, session: Session, church_id: int, user_id: int) -> None:
        self.session = session
        self.church_id = church_id
        # Serialize name checks and changes within one church.
        church = session.scalar(select(Church).where(Church.id == church_id).with_for_update())
        if church is None or not church.is_active:
            raise NotFoundError("교회를 찾을 수 없습니다.")
        member = MembershipRepository(session).get_by_user_and_church(user_id, church_id)
        if member is None:
            raise ForbiddenError("교회 관리 권한이 없습니다.")
        self.allowed = get_permission_breakdown(member).effective_permissions
        if not {"role.view", "role.manage"} <= self.allowed:
            raise ForbiddenError("역할 조회 및 관리 권한이 필요합니다.")
        self.own_role = None if member.user.is_platform_admin else member.role_id

    def _editable(self, role_id: int) -> Role:
        role = self.session.scalar(
            select(Role).where(Role.id == role_id, Role.church_id == self.church_id).with_for_update()
        )
        if role is None:
            raise NotFoundError("이 교회에서 관리할 수 있는 역할이 아닙니다.")
        if role.is_system or role.id == self.own_role:
            raise ForbiddenError("기본 역할이나 본인에게 지정된 역할은 변경할 수 없습니다.")
        if not {p.code for p in role.permissions} <= self.allowed:
            raise ForbiddenError("본인에게 없는 권한이 포함된 역할입니다.")
        return role

    def save(self, data: RoleWrite, role_id: int | None = None) -> RoleResponse:
        role = self._editable(role_id) if role_id is not None else None
        duplicate = self.session.scalar(
            select(Role.id)
            .where(
                or_(Role.church_id.is_(None), Role.church_id == self.church_id),
                Role.name == data.name,
                Role.id != role_id,
            )
            .with_for_update()
        )
        if duplicate is not None:
            raise ConflictError("이미 사용 중인 역할 이름입니다.")
        permissions = PermissionRepository(self.session).get_by_codes(data.permissions)
        if permissions.keys() != data.permissions:
            raise RequestValidationError("등록되지 않은 권한입니다.")
        if not data.permissions <= self.allowed:
            raise ForbiddenError("본인이 가진 권한만 지정할 수 있습니다.")
        if role is None:
            role = Role(church_id=self.church_id, code=f"custom_{uuid4().hex}", name=data.name)
            self.session.add(role)
        role.name = data.name
        existing = {link.permission_id: link for link in role.permission_links}
        role.permission_links = [
            existing.get(p.id) or RolePermission(permission_id=p.id) for p in permissions.values()
        ]
        self.session.flush()
        result = RoleResponse(
            id=role.id,
            code=role.code,
            name=role.name,
            is_system=False,
            permissions=sorted(data.permissions),
        )
        self.session.commit()
        self.session.expire_all()
        return result

    def delete(self, role_id: int) -> None:
        role = self._editable(role_id)
        assigned = self.session.scalar(
            select(ChurchMembership.id)
            .where(ChurchMembership.role_id == role.id)
            .limit(1)
            .with_for_update()
        )
        if assigned is not None:
            raise ConflictError("사용 중인 역할입니다. 먼저 해당 회원의 역할을 변경해 주세요.")
        self.session.delete(role)
        self.session.commit()
