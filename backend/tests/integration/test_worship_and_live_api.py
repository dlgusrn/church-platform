from collections.abc import Iterator
from dataclasses import dataclass
from datetime import UTC, date, datetime, timedelta
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.security import create_access_token
from app.main import app
from app.models.church import Church
from app.models.enums import MembershipStatus, PermissionEffect
from app.models.membership import ChurchMembership
from app.models.notice import Notice
from app.models.permission import Permission
from app.models.permission_override import MembershipPermissionOverride
from app.models.role import Role
from app.models.user import User
from app.scripts.seed_permissions import seed_permissions_and_roles

pytestmark = pytest.mark.integration


@dataclass
class LiveScenario:
    church: Church
    other_church: Church
    admin: User
    member: User

    def headers(self, user: User) -> dict[str, str]:
        return {"Authorization": f"Bearer {create_access_token(user.id)}"}


@pytest.fixture
def client(mysql_session: Session) -> Iterator[TestClient]:
    def override_database() -> Iterator[Session]:
        yield mysql_session

    app.dependency_overrides[get_db] = override_database
    with TestClient(app) as test_client:
        yield test_client
    app.dependency_overrides.clear()


@pytest.fixture
def live_scenario(mysql_session: Session) -> LiveScenario:
    seed_permissions_and_roles(mysql_session)
    suffix = uuid4().hex
    church = Church(name="교회 A", code=f"live-a-{suffix}")
    other_church = Church(name="교회 B", code=f"live-b-{suffix}")
    admin = User(
        name="관리자", email=f"live-admin-{suffix}@example.com", password_hash="hash"
    )
    member = User(
        name="성도", email=f"live-member-{suffix}@example.com", password_hash="hash"
    )
    mysql_session.add_all([church, other_church, admin, member])
    mysql_session.flush()
    roles = {
        role.code: role
        for role in mysql_session.scalars(
            select(Role).where(Role.church_id.is_(None))
        ).all()
    }
    now = datetime.now(UTC)
    mysql_session.add_all(
        [
            ChurchMembership(
                user_id=admin.id,
                church_id=church.id,
                status=MembershipStatus.APPROVED,
                role_id=roles["admin"].id,
                requested_at=now,
                approved_at=now,
            ),
            ChurchMembership(
                user_id=member.id,
                church_id=church.id,
                status=MembershipStatus.APPROVED,
                role_id=roles["member"].id,
                requested_at=now,
                approved_at=now,
            ),
        ]
    )
    mysql_session.commit()
    return LiveScenario(church, other_church, admin, member)


def create_schedule(client: TestClient, scenario: LiveScenario) -> dict:
    response = client.post(
        f"/api/v1/churches/{scenario.church.id}/worship-schedules",
        headers=scenario.headers(scenario.admin),
        json={
            "title": "낮예배",
            "day_label": "수요일",
            "time": "11:00:00",
            "display_order": 1,
            "is_active": True,
        },
    )
    assert response.status_code == 201, response.text
    return response.json()


def test_schedule_crud_inactive_permissions_and_church_scope(
    client: TestClient, live_scenario: LiveScenario
) -> None:
    schedule = create_schedule(client, live_scenario)
    url = f"/api/v1/churches/{live_scenario.church.id}/worship-schedules"
    listed = client.get(url, headers=live_scenario.headers(live_scenario.admin))
    assert [item["id"] for item in listed.json()] == [schedule["id"]]
    member_active = client.get(
        url, headers=live_scenario.headers(live_scenario.member)
    )
    assert member_active.status_code == 200
    assert [item["id"] for item in member_active.json()] == [schedule["id"]]

    updated = client.patch(
        f"{url}/{schedule['id']}",
        headers=live_scenario.headers(live_scenario.admin),
        json={"title": "수요예배", "is_active": False, "display_order": 3},
    )
    assert updated.status_code == 200
    assert updated.json()["title"] == "수요예배"
    assert client.get(url, headers=live_scenario.headers(live_scenario.admin)).json() == []
    inactive = client.get(
        f"{url}?include_inactive=true",
        headers=live_scenario.headers(live_scenario.admin),
    )
    assert [item["id"] for item in inactive.json()] == [schedule["id"]]
    member_after_inactive = client.get(
        url, headers=live_scenario.headers(live_scenario.member)
    )
    assert member_after_inactive.status_code == 200
    assert member_after_inactive.json() == []
    assert client.get(
        f"{url}?include_inactive=true",
        headers=live_scenario.headers(live_scenario.member),
    ).status_code == 403
    assert client.post(
        url,
        headers=live_scenario.headers(live_scenario.member),
        json={
            "title": "금요예배",
            "day_label": "금요일",
            "time": "20:00:00",
        },
    ).status_code == 403
    assert client.get(
        f"/api/v1/churches/{live_scenario.other_church.id}/worship-schedules",
        headers=live_scenario.headers(live_scenario.admin),
    ).status_code == 403


