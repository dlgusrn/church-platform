from fastapi import APIRouter, Query, status

from app.dependencies.auth import CurrentUser, DatabaseSession
from app.dependencies.permissions import (
    MemberManagePermission,
    MemberViewPermission,
    PermissionManagePermission,
    RoleViewPermission,
)
from app.schemas.church import ChurchDetail, ChurchProfile, ChurchResponse
from app.schemas.membership import (
    AdminAccountRequest,
    ApprovedMembershipResponse,
    MembershipManagementResponse,
    MembershipPermissionUpdateRequest,
    MembershipResponse,
    PendingMembershipResponse,
)
from app.schemas.role import RoleResponse, RoleWrite
from app.services.church_service import ChurchService
from app.services.membership_service import MembershipService
from app.services.role_service import RoleService
from app.services import operations
from app.services.authorization_service import AuthorizationService

router = APIRouter()


@router.get("", response_model=list[ChurchResponse])
def list_churches(current_user: CurrentUser, session: DatabaseSession) -> list[ChurchResponse]:
    return ChurchService(session).list_churches()


@router.post(
    "/{church_id}/memberships",
    response_model=MembershipResponse,
    status_code=status.HTTP_201_CREATED,
)
def request_membership(
    church_id: int,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> MembershipResponse:
    return MembershipService(session).request_membership(current_user.id, church_id)


@router.get("/{church_id}/memberships/approved")
def list_approved_memberships(
    church_id: int,
    _permission: MemberViewPermission,
    session: DatabaseSession,
    q: str = Query("", max_length=150),
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
    admins_only: bool = False,
) -> list[ApprovedMembershipResponse]:
    return MembershipService(session).list_approved(church_id, q, offset, limit, admins_only)


@router.get(
    "/{church_id}/memberships/pending",
    response_model=list[PendingMembershipResponse],
)
def list_pending_memberships(
    church_id: int,
    _permission: MemberViewPermission,
    session: DatabaseSession,
) -> list[PendingMembershipResponse]:
    return MembershipService(session).list_pending(church_id)


@router.post(
    "/{church_id}/memberships/{membership_id}/approve",
    response_model=MembershipManagementResponse,
)
def approve_membership(
    church_id: int,
    membership_id: int,
    request: MembershipPermissionUpdateRequest,
    _permission: MemberManagePermission,
    session: DatabaseSession,
) -> MembershipManagementResponse:
    return MembershipService(session).approve(church_id, membership_id, request)


@router.post(
    "/{church_id}/memberships/{membership_id}/reject",
    response_model=MembershipResponse,
)
def reject_membership(
    church_id: int,
    membership_id: int,
    _permission: MemberManagePermission,
    session: DatabaseSession,
) -> MembershipResponse:
    return MembershipService(session).reject(church_id, membership_id)


@router.post("/{church_id}/memberships/{membership_id}/remove")
def remove_membership(
    church_id: int,
    membership_id: int,
    current_user: CurrentUser,
    _permission: MemberManagePermission,
    session: DatabaseSession,
) -> dict[str, bool]:
    MembershipService(session).remove(church_id, membership_id, current_user.id)
    return {"removed": True}


@router.patch(
    "/{church_id}/memberships/{membership_id}/permissions",
    response_model=MembershipManagementResponse,
)
def update_membership_permissions(
    church_id: int,
    membership_id: int,
    request: MembershipPermissionUpdateRequest,
    _permission: PermissionManagePermission,
    session: DatabaseSession,
) -> MembershipManagementResponse:
    return MembershipService(session).update_permissions(church_id, membership_id, request)


@router.get("/{church_id}/roles", response_model=list[RoleResponse])
def list_roles(
    church_id: int,
    _permission: RoleViewPermission,
    session: DatabaseSession,
) -> list[RoleResponse]:
    return ChurchService(session).list_roles(church_id)


@router.post("/{church_id}/roles", status_code=status.HTTP_201_CREATED)
def create_role(
    church_id: int,
    request: RoleWrite,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> RoleResponse:
    return RoleService(session, church_id, current_user.id).save(request)


@router.put("/{church_id}/roles/{role_id}")
def update_role(
    church_id: int,
    role_id: int,
    request: RoleWrite,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> RoleResponse:
    return RoleService(session, church_id, current_user.id).save(request, role_id)


@router.delete("/{church_id}/roles/{role_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_role(
    church_id: int,
    role_id: int,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> None:
    RoleService(session, church_id, current_user.id).delete(role_id)


@router.get("/{church_id}")
def church_detail(church_id: int, current_user: CurrentUser, session: DatabaseSession) -> ChurchDetail:
    return ChurchService(session).detail(church_id, current_user.id)


@router.put("/{church_id}")
def update_church(
    church_id: int, request: ChurchProfile, current_user: CurrentUser, session: DatabaseSession,
) -> ChurchResponse:
    return ChurchService(session).save_profile(church_id, current_user.id, request, create=False)


@router.post("/{church_id}/registrations", status_code=status.HTTP_201_CREATED)
def register_church(
    church_id: int, request: ChurchProfile, current_user: CurrentUser, session: DatabaseSession,
) -> ChurchResponse:
    return ChurchService(session).save_profile(church_id, current_user.id, request, create=True)


@router.get("/{church_id}/dashboard")
def dashboard(church_id: int, current_user: CurrentUser, session: DatabaseSession):
    return operations.dashboard(session, church_id, current_user.id)


@router.get("/{church_id}/admin-events")
def admin_events(church_id: int, current_user: CurrentUser, session: DatabaseSession):
    AuthorizationService(session).require_church_permission(
        user_id=current_user.id, church_id=church_id, permission_code="church.manage")
    return operations.history(session, church_id)


@router.post("/{church_id}/administrators", status_code=status.HTTP_201_CREATED)
def create_administrator(
    church_id: int, request: AdminAccountRequest, session: DatabaseSession,
    _manage: PermissionManagePermission, _members: MemberViewPermission,
    _roles: RoleViewPermission,
) -> MembershipManagementResponse:
    return MembershipService(session).create_admin(church_id, request)
