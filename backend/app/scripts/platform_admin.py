import argparse

from app.core.database import get_session_factory
from app.repositories.user_repository import UserRepository
from app.services.auth_service import normalize_email, normalize_phone
from app.services.platform_admin import set_platform_admin


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["grant", "revoke"])
    parser.add_argument("identifier", help="Login email or phone")
    args = parser.parse_args()
    value = args.identifier.strip()
    with get_session_factory()() as session:
        users = UserRepository(session)
        user = (users.get_by_email(normalize_email(value)) if "@" in value
                else users.get_by_phone(normalize_phone(value)))
        if user is None or (args.action == "grant" and not user.is_active):
            raise SystemExit("대상 계정을 확인해 주세요.")
        set_platform_admin(session, user, args.action == "grant")
        print(f"user_id={user.id} is_platform_admin={user.is_platform_admin}")


if __name__ == "__main__":
    main()