def test_live_create_update_titles_and_validation(
    client: TestClient, live_scenario: LiveScenario
) -> None:
    url = f"/api/v1/churches/{live_scenario.church.id}/live-broadcasts"
    created = client.post(
        url,
        headers=live_scenario.headers(live_scenario.admin),
        json={
            "worship_type": "day",
            "broadcast_date": "2026-09-02",
            "youtube_url": "https://www.youtube.com/watch?v=example",
            "status": "scheduled",
        },
    )
    assert created.status_code == 201, created.text
    assert created.json()["display_title"] == "2026년 09월 02일(수) 낮예배"

    updated = client.patch(
        f"{url}/{created.json()['id']}",
        headers=live_scenario.headers(live_scenario.admin),
        json={"title_override": "특별 제목", "status": "live"},
    )
    assert updated.status_code == 200, updated.text
    assert updated.json()["display_title"] == "특별 제목"
    assert updated.json()["started_at"] is not None

    custom_without_name = client.post(
        url,
        headers=live_scenario.headers(live_scenario.admin),
        json={
            "worship_type": "custom",
            "broadcast_date": "2026-09-02",
            "youtube_url": "https://youtu.be/example",
        },
    )
    assert custom_without_name.status_code == 422
    invalid_url = client.post(
        url,
        headers=live_scenario.headers(live_scenario.admin),
        json={
            "broadcast_date": "2026-09-02",
            "worship_type": "special",
            "title_override": "특별 방송",
            "youtube_url": "not-a-url",
        },
    )
    assert invalid_url.status_code == 422


def test_current_live_returns_only_live_status_and_isolated_by_church(
    client: TestClient, live_scenario: LiveScenario
) -> None:
    url = f"/api/v1/churches/{live_scenario.church.id}/live-broadcasts"
    headers = live_scenario.headers(live_scenario.admin)
    tomorrow = (date.today() + timedelta(days=1)).isoformat()
    first = client.post(
        url,
        headers=headers,
        json={
            "worship_type": "day",
            "broadcast_date": tomorrow,
            "youtube_url": "https://youtu.be/first",
        },
    ).json()
    past = client.post(
        url,
        headers=headers,
        json={
            "worship_type": "special",
            "title_override": "지난 예정 방송",
            "broadcast_date": (date.today() - timedelta(days=1)).isoformat(),
            "youtube_url": "https://youtu.be/past-scheduled",
        },
    )
    assert past.status_code == 201, past.text
    second = client.post(
        url,
        headers=headers,
        json={
            "worship_type": "day",
            "broadcast_date": tomorrow,
            "youtube_url": "https://youtu.be/second",
        },
    ).json()
    current_url = f"{url}/current"
    # Scheduled broadcasts, even future ones, are not a current LIVE fallback.
    assert client.get(current_url, headers=headers).json() is None

    live = client.post(
        url,
        headers=headers,
        json={
            "worship_type": "special",
            "title_override": "현재 생방송",
            "started_at": "2020-01-01T00:00:00Z",
            "broadcast_date": date.today().isoformat(),
            "youtube_url": "https://youtu.be/live",
            "status": "live",
        },
    ).json()
    assert client.get(current_url, headers=headers).json()["id"] == live["id"]
    client.patch(f"{url}/{live['id']}", headers=headers, json={"status": "ended"})
    assert client.get(current_url, headers=headers).json() is None
    restarted = client.patch(
        f"{url}/{live['id']}", headers=headers, json={"status": "live"}
    )
    assert restarted.status_code == 200, restarted.text
    data = restarted.json()
    assert data["started_at"] != live["started_at"]
    assert data["ended_at"] is None
    assert data["youtube_url"] == live["youtube_url"]
    assert data["display_title"] == live["display_title"]
    assert client.get(current_url, headers=headers).json()["id"] == live["id"]
    assert second["id"] != first["id"]

    assert client.get(
        f"/api/v1/churches/{live_scenario.other_church.id}/live-broadcasts/current",
        headers=headers,
    ).status_code == 403
    assert client.get(
        f"/api/v1/churches/{live_scenario.other_church.id}/live-broadcasts",
        headers=headers,
    ).status_code == 403


