from datetime import UTC, datetime

from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.security import hash_password
from app.services.auth_service import normalize_email, normalize_phone
from app.services.notifications import publish
from app.services.display_names import display_names
from app.models.operations import AdminEvent
from app.core.exceptions import (
    ApplicationError,
    ConflictError,
    ForbiddenError,
    NotFoundError,
    RequestValidationError,
)
from app.models.enums import MembershipStatus, PermissionEffect
from app.models.membership import ChurchMembership
from app.models.permission_override import MembershipPermissionOverride
from app.models.role import Role
from app.models.user import User
from app.services.platform_admin import ensure_contexts
from app.repositories.church_repository import ChurchRepository
from app.repositories.membership_repository import ADMIN_MENU_CODES, MembershipRepository
from app.repositories.permission_repository import PermissionRepository
from app.repositories.role_repository import RoleRepository
from app.schemas.church import ChurchResponse
from app.schemas.membership import (
    AdminAccountRequest,
    ApprovedMembershipResponse,
    MembershipManagementResponse,
    MembershipPermissionUpdateRequest,
    MembershipResponse,
    PendingMembershipResponse,
    PermissionBreakdownResponse,
    RoleSummary,
    UserSummary,
)
from app.services.authorization_service import AuthorizationService
from app.services.permission_service import PermissionBreakdown, get_permission_breakdown


