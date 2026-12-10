from collections.abc import Iterator
from dataclasses import dataclass
from datetime import UTC, datetime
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
from app.models.permission import Permission
from app.models.permission_override import MembershipPermissionOverride
from app.models.role import Role, RolePermission
from app.models.user import User
from app.scripts.seed_permissions import seed_permissions_and_roles
from app.scripts.bootstrap_admin import bootstrap_admin
from app.core.exceptions import NotFoundError

pytestmark = pytest.mark.integration


@dataclass
class Scenario:
    church: Church
    other_church: Church
    admin: User
    applicant: User
    admin_membership: ChurchMembership
    admin_role: Role
    member_role: Role
    permissions: dict[str, Permission]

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
def scenario(mysql_session: Session) -> Scenario:
    seed_permissions_and_roles(mysql_session)
    suffix = uuid4().hex
    church = Church(name="하늘문교회", code=f"skydoor-{suffix}")
    other_church = Church(name="브엘성회", code=f"beersheba-{suffix}")
    admin = User(
        name="Admin",
        email=f"admin-{suffix}@example.com",
        password_hash="argon2-hash",
    )
    applicant = User(
        name="Applicant",
        email=f"applicant-{suffix}@example.com",
        password_hash="argon2-hash",
    )
    mysql_session.add_all([church, other_church, admin, applicant])
    mysql_session.flush()
    roles = {
        role.code: role
        for role in mysql_session.scalars(select(Role).where(Role.church_id.is_(None))).all()
    }
    permissions = {
        permission.code: permission
        for permission in mysql_session.scalars(select(Permission)).all()
    }
    now = datetime.now(UTC)
    admin_membership = ChurchMembership(
        user_id=admin.id,
        church_id=church.id,
        status=MembershipStatus.APPROVED,
        role_id=roles["admin"].id,
        requested_at=now,
        approved_at=now,
    )
    mysql_session.add(admin_membership)
    mysql_session.commit()
    return Scenario(
        church=church,
        other_church=other_church,
        admin=admin,
        applicant=applicant,
        admin_membership=admin_membership,
        admin_role=roles["admin"],
        member_role=roles["member"],
        permissions=permissions,
    )


def test_join_duplicate_reject_and_reapply_reset(
    client: TestClient, mysql_session: Session, scenario: Scenario
) -> None:
    headers = scenario.headers(scenario.applicant)
    churches = client.get("/api/v1/churches", headers=headers)
    assert churches.status_code == 200
    assert {item["id"] for item in churches.json()} >= {
        scenario.church.id,
        scenario.other_church.id,
    }

    join = client.post(
        f"/api/v1/churches/{scenario.church.id}/memberships", headers=headers
    )
    assert join.status_code == 201
    membership_id = join.json()["membership_id"]
    assert join.json()["status"] == "pending"
    assert client.post(
        f"/api/v1/churches/{scenario.church.id}/memberships", headers=headers
    ).status_code == 409

    approved_other = ChurchMembership(
        user_id=scenario.applicant.id,
        church_id=scenario.other_church.id,
        status=MembershipStatus.APPROVED,
        role_id=scenario.member_role.id,
        requested_at=datetime.now(UTC),
        approved_at=datetime.now(UTC),
    )
    mysql_session.add(approved_other)
    mysql_session.commit()
    assert client.post(
        f"/api/v1/churches/{scenario.other_church.id}/memberships", headers=headers
    ).status_code == 409

    reject = client.post(
        f"/api/v1/churches/{scenario.church.id}/memberships/{membership_id}/reject",
        headers=scenario.headers(scenario.admin),
    )
    assert reject.status_code == 200
    membership = mysql_session.get(ChurchMembership, membership_id)
    assert membership is not None
    membership.role_id = scenario.member_role.id
    mysql_session.add(
        MembershipPermissionOverride(
            membership_id=membership.id,
            permission_id=scenario.permissions["vod.view"].id,
            effect=PermissionEffect.DENY,
        )
    )
    mysql_session.commit()

    reapply = client.post(
        f"/api/v1/churches/{scenario.church.id}/memberships", headers=headers
    )
    assert reapply.status_code == 201
    assert reapply.json()["status"] == "pending"
    assert reapply.json()["role"] is None
    assert mysql_session.scalar(
        select(MembershipPermissionOverride).where(
            MembershipPermissionOverride.membership_id == membership_id
        )
    ) is None