def test_live_manage_permission_seed_and_authorization(
    client: TestClient, mysql_session: Session, live_scenario: LiveScenario
) -> None:
    permission = mysql_session.scalar(
        select(Permission).where(Permission.code == "live.manage")
    )
    assert permission is not None
    url = f"/api/v1/churches/{live_scenario.church.id}/live-broadcasts"
    assert client.get(
        url, headers=live_scenario.headers(live_scenario.member)
    ).status_code == 403
    assert client.get(
        f"{url}/current", headers=live_scenario.headers(live_scenario.member)
    ).status_code == 200


def test_notice_crud_sorting_permissions_isolation_and_server_author(
    client: TestClient, mysql_session: Session, live_scenario: LiveScenario
) -> None:
    scenario = live_scenario
    url = f"/api/v1/churches/{scenario.church.id}/notices"
    admin_headers = scenario.headers(scenario.admin)
    member_headers = scenario.headers(scenario.member)

    for method, path, payload in (
        ("post", url, {"title": "공지", "content": "내용"}),
        ("patch", f"{url}/999999", {"title": "수정"}),
        ("delete", f"{url}/999999", None),
    ):
        request = getattr(client, method)
        response = (
            request(path, headers=member_headers)
            if payload is None
            else request(path, headers=member_headers, json=payload)
        )
        assert response.status_code == 403

    blank_title = client.post(
        url, headers=admin_headers, json={"title": "   ", "content": "내용"}
    )
    blank_content = client.post(
        url, headers=admin_headers, json={"title": "제목", "content": "\n\t"}
    )
    assert blank_title.status_code == 422
    assert blank_content.status_code == 422

    spoofed_author = client.post(
        url,
        headers=admin_headers,
        json={
            "title": "일반 공지",
            "content": "첫 공지 내용",
            "author_membership_id": 999999,
        },
    )
    assert spoofed_author.status_code == 422
    created = client.post(
        url,
        headers=admin_headers,
        json={"title": "일반 공지", "content": "첫 공지 내용"},
    )
    assert created.status_code == 201, created.text
    created_json = created.json()
    author_membership = mysql_session.scalar(
        select(ChurchMembership).where(
            ChurchMembership.user_id == scenario.admin.id,
            ChurchMembership.church_id == scenario.church.id,
        )
    )
    assert client.get(url, headers=member_headers).status_code == 200
    assert client.get(f"{url}/{created_json['id']}", headers=member_headers).status_code == 200
    stored = mysql_session.get(Notice, created_json["id"])
    assert author_membership is not None
    assert stored is not None
    assert stored.author_membership_id == author_membership.id

    pinned = client.post(
        url,
        headers=admin_headers,
        json={"title": "고정 공지", "content": "고정 내용", "is_pinned": True},
    )
    assert pinned.status_code == 201, pinned.text
    newer_regular = client.post(
        url,
        headers=admin_headers,
        json={"title": "새 일반 공지", "content": "새 일반 내용"},
    )
    assert newer_regular.status_code == 201, newer_regular.text
    mysql_session.get(Notice, created_json["id"]).published_at = datetime(2026, 1, 1, tzinfo=UTC)
    mysql_session.get(Notice, pinned.json()["id"]).published_at = datetime(2025, 1, 1, tzinfo=UTC)
    mysql_session.get(Notice, newer_regular.json()["id"]).published_at = datetime(
        2027, 1, 1, tzinfo=UTC
    )
    mysql_session.commit()

    listed = client.get(url, headers=admin_headers)
    assert listed.status_code == 200
    assert [item["id"] for item in listed.json()] == [
        pinned.json()["id"],
        newer_regular.json()["id"],
        created_json["id"],
    ]
    detail = client.get(f"{url}/{created_json['id']}", headers=admin_headers)
    assert detail.status_code == 200
    assert detail.json()["content"] == "첫 공지 내용"

    forbidden_update_fields = client.patch(
        f"{url}/{created_json['id']}",
        headers=admin_headers,
        json={"title": "수정 공지", "is_pinned": True, "church_id": scenario.other_church.id},
    )
    assert forbidden_update_fields.status_code == 422
    updated = client.patch(
        f"{url}/{created_json['id']}",
        headers=admin_headers,
        json={"title": "수정 공지", "is_pinned": True},
    )
    assert updated.status_code == 200
    assert updated.json()["title"] == "수정 공지"
    assert updated.json()["church_id"] == scenario.church.id
    assert client.delete(f"{url}/{created_json['id']}", headers=admin_headers).status_code == 204
    assert client.get(f"{url}/{created_json['id']}", headers=admin_headers).status_code == 404

    other_url = f"/api/v1/churches/{scenario.other_church.id}/notices/{pinned.json()['id']}"
    assert client.get(other_url, headers=admin_headers).status_code == 403

    notice_view = mysql_session.scalar(
        select(Permission).where(Permission.code == "notice.view")
    )
    assert notice_view is not None
    mysql_session.add(
        MembershipPermissionOverride(
            membership_id=author_membership.id,
            permission_id=notice_view.id,
            effect=PermissionEffect.DENY,
        )
    )
    mysql_session.commit()
    assert client.get(url, headers=admin_headers).status_code == 403


