from datetime import UTC, datetime, timedelta
import hashlib
import hmac
import secrets
import re

from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.exceptions import AuthenticationError, ConflictError, ForbiddenError, RequestValidationError
from app.core.security import (
    create_access_token,
    create_refresh_token,
    decode_token,
    hash_password,
    hash_refresh_token,
    verify_password,
)
from app.models.refresh_token import RefreshToken
from app.models.user import User
from app.repositories.refresh_token_repository import RefreshTokenRepository
from app.repositories.user_repository import UserRepository
from app.schemas.auth import CompleteResetRequest, IssueResetRequest
from app.schemas.auth import LoginRequest, PasswordChange, ProfileUpdate, RefreshTokenRequest, RegisterRequest, TokenResponse


def normalize_email(email: str) -> str:
    return email.strip().lower()


def normalize_phone(phone: str) -> str:
    return re.sub(r"\D", "", phone)


class AuthService:
    def __init__(self, session: Session) -> None:
        self.session = session
        self.users = UserRepository(session)
        self.refresh_tokens = RefreshTokenRepository(session)

    def register(self, request: RegisterRequest) -> User:
        email = normalize_email(str(request.email)) if request.email is not None else None
        phone = normalize_phone(request.phone) if request.phone else None
        if email and self.users.get_by_email(email):
            raise ConflictError("Email is already registered")
        if phone and self.users.get_by_phone(phone):
            raise ConflictError("Phone is already registered")

        user = User(
            name=request.name.strip(),
            email=email,
            phone=phone,
            password_hash=hash_password(request.password),
        )
        try:
            self.users.add(user)
            self.session.commit()
        except IntegrityError as exc:
            self.session.rollback()
            raise ConflictError("Email or phone is already registered") from exc
        self.session.refresh(user)
        return user

    def _confirmed_user(self, actor: User, password: str) -> User:
        version = actor.auth_version
        user = self.users.lock(actor.id)
        if user is None or not user.is_active or user.auth_version != version:
            raise AuthenticationError("다시 로그인해 주세요.")
        if not verify_password(password, user.password_hash):
            raise ForbiddenError("현재 비밀번호가 올바르지 않습니다.")
        return user

    def update_profile(self, actor: User, request: ProfileUpdate) -> User:
        user = self._confirmed_user(actor, request.current_password)
        email = normalize_email(request.email) if request.email else None
        phone = normalize_phone(request.phone) if request.phone else None
        if (request.name.strip(), email, phone) != (user.name, user.email, user.phone):
            user.clear_reset()
        if email != user.email:
            user.email_verified_at = None
        if phone != user.phone:
            user.phone_verified_at = None
        user.name, user.email, user.phone = request.name.strip(), email, phone
        try:
            self.session.commit()
        except IntegrityError as exc:
            self.session.rollback()
            raise ConflictError("이미 사용 중인 이메일 또는 휴대전화 번호입니다.") from exc
        self.session.refresh(user)
        return user

    def change_password(self, actor: User, request: PasswordChange) -> None:
        user = self._confirmed_user(actor, request.current_password)
        if request.new_password == request.current_password or not request.new_password.strip():
            raise RequestValidationError("현재와 다른 새 비밀번호를 입력해 주세요.")
        self._replace_password(user, request.new_password)

    def issue_reset(self, actor: User, request: IssueResetRequest) -> str:
        admin = self._confirmed_user(actor, request.current_password)
        if not admin.is_platform_admin:
            raise ForbiddenError("최상위 관리자만 발급할 수 있습니다.")
        user = self._find_by_identifier(request.identifier)
        if (user is None or not user.is_active or user.is_platform_admin
                or user.name.strip() != request.name.strip()):
            raise RequestValidationError("회원 정보를 확인해 주세요. 최상위 관리자는 대상에서 제외됩니다.")
        code = "".join(secrets.choice("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") for _ in range(16))
        user.reset_digest = hashlib.sha256(code.encode()).hexdigest()
        user.reset_expires_at = datetime.now(UTC) + timedelta(minutes=15)
        self.session.commit()
        return "-".join(code[i:i + 4] for i in range(0, len(code), 4))

    def complete_reset(self, request: CompleteResetRequest) -> None:
        user = self._find_by_identifier(request.identifier)
        code = request.code.strip().replace("-", "").replace(" ", "").upper()
        digest = hashlib.sha256(code.encode()).hexdigest()
        if (user is None or not user.is_active or user.is_platform_admin
                or not user.reset_digest or not user.reset_expires_at
                or user.reset_expires_at.replace(tzinfo=UTC) <= datetime.now(UTC)
                or not hmac.compare_digest(user.reset_digest, digest)):
            raise RequestValidationError("계정 또는 초기화 코드를 확인해 주세요. 만료되면 다시 발급받아 주세요.")
        if not request.new_password.strip() or verify_password(request.new_password, user.password_hash):
            raise RequestValidationError("현재와 다른 새 비밀번호를 입력해 주세요.")
        self._replace_password(user, request.new_password)

    def _replace_password(self, user: User, password: str) -> None:
        user.clear_reset()
        user.password_hash = hash_password(password)
        user.auth_version += 1
        self.session.execute(
            update(RefreshToken)
            .where(RefreshToken.user_id == user.id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=datetime.now(UTC))
        )
        self.session.commit()

    def login(self, request: LoginRequest) -> TokenResponse:
        user = self._find_by_identifier(request.identifier)
        if user is None or not user.is_active or not verify_password(request.password, user.password_hash):
            raise AuthenticationError("Invalid credentials")
        user.last_login_at = datetime.now(UTC)
        tokens = self._issue_token_pair(user)
        self.session.commit()
        return tokens

    def refresh(self, request: RefreshTokenRequest) -> TokenResponse:
        now = datetime.now(UTC)
        payload = decode_token(request.refresh_token, "refresh")
        try:
            user_id = int(payload["sub"])
        except (KeyError, TypeError, ValueError) as exc:
            raise AuthenticationError("Invalid refresh token") from exc

        user = self.users.lock(user_id)
        if user is None or not user.is_active or payload.get("auth_version", 0) != user.auth_version:
            raise AuthenticationError("Invalid refresh token")
        stored = self.refresh_tokens.get_active(hash_refresh_token(request.refresh_token), now)
        if stored is None or stored.user_id != user_id:
            raise AuthenticationError("Invalid refresh token")

        self.refresh_tokens.revoke(stored, now)
        tokens = self._issue_token_pair(user)
        self.session.commit()
        return tokens

    def _find_by_identifier(self, identifier: str) -> User | None:
        normalized = identifier.strip()
        if "@" in normalized:
            match = User.email == normalize_email(normalized)
        else:
            phone = normalize_phone(normalized)
            if not phone:
                return None
            match = User.phone == phone
        return self.session.scalar(
            select(User).where(match).with_for_update().execution_options(populate_existing=True)
        )

    def _issue_token_pair(self, user: User) -> TokenResponse:
        user_id = user.id
        access_token = create_access_token(user_id, auth_version=user.auth_version)
        refresh_token = create_refresh_token(user_id, auth_version=user.auth_version)
        refresh_payload = decode_token(refresh_token, "refresh")
        expires_at = datetime.fromtimestamp(refresh_payload["exp"], tz=UTC)
        self.refresh_tokens.add(
            RefreshToken(
                user_id=user_id,
                token_hash=hash_refresh_token(refresh_token),
                expires_at=expires_at,
            )
        )
        return TokenResponse(access_token=access_token, refresh_token=refresh_token)