def test_approval_effective_permissions_and_validation(
    client: TestClient, mysql_session: Session, scenario: Scenario
) -> None:
    applicant_headers = scenario.headers(scenario.applicant)
    join = client.post(
        f"/api/v1/churches/{scenario.church.id}/memberships",
        headers=applicant_headers,
    )
    membership_id = join.json()["membership_id"]
    approve_url = (
        f"/api/v1/churches/{scenario.church.id}/memberships/{membership_id}/approve"
    )
    approve = client.post(
        approve_url,
        headers=scenario.headers(scenario.admin),
        json={
            "role_id": scenario.member_role.id,
            "granted_permissions": ["media.audio.view"],
            "denied_permissions": ["vod.view"],
        },
    )
    assert approve.status_code == 200, approve.text
    assert approve.json()["effective_permissions"] == [
        "live.access",
        "media.audio.view",
        "media.video.view",
        "notice.view",
    ]
    mysql_session.expire_all()
    stored_overrides = mysql_session.scalars(
        select(MembershipPermissionOverride).where(
            MembershipPermissionOverride.membership_id == membership_id
        )
    ).all()
    assert {
        (override.permission_id, override.effect) for override in stored_overrides
    } == {
        (scenario.permissions["media.audio.view"].id, PermissionEffect.GRANT),
        (scenario.permissions["vod.view"].id, PermissionEffect.DENY),
    }
    own = client.get(
        f"/api/v1/memberships/{membership_id}/permissions",
        headers=applicant_headers,
    )
    assert own.status_code == 200
    assert own.json()["denied_permissions"] == ["vod.view"]
    memberships = client.get("/api/v1/users/me/memberships", headers=applicant_headers)
    assert memberships.status_code == 200
    assert memberships.json()[0]["effective_permissions"] == [
        "live.access",
        "media.audio.view",
        "media.video.view",
        "notice.view",
    ]

    overlap = client.patch(
        f"/api/v1/churches/{scenario.church.id}/memberships/{membership_id}/permissions",
        headers=scenario.headers(scenario.admin),
        json={
            "role_id": scenario.member_role.id,
            "granted_permissions": ["vod.view"],
            "denied_permissions": ["vod.view"],
        },
    )
    assert overlap.status_code == 422
    unknown = client.patch(
        f"/api/v1/churches/{scenario.church.id}/memberships/{membership_id}/permissions",
        headers=scenario.headers(scenario.admin),
        json={
            "role_id": scenario.member_role.id,
            "granted_permissions": ["unknown.permission"],
            "denied_permissions": [],
        },
    )
    assert unknown.status_code == 422


def test_church_scoped_authorization_and_immediate_jwt_effect(
    client: TestClient, scenario: Scenario
) -> None:
    admin_headers = scenario.headers(scenario.admin)
    assert client.get(
        f"/api/v1/churches/{scenario.church.id}/memberships/pending",
        headers=admin_headers,
    ).status_code == 200
    assert client.get(
        f"/api/v1/churches/{scenario.other_church.id}/memberships/pending",
        headers=admin_headers,
    ).status_code == 403
    assert client.get(
        f"/api/v1/churches/{scenario.church.id}/memberships/pending",
        headers=scenario.headers(scenario.applicant),
    ).status_code == 403

    update_self = client.patch(
        f"/api/v1/churches/{scenario.church.id}/memberships/"
        f"{scenario.admin_membership.id}/permissions",
        headers=admin_headers,
        json={
            "role_id": scenario.admin_role.id,
            "granted_permissions": [],
            "denied_permissions": ["member.view", "member.manage"],
        },
    )
    assert update_self.status_code == 200, update_self.text
    assert client.get(
        f"/api/v1/churches/{scenario.church.id}/memberships/pending",
        headers=admin_headers,
    ).status_code == 403