def test_live_entry_password_lifecycle(
    client: TestClient, mysql_session: Session, live_scenario: LiveScenario
) -> None:
    scenario = live_scenario
    admin = scenario.headers(scenario.admin)
    member = scenario.headers(scenario.member)
    base = f"/api/v1/churches/{scenario.church.id}/live-broadcasts"
    settings = f"{base}/password"
    assert client.get(settings, headers=member).status_code == 403
    assert client.patch(settings, headers=member, json={"password": "012345"}).status_code == 403
    assert client.get(settings, headers=admin).json() == {"has_entry_password": False}
    assert client.patch(settings, headers=admin, json={"password": "012345"}).json() == {"has_entry_password": True}
    video = "https://youtu.be/example"
    created = client.post(base, headers=admin, json={
        "broadcast_date": "2026-12-04", "worship_type": "special",
        "youtube_url": video, "status": "live",
    })
    assert created.status_code == 201
    data = created.json()
    assert data["has_entry_password"] is True
    assert "entry_password" not in data and "entry_password_hash" not in data
    stored = mysql_session.get(Church, scenario.church.id)
    mysql_session.refresh(stored)
    assert stored.live_entry_password_hash and stored.live_entry_password_hash != "012345"
    url = f"{base}/{data['id']}"
    assert client.get(f"{base}/current", headers=member).json()["youtube_url"] == video

    membership = mysql_session.scalar(select(ChurchMembership).where(
        ChurchMembership.user_id == scenario.member.id,
        ChurchMembership.church_id == scenario.church.id,
    ))
    membership.status = MembershipStatus.PENDING
    mysql_session.commit()
    current = client.get(f"{base}/current", headers=member).json()
    assert current["viewer_approved"] is False
    assert current["youtube_url"] == "" and current["has_entry_password"]

    def enter(password: str):
        return client.post(f"{url}/enter", headers=member, json={"password": password})

    assert enter("12345").status_code == 422
    assert enter("999999").status_code == 403
    assert enter("012345").json() == {"youtube_url": video}
    assert client.patch(url, headers=admin, json={"title_override": "변경"}).status_code == 200
    assert enter("012345").status_code == 200
    assert client.get(f"{base}/current", headers=member).json()["stream_revision"] == current["stream_revision"]
    assert client.patch(url, headers=admin, json={"youtube_url": "https://youtu.be/replacement"}).status_code == 200
    changed = client.get(f"{base}/current", headers=member).json()
    assert changed["youtube_url"] == ""
    assert changed["stream_revision"] != current["stream_revision"]
    assert client.patch(settings, headers=admin, json={"password": "654321"}).status_code == 200
    assert enter("012345").status_code == 403
    assert enter("654321").status_code == 200
    removed = client.patch(settings, headers=admin, json={"password": None})
    assert removed.json()["has_entry_password"] is False
    assert enter("654321").status_code == 403
    client.patch(settings, headers=admin, json={"password": "654321"})
    client.patch(url, headers=admin, json={"status": "ended"})
    assert enter("654321").status_code == 404