class MembershipService:
    def __init__(self, session: Session) -> None:
        self.session = session
        self.churches = ChurchRepository(session)
        self.memberships = MembershipRepository(session)
        self.roles = RoleRepository(session)
        self.permissions = PermissionRepository(session)

    def request_membership(self, user_id: int, church_id: int) -> MembershipResponse:
        church = self.churches.get_by_id(church_id)
        if church is None or not church.is_active:
            raise NotFoundError("Church not found")
        now = datetime.now(UTC)
        membership = self.memberships.get_by_user_and_church(
            user_id, church_id, for_update=True
        )
        if membership is not None and membership.access_status in {
            MembershipStatus.PENDING,
            MembershipStatus.APPROVED,
        }:
            raise ConflictError("Membership already exists")
        try:
            if membership is None:
                membership = self.memberships.add(
                    ChurchMembership(
                        user_id=user_id,
                        church_id=church_id,
                        status=MembershipStatus.PENDING,
                        requested_at=now,
                    )
                )
                membership.church = church
            else:
                self.memberships.clear_overrides(membership)
                membership.removed_at = None
                membership.platform_only = False
                membership.status = MembershipStatus.PENDING
                membership.role_id = None
                membership.role = None
                membership.requested_at = now
                membership.approved_at = None
                membership.rejected_at = None
            self.session.commit()
        except IntegrityError as exc:
            self.session.rollback()
            raise ConflictError("Membership already exists") from exc
        return self._membership_response(membership, PermissionBreakdown(set(), set(), set(), set()))

    def list_my_memberships(self, user_id: int) -> list[MembershipResponse]:
        user = self.session.get(User, user_id)
        if user and user.is_platform_admin and ensure_contexts(self.session, user):
            self.session.commit()
        return [
            self._membership_response(item, get_permission_breakdown(item))
            for item in self.memberships.list_for_user(user_id)
            if item.church.is_active and (
                item.user.is_platform_admin or (not item.platform_only and item.removed_at is None)
            )
        ]

    def list_approved(
        self, church_id: int, query: str, offset: int, limit: int, admins_only: bool = False
    ) -> list[ApprovedMembershipResponse]:
        items = self.memberships.list_approved(church_id, query, offset, limit, admins_only)
        names = display_names(self.session, (m.user_id for m in items))
        return [
            ApprovedMembershipResponse(
                membership_id=item.id,
                user=UserSummary(id=item.user_id, name=item.user.name, display_name=names[item.user_id],
                                 email=item.user.email, phone=item.user.phone),
                church=ChurchResponse.model_validate(item.church),
                status=item.status,
                requested_at=item.requested_at,
                approved_at=item.approved_at,
                role=self._role_summary(item.role),
            )
            for item in items
        ]

    def list_pending(self, church_id: int) -> list[PendingMembershipResponse]:
        items = self.memberships.list_pending(church_id)
        names = display_names(self.session, (m.user_id for m in items))
        return [
            PendingMembershipResponse(
                membership_id=item.id,
                user=UserSummary(id=item.user_id, name=item.user.name, display_name=names[item.user_id],
                                 email=item.user.email, phone=item.user.phone),
                church=ChurchResponse.model_validate(item.church),
                status=item.status,
                requested_at=item.requested_at,
            )
            for item in items
        ]

    def get_permissions(self, membership_id: int, current_user_id: int) -> PermissionBreakdownResponse:
        membership = self.memberships.get_by_id(membership_id)
        if membership is None:
            raise NotFoundError("Membership not found")
        if membership.user_id != current_user_id:
            AuthorizationService(self.session).require_church_permission(
                user_id=current_user_id,
                church_id=membership.church_id,
                permission_code="permission.manage",
            )
        return self._breakdown_response(get_permission_breakdown(membership))

    def approve(
        self,
        church_id: int,
        membership_id: int,
        request: MembershipPermissionUpdateRequest,
    ) -> MembershipManagementResponse:
        membership = self._locked_target(church_id, membership_id)
        if membership.status is not MembershipStatus.PENDING:
            raise ApplicationError("Only pending memberships can be approved")
        return self._assign_permissions(membership, request, approve=True)

    def reject(self, church_id: int, membership_id: int) -> MembershipResponse:
        membership = self._locked_target(church_id, membership_id)
        if membership.status is not MembershipStatus.PENDING:
            raise ApplicationError("Only pending memberships can be rejected")
        self.memberships.clear_overrides(membership)
        membership.status = MembershipStatus.REJECTED
        membership.role_id = None
        membership.role = None
        membership.approved_at = None
        membership.rejected_at = datetime.now(UTC)
        self.session.commit()
        return self._membership_response(membership, PermissionBreakdown(set(), set(), set(), set()))

    def remove(self, church_id: int, membership_id: int, actor_id: int) -> None:
        actor = self.memberships.get_by_user_and_church(actor_id, church_id, for_update=True)
        if actor is None:
            raise ForbiddenError("회원 관리 권한이 없습니다.")
        allowed = get_permission_breakdown(actor).effective_permissions
        if "member.manage" not in allowed:
            raise ForbiddenError("회원 관리 권한이 없습니다.")
        member = self._locked_target(church_id, membership_id)
        if member.user_id == actor_id:
            raise ForbiddenError("본인의 소속은 해제할 수 없습니다.")
        if member.status is not MembershipStatus.APPROVED:
            raise ConflictError("승인된 회원만 소속을 해제할 수 있습니다.")
        if not get_permission_breakdown(member).effective_permissions <= allowed:
            raise ForbiddenError("본인에게 없는 권한을 가진 회원입니다. 상위 관리자에게 문의해 주세요.")

        # Keep the membership ID for existing notice authors and future applications.
        self.memberships.clear_overrides(member)
        member.role = None
        member.status = MembershipStatus.REJECTED
        member.approved_at = None
        member.rejected_at = None
        member.removed_at = datetime.now(UTC)
        self.session.commit()

    def update_permissions(
        self,
        church_id: int,
        membership_id: int,
        request: MembershipPermissionUpdateRequest,
    ) -> MembershipManagementResponse:
        membership = self._locked_target(church_id, membership_id)
        if membership.status is not MembershipStatus.APPROVED:
            raise ApplicationError("Only approved memberships can be updated")
        return self._assign_permissions(membership, request, approve=False)

    def create_admin(self, church_id: int, request: AdminAccountRequest) -> MembershipManagementResponse:
        account = request.account
        user = User(name=account.name.strip(), email=normalize_email(str(account.email)) if account.email else None,
                    phone=normalize_phone(account.phone) if account.phone else None,
                    password_hash=hash_password(account.password))
        try:
            self.session.add(user)
            self.session.flush()
            now = datetime.now(UTC)
            member = self.memberships.add(ChurchMembership(
                user_id=user.id, church_id=church_id, requested_at=now,
                status=MembershipStatus.APPROVED, approved_at=now,
            ))
            return self._assign_permissions(member, request, approve=False)
        except IntegrityError as exc:
            self.session.rollback()
            raise ConflictError("이미 등록된 계정인지 확인해주세요. 기존 회원은 목록에서 권한을 변경하세요.") from exc
        except Exception:
            self.session.rollback()
            raise

    def _locked_target(self, church_id: int, membership_id: int) -> ChurchMembership:
        membership = self.memberships.get_by_id(membership_id, for_update=True)
        if membership is None or membership.church_id != church_id:
            raise NotFoundError("Membership not found")
        if membership.user.is_platform_admin or membership.platform_only:
            raise ForbiddenError("최상위 관리자는 교회에서 변경할 수 없습니다.")
        return membership

    def _assign_permissions(
        self,
        membership: ChurchMembership,
        request: MembershipPermissionUpdateRequest,
        *,
        approve: bool,
    ) -> MembershipManagementResponse:
        role = self.roles.get_assignable(request.role_id, membership.church_id)
        if role is None:
            raise NotFoundError("Role not found")
        requested_codes = set(request.granted_permissions) | set(request.denied_permissions)
        permissions = self.permissions.get_by_codes(requested_codes)
        unknown_codes = requested_codes - set(permissions)
        if unknown_codes:
            raise RequestValidationError(
                f"Unknown permission codes: {sorted(unknown_codes)}"
            )
        actor_id = self.session.info.get("admin_actor")
        actor = self.memberships.get_by_user_and_church(actor_id, membership.church_id)
        if actor is None or actor_id == membership.user_id:
            raise ForbiddenError("본인 또는 권한이 없는 교회의 계정은 변경할 수 없습니다.")
        allowed = get_permission_breakdown(actor).effective_permissions
        previous = get_permission_breakdown(membership).effective_permissions
        desired = ({p.code for p in role.permissions} | set(request.granted_permissions)) - set(request.denied_permissions)
        if not (previous | desired) <= allowed:
            raise ForbiddenError("본인이 가진 권한 범위에서만 지정하거나 변경할 수 있습니다.")
        if approve and "permission.manage" not in allowed and (
            not role.is_system or role.code != "member" or request.granted_permissions
        ):
            raise ForbiddenError("권한 관리자는 추가 역할을 지정할 수 있습니다.")
        if isinstance(request, AdminAccountRequest) and not desired.intersection(ADMIN_MENU_CODES):
            raise RequestValidationError("관리 메뉴 권한을 하나 이상 선택해주세요.")
        # Flush delete-orphans before constructing replacements. Otherwise a
        # transient override linked to a persistent Permission can be observed
        # by the DELETE-triggered flush before it has joined this Session.
        self.memberships.clear_overrides(membership)
        overrides = [
            MembershipPermissionOverride(
                membership=membership,
                permission=permissions[code],
                effect=effect,
            )
            for effect, codes in (
                (PermissionEffect.GRANT, request.granted_permissions),
                (PermissionEffect.DENY, request.denied_permissions),
            )
            for code in codes
        ]
        self.memberships.add_overrides(overrides)
        membership.role_id = role.id
        membership.role = role
        if approve:
            membership.status = MembershipStatus.APPROVED
            membership.approved_at = datetime.now(UTC)
            membership.rejected_at = None
            publish(self.session, "approval", membership)
        elif actor := self.session.info.get("admin_actor"):
            self.session.add(AdminEvent(church_id=membership.church_id, actor_id=actor,
                resource="church_memberships", target_id=membership.id, action="관리자 등록" if isinstance(request, AdminAccountRequest) else "회원 권한 변경"))
        self.session.commit()
        return self._management_response(membership, get_permission_breakdown(membership))

    @staticmethod
    def _breakdown_response(breakdown: PermissionBreakdown) -> PermissionBreakdownResponse:
        return PermissionBreakdownResponse(
            role_permissions=sorted(breakdown.role_permissions),
            granted_permissions=sorted(breakdown.granted_permissions),
            denied_permissions=sorted(breakdown.denied_permissions),
            effective_permissions=sorted(breakdown.effective_permissions),
        )

    def _membership_response(
        self, membership: ChurchMembership, breakdown: PermissionBreakdown
    ) -> MembershipResponse:
        from app.models.operations import WebBroadcast
        rights = breakdown.effective_permissions.copy()
        if self.session.get(WebBroadcast, membership.church_id):
            rights.discard("live.manage")
        return MembershipResponse(
            membership_id=membership.id,
            church=ChurchResponse.model_validate(membership.church),
            status=membership.access_status,
            role=(RoleSummary(id=0, code="platform_admin", name="최상위 관리자", is_system=True)
                  if membership.user.is_platform_admin else self._role_summary(membership.role)),
            requested_at=membership.requested_at,
            approved_at=membership.approved_at,
            effective_permissions=sorted(rights),
        )

    def _management_response(
        self, membership: ChurchMembership, breakdown: PermissionBreakdown
    ) -> MembershipManagementResponse:
        return MembershipManagementResponse(
            **self._membership_response(membership, breakdown).model_dump(),
            role_permissions=sorted(breakdown.role_permissions),
            granted_permissions=sorted(breakdown.granted_permissions),
            denied_permissions=sorted(breakdown.denied_permissions),
        )

    @staticmethod
    def _role_summary(role: Role | None) -> RoleSummary | None:
        if role is None:
            return None
        return RoleSummary(id=role.id, code=role.code, name=role.name, is_system=role.is_system)
