from uuid import uuid4

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.exceptions import ConflictError, ForbiddenError, NotFoundError
from app.models.church import Church
from app.models.enums import MembershipStatus
from app.models.user import User
from app.services.platform_admin import ensure_contexts
from app.repositories.membership_repository import MembershipRepository
from app.services.permission_service import get_permission_breakdown
from app.repositories.church_repository import ChurchRepository
from app.repositories.role_repository import RoleRepository
from app.schemas.church import ChurchDetail, ChurchProfile, ChurchResponse
from app.schemas.role import RoleResponse


class ChurchService:
    def __init__(self, session: Session) -> None:
        self.session = session
        self.churches = ChurchRepository(session)
        self.roles = RoleRepository(session)

    def list_churches(self) -> list[ChurchResponse]:
        return [ChurchResponse.model_validate(church) for church in self.churches.list_active()]

    def detail(self, church_id: int, user_id: int) -> ChurchDetail:
        church = self.churches.get_by_id(church_id)
        if church is None or not church.is_active:
            raise NotFoundError("교회를 찾을 수 없습니다.")
        member = MembershipRepository(self.session).get_by_user_and_church(user_id, church_id)
        if member is None or member.access_status != MembershipStatus.APPROVED:
            raise ForbiddenError("승인된 회원만 교회 정보를 볼 수 있습니다.")
        can_edit = "church.manage" in get_permission_breakdown(member).effective_permissions
        can_create = member.user.is_platform_admin
        return ChurchDetail(
            **ChurchProfile.model_validate(church).model_dump(),
            id=church.id, code=church.code, can_edit=can_edit, can_create=can_create,
        )

    def save_profile(
        self, church_id: int, user_id: int, profile: ChurchProfile, *, create: bool
    ) -> ChurchResponse:
        current = self.churches.get_by_id(church_id, for_update=True)
        if current is None or not current.is_active:
            raise NotFoundError("교회를 찾을 수 없습니다.")
        access = self.detail(church_id, user_id)
        if not (access.can_create if create else access.can_edit):
            raise ForbiddenError("교회를 등록하거나 수정할 권한이 없습니다.")
        if create or current.name != profile.name:
            duplicate = self.session.scalar(
                select(Church.id).where(
                    Church.name == profile.name,
                ).limit(1).with_for_update()
            )
            if duplicate is not None:
                raise ConflictError("이미 등록된 교회명입니다. 지역 등을 함께 입력해 주세요.")
        if create:
            church = Church(code=f"church-{uuid4().hex}", **profile.model_dump())
            self.session.add(church)
            self.session.flush()
            for user in self.session.scalars(select(User).where(User.is_platform_admin)):
                ensure_contexts(self.session, user)
        else:
            church = current
            for field, value in profile.model_dump().items():
                setattr(church, field, value)
        self.session.commit()
        return ChurchResponse.model_validate(church)

    def list_roles(self, church_id: int) -> list[RoleResponse]:
        church = self.churches.get_by_id(church_id)
        if church is None or not church.is_active:
            raise NotFoundError("Church not found")
        return [
            RoleResponse(
                id=role.id,
                code=role.code,
                name=role.name,
                is_system=role.is_system,
                permissions=sorted(permission.code for permission in role.permissions),
            )
            for role in self.roles.list_for_church(church_id)
        ]