def test_live_push_only_on_start_and_skip_ended(client, live_scenario, mysql_session):
    from app.services.push import deliver_one
    s = live_scenario
    admin = s.headers(s.admin)
    member = s.headers(s.member)
    inbox = "/api/v1/notifications"
    base = f"/api/v1/churches/{s.church.id}/live-broadcasts"
    device = dict(installation=uuid4().hex, platform="android", token=uuid4().hex)
    assert client.post(inbox + "/devices", headers=member, json=device).status_code == 200
    created = client.post(base, headers=admin, json={
        "broadcast_date": "2026-12-04", "worship_type": "special",
        "youtube_url": "https://youtu.be/example", "status": "scheduled",
    })
    path = f"{base}/{created.json()['id']}"
    assert not client.get(inbox, headers=member).json()["items"]
    for status in ["live", "live", "ended"]:
        assert client.patch(path, headers=admin, json={"status": status}).status_code == 200
    item, = client.get(inbox, headers=member).json()["items"]
    assert item["kind"] == "live"
    assert deliver_one(mysql_session, None, ["android"]) == "skipped"
    assert client.patch(path, headers=admin, json={"status": "live"}).status_code == 200
    assert len(client.get(inbox, headers=member).json()["items"]) == 2
    assert deliver_one(mysql_session, None, ["android"]) == "retry"
    client.post(inbox + "/devices/remove", headers=member, json=device)
    from app.models.notification import Delivery
    latest = client.get(inbox, headers=member).json()["items"][0]
    assert mysql_session.scalar(select(Delivery).where(Delivery.notification_id == latest["id"])) is None


