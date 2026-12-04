import time

from app.core.database import get_session_factory
from app.services.push import Sender, configured, deliver_one


def main():
    platforms = [p for p in ("ios", "android") if configured(p)]
    if not platforms:
        raise SystemExit("푸시 발송 설정이 없습니다. 알림함은 계속 사용할 수 있습니다.")
    sender = Sender()
    while True:
        with get_session_factory()() as session:
            result = deliver_one(session, sender, platforms)
        if result:
            print("push", result, flush=True)
        else:
            time.sleep(2)


if __name__ == "__main__":
    main()