def test_reject_preserves_user_and_other_church_membership(
    client: TestClient, mysql_session: Session, scenario: Scenario
) -> None:
    headers = scenario.headers(scenario.applicant)
    first = client.post(
        f"/api/v1/churches/{scenario.church.id}/memberships", headers=headers
    ).json()
    other = ChurchMembership(
        user_id=scenario.applicant.id,
        church_id=scenario.other_church.id,
        status=MembershipStatus.APPROVED,
        role_id=scenario.member_role.id,
        requested_at=datetime.now(UTC),
        approved_at=datetime.now(UTC),
    )
    mysql_session.add(other)
    mysql_session.commit()
    response = client.post(
        f"/api/v1/churches/{scenario.church.id}/memberships/"
        f"{first['membership_id']}/reject",
        headers=scenario.headers(scenario.admin),
    )
    assert response.status_code == 200
    assert mysql_session.get(User, scenario.applicant.id) is not None
    mysql_session.refresh(other)
    assert other.status is MembershipStatus.APPROVED


def test_role_scope_filters_and_rejects_other_church_custom_role(
    client: TestClient, mysql_session: Session, scenario: Scenario
) -> None:
    own_role = Role(name="찬양팀", code=f"worship-{uuid4().hex}", church_id=scenario.church.id)
    other_role = Role(
        name="재정부",
        code=f"finance-{uuid4().hex}",
        church_id=scenario.other_church.id,
    )
    mysql_session.add_all([own_role, other_role])
    mysql_session.flush()
    mysql_session.add(
        RolePermission(
            role_id=own_role.id,
            permission_id=scenario.permissions["document.view"].id,
        )
    )
    mysql_session.commit()
    roles = client.get(
        f"/api/v1/churches/{scenario.church.id}/roles",
        headers=scenario.headers(scenario.admin),
    )
    assert roles.status_code == 200
    role_ids = {item["id"] for item in roles.json()}
    assert own_role.id in role_ids
    assert other_role.id not in role_ids

    join = client.post(
        f"/api/v1/churches/{scenario.church.id}/memberships",
        headers=scenario.headers(scenario.applicant),
    ).json()
    invalid = client.post(
        f"/api/v1/churches/{scenario.church.id}/memberships/"
        f"{join['membership_id']}/approve",
        headers=scenario.headers(scenario.admin),
        json={
            "role_id": other_role.id,
            "granted_permissions": [],
            "denied_permissions": [],
        },
    )
    assert invalid.status_code == 404


def test_bootstrap_admin_is_idempotent_and_requires_existing_resources(
    mysql_session: Session, scenario: Scenario
) -> None:
    first = bootstrap_admin(
        mysql_session,
        scenario.applicant.email or "",
        scenario.other_church.code,
    )
    second = bootstrap_admin(
        mysql_session,
        scenario.applicant.email or "",
        scenario.other_church.code,
    )
    assert first.id == second.id
    assert second.status is MembershipStatus.APPROVED
    assert second.role_id == scenario.admin_role.id
    memberships = mysql_session.scalars(
        select(ChurchMembership).where(
            ChurchMembership.user_id == scenario.applicant.id,
            ChurchMembership.church_id == scenario.other_church.id,
        )
    ).all()
    assert len(memberships) == 1

    with pytest.raises(NotFoundError, match="User not found"):
        bootstrap_admin(mysql_session, "missing@example.com", scenario.church.code)
    with pytest.raises(NotFoundError, match="Church not found"):
        bootstrap_admin(mysql_session, scenario.admin.email or "", "missing-church")


def test_approved_member_role_change_and_restore(
    client: TestClient, mysql_session: Session, scenario: Scenario
) -> None:
    admin = scenario.headers(scenario.admin)
    member = scenario.headers(scenario.applicant)
    base = f"/api/v1/churches/{scenario.church.id}/memberships"
    joined = client.post(base, headers=member)
    assert joined.status_code == 201
    target = f"{base}/{joined.json()['membership_id']}"
    approved = client.post(
        f"{target}/approve", headers=admin, json={"role_id": scenario.member_role.id}
    )
    assert approved.status_code == 200
    original = approved.json()
    assert "notice.view" in original["effective_permissions"]
    staff = mysql_session.scalar(
        select(Role).where(Role.church_id.is_(None), Role.code == "staff")
    )
    assert staff is not None

    for role, can_view_schedule in [(staff, True), (scenario.member_role, False)]:
        saved = client.patch(
            f"{target}/permissions", headers=admin, json={"role_id": role.id}
        )
        assert saved.status_code == 200, saved.text
        mysql_session.expire_all()
        response = client.get("/api/v1/users/me/memberships", headers=member)
        assert response.status_code == 200
        current = response.json()[0]
        assert current["membership_id"] == original["membership_id"]
        assert current["status"] == "approved"
        assert current["approved_at"] == original["approved_at"]
        assert current["role"]["id"] == role.id
        assert "notice.view" in current["effective_permissions"]
        assert ("schedule.view" in current["effective_permissions"]) == can_view_schedule
        assert current["effective_permissions"] == saved.json()["effective_permissions"]
    assert current["effective_permissions"] == original["effective_permissions"]