def test_church_audio(client, live_scenario, mysql_session):
    from app.models.audio import Audio

    s = live_scenario
    path = f"/api/v1/churches/{s.church.id}/audio"
    admin, member = s.headers(s.admin), s.headers(s.member)
    body = {"title": " 설교 ", "url": "https://example.org/message.mp3"}
    assert client.get(path).status_code == 401
    assert client.get(path, headers=member).status_code == 403
    assert client.post(path, headers=member, json=body).status_code == 403
    for url in ["file:///tmp/a", "http://example.org/a", "https://user:pw@example.org/a", "bad"]:
        assert client.post(path, headers=admin, json=dict(body, url=url)).status_code == 422
    res = client.post(path, headers=admin, json=body)
    assert res.status_code == 201
    item = res.json()
    assert item["title"] == "설교" and not item["published"]
    target = f"{path}/{item['id']}"
    foreign = Audio(church_id=s.other_church.id, title="다른 교회", speaker="",
                    published=True, url=body["url"])
    mysql_session.add(foreign)
    membership = mysql_session.scalar(select(ChurchMembership).filter_by(user_id=s.member.id))
    membership.role_id = mysql_session.scalar(select(Role.id).filter_by(code="staff", church_id=None))
    mysql_session.commit()
    mysql_session.expire_all()
    assert client.get(path, headers=member).json() == []
    assert client.get(path+"?manage=true", headers=member).status_code == 403
    assert client.get(path+"?manage=true", headers=admin).json() == [item]
    assert client.delete(f"{path}/{foreign.id}", headers=admin).status_code == 404
    assert client.patch(target, headers=member, json=body).status_code == 403
    assert client.patch(target, headers=admin, json=dict(body, published=True)).status_code == 200
    assert [a["id"] for a in client.get(path, headers=member).json()] == [item["id"]]
    assert client.delete(target, headers=member).status_code == 403
    assert client.delete(target, headers=admin).status_code == 204
    assert client.get(path, headers=member).json() == []


def test_nas_audio_access_and_stream(client, live_scenario, mysql_session, monkeypatch):
    import httpx
    from app.services import audio_nas as nas
    from app.services.video_playback_service import VideoPlaybackService
    from app.services.video_sources.synology.client import SynologyEntry

    settings = nas.get_settings()
    for key, value in dict(synology_base_url="https://example.org", synology_username="test",
                           synology_password="test", synology_audio_root="/music",
                           synology_video_root=None).items():
        monkeypatch.setattr(settings, key, value)
    filename = "주일 설교.MP3"
    relative = "설교/" + filename

    class Files:
        def __init__(self, *args, **kwargs):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *args):
            pass

        def list_directory(self, path, *, offset, limit):
            if path == "/music":
                return [SynologyEntry("/music/설교", "설교", True),
                        SynologyEntry("/music/a.jpg", "a.jpg", False),
                        SynologyEntry("/other/a.mp3", "a.mp3", False)], 110
            assert path == "/music/설교"
            return [SynologyEntry(path + "/" + filename, filename, False)], 1

    class Download:
        async def connect(self):
            pass

        async def close(self):
            pass

        async def open_download(self, path, *, range_header, method):
            assert path == "/music/" + relative and range_header == "bytes=0-1"
            return httpx.Response(206, headers={"Content-Range": "bytes 0-1/20"},
                                  content=b"ab")

    monkeypatch.setattr(nas, "SynologyFileStationClient", Files)
    monkeypatch.setattr(VideoPlaybackService, "_download_client", lambda self: Download())
    s = live_scenario
    path = f"/api/v1/churches/{s.church.id}/audio"
    admin, member = s.headers(s.admin), s.headers(s.member)
    assert client.get(path+"/nas", headers=admin).status_code == 403
    s.admin.is_platform_admin = True
    membership = mysql_session.scalar(select(ChurchMembership).filter_by(user_id=s.member.id))
    membership.role_id = mysql_session.scalar(select(Role.id).filter_by(code="staff", church_id=None))
    mysql_session.commit()
    mysql_session.expire_all()
    assert client.get(path+"/nas", headers=admin).json() == {
        "items": [{"name": "설교", "path": "설교", "folder": True}], "next_offset": 3}
    for invalid in ["../a.mp3", "/music/a.mp3", "a.txt", "설교/../a.mp3"]:
        assert client.post(path+"/nas", headers=admin, json={"path":invalid}).status_code in (400,422)
    selection = {"path":relative}
    result = client.post(path+"/nas", headers=admin, json=selection)
    assert result.status_code == 201, result.text
    assert client.post(path+"/nas", headers=admin, json=selection).status_code == 409
    item = result.json()
    assert item["nas"] and not item["url"] and not item["published"]
    target = path + "/" + str(item["id"])
    ticket = target + "/playback-session"
    assert client.post(ticket, headers=member).status_code == 404
    edit = {"title":"말씀", "url":"", "published":True}
    assert client.patch(target, headers=admin, json=edit).status_code == 200
    assert relative not in client.get(path, headers=member).text
    token = client.post(ticket, headers=member).json()["token"]
    headers = {"X-Playback-Token":token, "Range":"bytes=0-1"}
    stream = target+"/stream"
    assert client.get(stream, headers=member).status_code == 401
    assert client.get(path+"/999999/stream", headers=headers).status_code == 401
    assert client.head(stream, headers=headers).status_code == 206
    response = client.get(stream, headers=headers)
    assert response.status_code == 206 and response.content == b"ab"
    assert response.headers["content-type"] == "audio/mpeg"
    assert client.patch(target, headers=admin, json=dict(edit,published=False)).status_code == 200
    assert client.get(stream, headers=headers).status_code == 404


