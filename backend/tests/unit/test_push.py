import json
import time
from types import SimpleNamespace

import httpx
import pytest

from app.services.push import Sender, configured


def test_disabled_by_default(monkeypatch):
    monkeypatch.delenv("PUSH_ENABLED", raising=False)
    assert not configured("ios") and not configured("android")


@pytest.mark.parametrize("platform,status,outcome", [
    ("ios", 200, "sent"), ("ios", 410, "invalid"), ("ios", 503, "retry"),
    ("android", 200, "sent"), ("android", 404, "invalid"), ("android", 429, "retry"),
])
def test_provider_payload_without_network(monkeypatch, platform, status, outcome):
    if platform == "android":
        pytest.importorskip("google.auth.transport.requests")
    monkeypatch.setenv("APNS_ENV", "sandbox")
    monkeypatch.setenv("FCM_PROJECT_ID", "test-project")

    def transport(request):
        data = json.loads(request.content)
        if platform == "ios":
            assert request.url.host == "api.sandbox.push.apple.com"
            assert request.headers["apns-push-type"] == "alert"
            alert = data["aps"]["alert"]
        else:
            assert request.url.host == "fcm.googleapis.com"
            assert data["message"]["token"] == "test-device"
            alert = data["message"]["notification"]
        assert alert == {"title": "교회", "body": "가입 승인"}
        return httpx.Response(status, json={"error": {"details": [{"errorCode": "UNREGISTERED"}]}})

    sender = Sender.__new__(Sender)
    sender.apple, sender.apple_at = "test", int(time.time())
    sender.google = SimpleNamespace(valid=True, token="test")
    with httpx.Client(transport=httpx.MockTransport(transport)) as client:
        sender.client = client
        device = SimpleNamespace(platform=platform, token="test-device")
        assert sender.send(device, "교회", "가입 승인") == outcome
