from fastapi import APIRouter

from app.dependencies.auth import CurrentUser, DatabaseSession
from app.schemas.auth import PasswordChange, ProfileUpdate
from app.services.auth_service import AuthService
from app.schemas.membership import MembershipResponse
from app.schemas.user import UserResponse
from app.services.display_names import profile
from app.services.membership_service import MembershipService

router = APIRouter()


@router.get("/me", response_model=UserResponse)
def get_me(current_user: CurrentUser, session: DatabaseSession) -> UserResponse:
    return profile(session, current_user)


@router.get("/me/memberships", response_model=list[MembershipResponse])
def get_my_memberships(
    current_user: CurrentUser,
    session: DatabaseSession,
) -> list[MembershipResponse]:
    return MembershipService(session).list_my_memberships(current_user.id)



@router.put("/me")
def update_profile(request: ProfileUpdate, current_user: CurrentUser, session: DatabaseSession) -> UserResponse:
    return profile(session, AuthService(session).update_profile(current_user, request))


@router.put("/me/password", status_code=204)
def change_password(request: PasswordChange, current_user: CurrentUser, session: DatabaseSession) -> None:
    AuthService(session).change_password(current_user, request)
