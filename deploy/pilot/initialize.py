"""Run interactively before publishing the pilot host."""
from getpass import getpass
from sqlalchemy import select
from app.core.database import get_session_factory
from app.core.security import hash_password
from app.models.church import Church
from app.models.user import User
from app.schemas.auth import RegisterRequest
from app.services.platform_admin import set_platform_admin


def main():
    with get_session_factory()() as db:
        if db.scalar(select(User.id).limit(1)) or db.scalar(select(Church.id).limit(1)):
            raise SystemExit("이미 데이터가 있습니다. 기존 계정의 권한은 변경하지 않았습니다.")
        email = input("최상위 관리자 이메일: ")
        name = input("관리자 이름: ")
        password = getpass("새 비밀번호 (12자 이상): ")
        if len(password) < 12 or password != getpass("비밀번호 확인: "):
            raise SystemExit("길이 또는 비밀번호 확인을 다시 확인하세요.")
        try:
            account = RegisterRequest(email=email, name=name, password=password)
        except ValueError:
            raise SystemExit("관리자 입력값을 확인하세요.") from None
        user = User(email=account.email.lower(), name=account.name.strip(),
                    password_hash=hash_password(password))
        db.add_all([user, Church(name="하늘문교회", code="skygate"),
                    Church(name="브엘성회", code="beel")])
        db.flush()
        set_platform_admin(db, user, True)
        print("두 교회와 최상위 관리자 등록 완료")


if __name__ == "__main__":
    main()