def test_approved_directory_search_and_pages(client: TestClient, scenario: Scenario) -> None:
    admin = scenario.headers(scenario.admin)
    member = scenario.headers(scenario.applicant)
    base = f"/api/v1/churches/{scenario.church.id}/memberships"
    url = f"{base}/approved"
    joined = client.post(base, headers=member).json()["membership_id"]
    assert [m["user"]["id"] for m in client.get(url, headers=admin).json()] == [scenario.admin.id]
    assert client.post(
        f"{base}/{joined}/approve", headers=admin, json={"role_id": scenario.member_role.id}
    ).status_code == 200
    assert client.get(url, headers=member).status_code == 403
    assert client.get(
        f"/api/v1/churches/{scenario.other_church.id}/memberships/approved", headers=admin
    ).status_code == 403
    for term in ("applicant", scenario.applicant.email):
        rows = client.get(url, headers=admin, params={"q": term}).json()
        assert len(rows) == 1
        assert rows[0]["membership_id"] == joined
        assert rows[0]["role"]["id"] == scenario.member_role.id
        assert rows[0]["status"] == "approved"
    assert client.get(url, headers=admin, params={"q": "%"}).json() == []
    for offset, user in enumerate([scenario.admin, scenario.applicant]):
        page = client.get(url, headers=admin, params={"offset": offset, "limit": 1}).json()
        assert [m["user"]["id"] for m in page] == [user.id]


def test_custom_role_lifecycle_and_member_overrides(client, scenario):
    base = f"/api/v1/churches/{scenario.church.id}"
    roles = base + "/roles"
    admin = scenario.headers(scenario.admin)
    member = scenario.headers(scenario.applicant)
    data = {"name": "  방송팀  ", "permissions": ["notice.view", "live.manage"]}
    created = client.post(roles, headers=admin, json=data)
    assert created.status_code == 201, created.text
    role = created.json()
    assert role["name"] == "방송팀" and not role["is_system"]
    url = f"{roles}/{role['id']}"
    assert client.post(roles, headers=admin, json=data).status_code == 409
    join = client.post(base + "/memberships", headers=member).json()
    mid = join["membership_id"]
    assigned = client.post(f"{base}/memberships/{mid}/approve", headers=admin, json={
        "role_id": role["id"], "granted_permissions": ["schedule.view"],
        "denied_permissions": ["notice.view"],
    })
    assert assigned.status_code == 200
    changed = client.put(url, headers=admin, json={
        "name": "공지팀", "permissions": ["notice.view", "notice.create"]
    })
    assert changed.status_code == 200
    assert changed.json()["code"] == role["code"]
    effective = client.get(f"/api/v1/memberships/{mid}/permissions", headers=member).json()
    assert effective["effective_permissions"] == ["notice.create", "schedule.view"]
    assert client.delete(url, headers=admin).status_code == 409
    assert client.put(url, headers=member, json=data).status_code == 403
    assert client.patch(f"{base}/memberships/{mid}/permissions", headers=admin, json={
        "role_id": scenario.member_role.id, "granted_permissions": [], "denied_permissions": [],
    }).status_code == 200
    assert client.delete(url, headers=admin).status_code == 204
    assert role["id"] not in [r["id"] for r in client.get(roles, headers=admin).json()]