def test_only_one_live_per_church(client: TestClient, live_scenario: LiveScenario):
    url = f"/api/v1/churches/{live_scenario.church.id}/live-broadcasts"
    headers = live_scenario.headers(live_scenario.admin)
    data = dict(worship_type="day", broadcast_date=date.today().isoformat(),
                youtube_url="https://youtu.be/first", status="live")
    first = client.post(url, headers=headers, json=data).json()["id"]
    data["youtube_url"] = "https://youtu.be/second"
    assert client.post(url, headers=headers, json=data).status_code == 409
    second = client.post(url, headers=headers, json=dict(data, status="scheduled")).json()["id"]

    def change(key, status):
        return client.patch(f"{url}/{key}", headers=headers, json={"status": status}).status_code

    assert change(second, "live") == 409
    assert change(first, "live") == 200
    assert change(first, "ended") == 200
    assert change(second, "live") == 200
    assert change(second, "ended") == 200
    assert client.get(f"{url}/current", headers=headers).json() is None


def test_concurrent_live_starts(migrated_test_database: str):
    from concurrent.futures import ThreadPoolExecutor
    from threading import Barrier

    from sqlalchemy import create_engine, delete

    from app.core.exceptions import ConflictError
    from app.models.live_broadcast import LiveBroadcast
    from app.schemas.live_broadcast import LiveBroadcastCreateRequest
    from app.services.live_broadcast_service import LiveBroadcastService

    engine = create_engine(migrated_test_database)
    ready = Barrier(2, timeout=10)
    with Session(engine) as setup:
        church = Church(name="동시 방송 테스트", code=f"live-{uuid4().hex}")
        setup.add(church)
        setup.commit()
        church_id = church.id

    def start(number: int) -> str:
        with Session(engine) as session:
            # Both sessions see an empty snapshot before either can start.
            assert session.scalar(select(LiveBroadcast.id).where(
                LiveBroadcast.church_id == church_id
            )) is None
            ready.wait()
            try:
                LiveBroadcastService(session).create(church_id, LiveBroadcastCreateRequest(
                    worship_type="day", broadcast_date=date.today(), status="live",
                    youtube_url=f"https://youtu.be/example{number}",
                ))
                return "started"
            except ConflictError:
                return "conflict"

    try:
        with ThreadPoolExecutor(max_workers=2) as pool:
            assert sorted(pool.map(start, range(2))) == ["conflict", "started"]
    finally:
        with engine.begin() as connection:
            connection.execute(delete(LiveBroadcast).where(LiveBroadcast.church_id == church_id))
            connection.execute(delete(Church).where(Church.id == church_id))
        engine.dispose()


