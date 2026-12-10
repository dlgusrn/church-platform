from typing import Annotated

from datetime import UTC, datetime
import re
from urllib.parse import urlsplit

from fastapi import APIRouter, Depends, Request, Response, status

from app.core.config import get_settings
from app.core.exceptions import AuthenticationError, ForbiddenError
from app.core.security import hash_refresh_token
from sqlalchemy.orm import Session

from app.dependencies.auth import CurrentUser
from app.schemas.auth import CompleteResetRequest, IssueResetRequest
from app.core.database import get_db
from app.schemas.auth import LoginRequest, RefreshTokenRequest, RegisterRequest, TokenResponse
from app.schemas.user import UserResponse
from app.services.display_names import profile
from app.services.auth_service import AuthService

router = APIRouter()
DatabaseSession = Annotated[Session, Depends(get_db)]


@router.post("/register", response_model=UserResponse, status_code=status.HTTP_201_CREATED)
def register(request: RegisterRequest, session: DatabaseSession) -> UserResponse:
    return profile(session, AuthService(session).register(request))


@router.post("/login", response_model=TokenResponse)
def login(request: LoginRequest, session: DatabaseSession) -> TokenResponse:
    return AuthService(session).login(request)


@router.post("/refresh", response_model=TokenResponse)
def refresh(request: RefreshTokenRequest, session: DatabaseSession) -> TokenResponse:
    return AuthService(session).refresh(request)


@router.post("/password-reset/issue")
def issue_reset(request: IssueResetRequest, actor: CurrentUser, session: DatabaseSession,
                response: Response) -> dict[str, str]:
    response.headers["Cache-Control"] = "no-store"
    return {"code": AuthService(session).issue_reset(actor, request)}


@router.post("/password-reset/complete")
def complete_reset(request: CompleteResetRequest, session: DatabaseSession) -> dict[str, bool]:
    AuthService(session).complete_reset(request)
    return {"changed": True}


# Each tab has its own rotating refresh cookie so separate admin logins cannot
# silently switch accounts. Only the short-lived access token reaches JS.
_ADMIN_PATH = "/api/v1/auth/admin"


def _admin_cookie(request: Request) -> str:
    tab = request.headers.get("x-admin-tab", "")
    origin = urlsplit(request.headers.get("origin", ""))
    if (not re.fullmatch(r"[a-f0-9]{32}", tab)
            or origin.netloc != request.headers.get("host")
            or origin.scheme != request.url.scheme):
        raise ForbiddenError("관리자 접속 주소를 확인해주세요.")
    return "church_admin_" + tab


def _admin_tokens(response: Response, name: str, pair: TokenResponse) -> dict[str, str]:
    response.headers["Cache-Control"] = "no-store"
    response.set_cookie(name, pair.refresh_token, path=_ADMIN_PATH, httponly=True,
                        secure=get_settings().app_env.lower() not in {"development", "test"}, samesite="strict")
    return {"access_token": pair.access_token}


@router.post("/admin/login")
def admin_login(body: LoginRequest, request: Request, response: Response, session: DatabaseSession):
    name = _admin_cookie(request)
    return _admin_tokens(response, name, AuthService(session).login(body))


@router.post("/admin/refresh")
def admin_refresh(request: Request, response: Response, session: DatabaseSession):
    name = _admin_cookie(request)
    token = request.cookies.get(name)
    if not token:
        raise AuthenticationError("로그인이 필요합니다.")
    pair = AuthService(session).refresh(RefreshTokenRequest(refresh_token=token))
    return _admin_tokens(response, name, pair)


@router.post("/admin/logout")
def admin_logout(request: Request, response: Response, session: DatabaseSession):
    name = _admin_cookie(request)
    token = request.cookies.get(name)
    if token:
        repo = AuthService(session).refresh_tokens
        now = datetime.now(UTC)
        stored = repo.get_active(hash_refresh_token(token), now)
        if stored:
            repo.revoke(stored, now)
            session.commit()
    response.delete_cookie(name, path=_ADMIN_PATH, httponly=True,
                           secure=get_settings().app_env.lower() not in {"development", "test"}, samesite="strict")
    response.headers["Cache-Control"] = "no-store"
    return {"ok": True}