def test_role_management_boundaries(client, scenario, mysql_session):
    roles = f"/api/v1/churches/{scenario.church.id}/roles"
    admin = scenario.headers(scenario.admin)
    data = {"name": "팀장", "permissions": []}
    other = Role(church_id=scenario.other_church.id, name="타 교회", code="team")
    mysql_session.add(other)
    mysql_session.commit()
    for role_id in (scenario.member_role.id, other.id):
        url = f"{roles}/{role_id}"
        assert client.put(url, headers=admin, json=data).status_code == 404
        assert client.delete(url, headers=admin).status_code == 404
    for invalid in ({"name": "  "}, {"name": "가" * 101}, {"permissions": ["unknown"]}):
        assert client.post(roles, headers=admin, json=data | invalid).status_code == 422
    created = client.post(roles, headers=admin, json=data | {
        "permissions": ["role.view", "role.manage"]
    }).json()
    member = scenario.headers(scenario.applicant)
    memberships = roles.removesuffix("/roles") + "/memberships"
    mid = client.post(memberships, headers=member).json()["membership_id"]
    assert client.post(f"{memberships}/{mid}/approve", headers=admin, json={
        "role_id": created["id"], "granted_permissions": [], "denied_permissions": [],
    }).status_code == 200
    assert client.put(f"{roles}/{created['id']}", headers=member, json=data).status_code == 403
    assert client.post(roles, headers=member, json={
        "name": "관리팀", "permissions": ["church.manage"]
    }).status_code == 403


def test_church_directory_and_platform_admin(client, scenario, mysql_session):
    from app.services.platform_admin import set_platform_admin
    root = "/api/v1/churches"
    source = f"{root}/{scenario.church.id}"
    admin = scenario.headers(scenario.admin)
    member = scenario.headers(scenario.applicant)
    profile = {
        "name": f"새 교회 {uuid4().hex[:12]}",
        "pastor": "담임목사",
        "phone": "043-123-4567",
        "address": "청주시",
        "introduction": " 환영합니다 ",
    }
    assert client.get(source, headers=member).status_code == 403
    local = client.get(source, headers=admin).json()
    assert local["can_edit"] and not local["can_create"]
    assert client.post(source + "/registrations", headers=admin, json=profile).status_code == 403
    set_platform_admin(mysql_session, scenario.admin, True)
    assert client.get(source, headers=admin).json()["can_create"]
    assert client.post(source + "/registrations", headers=admin, json={"name": " "}).status_code == 422
    created = client.post(source + "/registrations", headers=admin, json=profile)
    assert created.status_code == 201, created.text
    church = created.json()
    url = f"{root}/{church['id']}"
    assert church in client.get(root, headers=member).json()
    assert set(church) == {"id", "name", "code"}
    assert client.post(source + "/registrations", headers=admin, json=profile).status_code == 409
    detail = client.get(url, headers=admin).json()
    assert detail["can_edit"] and detail["introduction"] == "환영합니다"
    assert "live_entry_password_hash" not in detail
    memberships = client.get("/api/v1/users/me/memberships", headers=admin).json()
    assert {m["church"]["id"] for m in memberships} >= {scenario.church.id, scenario.other_church.id, church["id"]}
    new = next(m for m in memberships if m["church"]["id"] == church["id"])
    assert new["role"]["code"] == "platform_admin" and new["status"] == "approved"
    updated = client.put(url, headers=admin, json=profile | {"name": profile["name"] + " 수정", "phone": ""})
    assert updated.status_code == 200 and updated.json()["code"] == church["code"]
    assert client.get(url, headers=admin).json()["phone"] is None
    join = client.post(url + "/memberships", headers=member).json()
    assert client.get(url, headers=member).status_code == 403
    assert client.post(f"{url}/memberships/{join['membership_id']}/approve", headers=admin, json={
        "role_id": scenario.member_role.id, "granted_permissions": [], "denied_permissions": [],
    }).status_code == 200
    detail = client.get(url, headers=member).json()
    assert detail["address"] == "청주시" and not detail["can_edit"] and not detail["can_create"]
    assert client.put(url, headers=member, json=profile).status_code == 403
    assert client.post(url + "/registrations", headers=member, json=profile).status_code == 403
    assert client.get(f"{root}/{scenario.other_church.id}", headers=admin).json()["can_edit"]
    set_platform_admin(mysql_session, scenario.admin, False)
    assert client.get(url, headers=admin).status_code == 403
    assert client.get(source, headers=admin).json()["can_edit"]
    assert not client.get(source, headers=admin).json()["can_create"]
    assert client.put(f"{root}/{scenario.other_church.id}", headers=admin, json=profile).status_code == 403
    assert all(m["church"]["id"] != church["id"] for m in
               client.get("/api/v1/users/me/memberships", headers=admin).json())
    assert client.post(url + "/memberships", headers=admin).json()["status"] == "pending"