def test_dashboard_presence_and_history(client, live_scenario, mysql_session):
    from app.models import LivePresence

    s = live_scenario
    a, m = s.headers(s.admin), s.headers(s.member)
    base = f"/api/v1/churches/{s.church.id}"
    other = f"/api/v1/churches/{s.other_church.id}"
    dashboard = base + "/dashboard"
    history = base + "/admin-events"
    assert client.get(dashboard, headers=m).status_code == 403
    assert client.get(other + "/dashboard", headers=a).status_code == 403
    assert client.get(history, headers=m).status_code == 403
    assert client.get(other + "/admin-events", headers=a).status_code == 403
    live = client.post(base + "/live-broadcasts", headers=a, json=dict(
        broadcast_date="2026-12-07", worship_type="day", youtube_url="https://youtu.be/test"
    )).json()
    assert live["status"] == "scheduled"
    path = base + "/live-broadcasts/" + str(live["id"])
    assert client.patch(path, headers=a, json={"status":"live"}).is_success
    revision = client.get(dashboard, headers=a).json()["live"]["stream_revision"]
    pulse = {"stream_revision": revision}
    assert client.get(dashboard, headers=a).json()["viewers"] == []
    for _ in range(2):
        assert client.post(path + "/presence", headers=m, json=pulse).is_success
    viewers = client.get(dashboard, headers=a).json()["viewers"]
    assert len(viewers) == 1 and viewers[0]["status"] == "approved"
    presence = mysql_session.get(LivePresence, (live["id"], s.member.id))
    presence.seen_at = datetime.now(UTC) - timedelta(seconds=8)
    mysql_session.commit()
    assert not client.get(dashboard, headers=a).json()["viewers"]
    membership = mysql_session.scalar(select(ChurchMembership).where(
        ChurchMembership.user_id == s.member.id, ChurchMembership.church_id == s.church.id))
    membership.status = MembershipStatus.PENDING
    mysql_session.commit()
    assert client.post(path + "/presence", headers=m, json=pulse).status_code == 403
    assert client.patch(base+"/live-broadcasts/password",headers=a,json={"password":"134679"}).is_success
    proof = client.post(path+"/enter?with_presence=true",headers=m,json={"password":"134679"}).json()["proof"]
    assert client.post(path+"/presence",headers=m,json={**pulse,"proof":proof}).is_success
    assert client.get(dashboard,headers=a).json()["viewers"][0]["status"] == "pending"
    assert client.patch(path,headers=a,json={"status":"ended"}).is_success
    assert client.post(path+"/presence",headers=m,json={**pulse,"proof":proof}).status_code == 404
    assert not client.get(dashboard,headers=a).json()["viewers"]
    assert mysql_session.scalar(select(LivePresence).where(LivePresence.broadcast_id == live["id"])) is None
    restarted = client.patch(path, headers=a, json={"status":"live"}).json()
    fresh = {"stream_revision": restarted["stream_revision"]}
    assert fresh != pulse
    assert client.post(path+"/presence", headers=m, json={**fresh, "proof":proof}).status_code == 403
    assert client.post(path+"/presence", headers=a, json=pulse).status_code == 404
    assert not client.get(dashboard, headers=a).json()["viewers"]
    assert client.post(path+"/presence", headers=a, json=fresh).is_success
    events = client.get(history,headers=a)
    assert events.is_success, events.text
    assert "134679" not in events.text
    assert {"예정","방송 시작","방송 종료","방송 비밀번호 변경"} <= {e["action"] for e in events.json()}


def test_names_follow_global_registration_order(client, live_scenario, mysql_session):
    from app.services.display_names import display_names

    s = live_scenario
    name = uuid4().hex
    s.member.name = name
    others = [User(name=name, password_hash="hash") for _ in range(27)]
    mysql_session.add_all(others)
    mysql_session.commit()
    ids = [s.member.id] + [u.id for u in others]
    names = display_names(mysql_session, [ids[0], ids[25], ids[26], ids[27]])
    assert [names[ids[i]] for i in (0,25,26,27)] == [name+x for x in ("A","Z","AA","AB")]
    me = client.get("/api/v1/users/me",headers=s.headers(s.member)).json()
    assert me["name"] == name and me["display_name"] == name+"A"
    rows = client.get(f"/api/v1/churches/{s.church.id}/memberships/approved",
                      params={"q":name,"limit":1}, headers=s.headers(s.admin)).json()
    assert rows[0]["user"]["display_name"] == name+"A"
