import os
import time
from datetime import timedelta
from pathlib import Path

import httpx
import jwt
from sqlalchemy import select

from app.models.notification import Delivery, Notification, PushDevice
from app.models.user import User
from app.services.notifications import now, recipients


def configured(platform):
    if os.getenv("PUSH_ENABLED") != "1":
        return False
    if platform == "ios":
        return bool(os.getenv("APNS_TEAM_ID") and os.getenv("APNS_KEY_ID")
                    and Path(os.getenv("APNS_KEY_FILE", "")).is_file()
                    and os.getenv("APNS_ENV") in {"sandbox", "production"})
    return bool(os.getenv("FCM_PROJECT_ID") and Path(os.getenv("GOOGLE_APPLICATION_CREDENTIALS", "")).is_file())


class Sender:
    def __init__(self):
        self.client = httpx.Client(http2=True, timeout=8)
        self.apple = None
        self.apple_at = 0
        self.google = None

    def send(self, device, title, body):
        if device.platform == "ios":
            stamp = int(time.time())
            if not self.apple or stamp - self.apple_at >= 3000:
                self.apple = jwt.encode({"iss": os.environ["APNS_TEAM_ID"], "iat": stamp},
                    Path(os.environ["APNS_KEY_FILE"]).read_bytes(), algorithm="ES256",
                    headers={"kid": os.environ["APNS_KEY_ID"]})
                self.apple_at = stamp
            host = "api.sandbox.push.apple.com" if os.environ["APNS_ENV"] == "sandbox" else "api.push.apple.com"
            response = self.client.post(f"https://{host}/3/device/{device.token}", headers={
                "authorization": "bearer " + self.apple, "apns-push-type": "alert",
                "apns-topic": os.getenv("APNS_TOPIC", "kr.churchapp.churchApp"),
                "apns-expiration": str(stamp + 600),
            }, json={"aps": {"alert": {"title": title, "body": body}, "sound": "default"}})
            if response.status_code == 410:
                return "invalid"
        else:
            import google.auth
            from google.auth.transport.requests import Request
            if self.google is None:
                self.google, _ = google.auth.default(scopes=["https://www.googleapis.com/auth/firebase.messaging"])
            if not self.google.valid:
                self.google.refresh(Request())
            project = os.environ["FCM_PROJECT_ID"]
            response = self.client.post(f"https://fcm.googleapis.com/v1/projects/{project}/messages:send",
                headers={"Authorization": "Bearer " + self.google.token},
                json={"message": {"token": device.token, "notification": {"title": title, "body": body},
                                  "android": {"ttl": "600s", "priority": "high"}}})
            if response.status_code == 404 and any(
                d.get("errorCode") == "UNREGISTERED" for d in response.json().get("error", {}).get("details", [])
            ):
                return "invalid"
        return "sent" if response.is_success else "retry"


def deliver_one(session, sender, platforms):
    stamp = now()
    job = session.scalar(select(Delivery).join(PushDevice).where(
        Delivery.due <= stamp, PushDevice.platform.in_(platforms)
    ).order_by(Delivery.due).limit(1).with_for_update(skip_locked=True))
    if not job:
        return None
    item = session.get(Notification, job.notification_id)
    device = session.get(PushDevice, job.device_id)
    user = session.get(User, device.user_id)
    result = "skipped"
    ttl = timedelta(minutes=10) if item.kind == "live" else timedelta(hours=24)
    if (user.is_active and user.id == item.user_id and user.auth_version == device.auth_version
            and stamp - item.created_at < ttl):
        newer = item.kind == "live" and session.scalar(select(Notification.id).where(
            Notification.user_id == user.id, Notification.kind == "live",
            Notification.source_id == item.source_id, Notification.id > item.id).limit(1))
        data = None if newer else recipients(session, item.kind, item.source_id, user.id, sending=True).get(user.id)
        if data:
            try:
                # Keep notice contents off lock screens.
                result = sender.send(device, data["church"], data["title"])
            except Exception:
                result = "retry"
    if result == "retry" and job.attempts < 4:
        job.due = stamp + timedelta(seconds=15 * 2 ** job.attempts)
        job.attempts += 1
    else:
        session.delete(job)
        if result == "invalid":
            session.delete(device)
        if result == "retry":
            result = "failed"
    session.commit()
    return result