def test_platform_access_preserves_pending_and_blocks_local_role_changes(client, scenario, mysql_session):
    from app.services.platform_admin import set_platform_admin

    root = f"/api/v1/churches/{scenario.church.id}"
    local = scenario.headers(scenario.admin)
    account = scenario.headers(scenario.applicant)
    pending = client.post(root + "/memberships", headers=account).json()
    mid = pending["membership_id"]
    set_platform_admin(mysql_session, scenario.applicant, True)
    assert client.get("/api/v1/users/me", headers=account).json()["is_platform_admin"]
    assert client.get(root, headers=account).json()["can_create"]
    assert client.post(f"{root}/memberships/{mid}/approve", headers=local, json={
        "role_id": scenario.member_role.id, "granted_permissions": [], "denied_permissions": [],
    }).status_code == 403
    set_platform_admin(mysql_session, scenario.applicant, False)
    assert not client.get("/api/v1/users/me", headers=account).json()["is_platform_admin"]
    restored = client.get("/api/v1/users/me/memberships", headers=account).json()
    assert [(m["membership_id"], m["status"]) for m in restored] == [(mid, "pending")]
    assert client.get(root, headers=account).status_code == 403


def test_remove_affiliation_and_reapply(client, scenario, mysql_session):
    admin = scenario.headers(scenario.admin)
    member = scenario.headers(scenario.applicant)
    base = f"/api/v1/churches/{scenario.church.id}"
    other = f"/api/v1/churches/{scenario.other_church.id}"
    mid = client.post(base + "/memberships", headers=member).json()["membership_id"]
    target = f"{base}/memberships/{mid}"
    remove = target + "/remove"
    assert client.post(remove, headers=admin).status_code == 409
    assert client.post(target + "/approve", headers=admin, json={
        "role_id": scenario.member_role.id, "granted_permissions": ["notice.create"],
    }).status_code == 200
    mysql_session.add(ChurchMembership(
        user_id=scenario.applicant.id, church_id=scenario.other_church.id,
        status=MembershipStatus.APPROVED, role_id=scenario.member_role.id,
        requested_at=datetime.now(UTC), approved_at=datetime.now(UTC),
    ))
    mysql_session.commit()
    notice = client.post(base + "/notices", headers=member, json={"title": "기록", "content": "내용"})
    assert notice.status_code == 201
    assert client.post(remove, headers=member).status_code == 403
    assert client.post(remove, headers=admin).status_code == 200
    assert client.post(remove, headers=admin).status_code == 409
    assert client.get(base, headers=member).status_code == 403
    assert client.get(base + "/live-broadcasts/current", headers=member).status_code == 403
    assert client.get(other, headers=member).status_code == 200
    assert client.get("/api/v1/users/me", headers=member).status_code == 200
    remaining = client.get("/api/v1/users/me/memberships", headers=member).json()
    assert [m["church"]["id"] for m in remaining] == [scenario.other_church.id]
    assert client.get(f"{base}/notices/{notice.json()['id']}", headers=admin).status_code == 200
    mysql_session.expire_all()
    record = mysql_session.get(ChurchMembership, mid)
    assert record.removed_at and record.rejected_at is None
    assert record.role_id is None and not record.permission_overrides
    again = client.post(base + "/memberships", headers=member).json()
    assert again["membership_id"] == mid and again["status"] == "pending"
    assert not again["effective_permissions"]
    mysql_session.refresh(record)
    assert record.removed_at is None


def test_removal_protects_self_other_church_and_platform(client, scenario, mysql_session):
    from app.services.platform_admin import set_platform_admin

    base = f"/api/v1/churches/{scenario.church.id}/memberships"
    admin = scenario.headers(scenario.admin)
    assert client.post(f"{base}/{scenario.admin_membership.id}/remove", headers=admin).status_code == 403
    set_platform_admin(mysql_session, scenario.applicant, True)
    account = scenario.headers(scenario.applicant)
    rows = client.get("/api/v1/users/me/memberships", headers=account).json()
    for row in rows:
        response = client.post(f"{base}/{row['membership_id']}/remove", headers=admin)
        assert response.status_code == (403 if row["church"]["id"] == scenario.church.id else 404)


def test_member_manager_cannot_remove_more_privileged_member(client, scenario):
    base = f"/api/v1/churches/{scenario.church.id}/memberships"
    admin = scenario.headers(scenario.admin)
    member = scenario.headers(scenario.applicant)
    mid = client.post(base, headers=member).json()["membership_id"]
    assert client.post(f"{base}/{mid}/approve", headers=admin, json={
        "role_id": scenario.member_role.id, "granted_permissions": ["member.manage"],
    }).status_code == 200
    target = f"{base}/{scenario.admin_membership.id}/remove"
    assert client.post(target, headers=member).status_code == 403
    assert client.get(base + "/approved", headers=admin).status_code == 200


def test_inbox_approval_notice_scope_and_delivery(client, scenario, mysql_session, monkeypatch):
    from app.services.platform_admin import set_platform_admin
    from app.services.push import deliver_one

    monkeypatch.delenv("PUSH_ENABLED", raising=False)
    inbox = "/api/v1/notifications"
    base = f"/api/v1/churches/{scenario.church.id}"
    admin = scenario.headers(scenario.admin)
    member = scenario.headers(scenario.applicant)
    device = dict(installation=uuid4().hex, platform="ios", token=uuid4().hex)
    assert client.get(inbox).status_code == 401
    assert client.get(inbox, headers=member).json() == dict(items=[], ios=False, android=False)
    for _ in range(2):
        assert client.post(inbox + "/devices", headers=member, json=device).status_code == 200
    mid = client.post(base + "/memberships", headers=member).json()["membership_id"]
    assert client.post(base + "/notices", headers=admin, json=dict(title="대기 중", content="본문")).status_code == 201
    assert not client.get(inbox, headers=member).json()["items"]
    assert client.post(f"{base}/memberships/{mid}/approve", headers=admin, json={
        "role_id": scenario.member_role.id, "granted_permissions": ["notice.view"],
    }).status_code == 200
    approval, = client.get(inbox, headers=member).json()["items"]
    assert approval["kind"] == "approval" and not approval["read"]
    path = f"{inbox}/{approval['id']}/read"
    assert client.post(path, headers=admin).status_code == 404
    assert client.post(path, headers=member).status_code == 200
    assert client.get(inbox, headers=member).json()["items"][0]["read"]
    set_platform_admin(mysql_session, scenario.admin, True)
    other = f"/api/v1/churches/{scenario.other_church.id}"
    payload = dict(title="새 소식", content="본문")
    assert client.post(other + "/notices", headers=admin, json=payload).status_code == 201
    assert len(client.get(inbox, headers=member).json()["items"]) == 1
    payload["audience"] = {"all_churches": True}
    assert client.post(other + "/notices", headers=admin, json=payload).status_code == 201
    assert len(client.get(inbox, headers=member).json()["items"]) == 2
    assert len(client.get(inbox, headers=admin).json()["items"]) == 3

    class FakeSender:
        sent = []

        def send(self, device, title, body):
            self.sent.append(body)
            return "sent"

    sender = FakeSender()
    assert deliver_one(mysql_session, sender, ["ios"]) == "sent"
    assert deliver_one(mysql_session, sender, ["ios"]) == "sent"
    assert deliver_one(mysql_session, sender, ["ios"]) is None
    assert sorted(sender.sent) == sorted(["가입 승인", "새 공지사항"])
    assert client.post(base + "/notices", headers=admin, json=payload).status_code == 201
    assert client.post(f"{base}/memberships/{mid}/remove", headers=admin).status_code == 200
    assert not client.get(inbox, headers=member).json()["items"]
    assert deliver_one(mysql_session, sender, ["ios"]) == "skipped"
    assert client.post(inbox + "/devices/remove", headers=member, json=device).status_code == 200
