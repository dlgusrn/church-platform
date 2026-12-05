import pytest
from sqlalchemy import select

from app.models.membership import ChurchMembership
from app.models.role import Role
from test_worship_and_live_api import client, live_scenario

pytestmark = pytest.mark.integration

BODY = dict(title="청소년부 행사", department="청소년부", spent_on="2026-12-05",
            items=[dict(description="간식", amount=15000), dict(description="재료", amount=30000)])


@pytest.fixture
def actors(live_scenario, mysql_session):
    s = live_scenario
    membership = mysql_session.scalar(select(ChurchMembership).filter_by(user_id=s.member.id))
    membership.role_id = mysql_session.scalar(select(Role.id).filter_by(code="staff", church_id=None))
    mysql_session.commit()
    mysql_session.expire_all()
    return f"/api/v1/churches/{s.church.id}/expenses", s.headers(s.member), s.headers(s.admin)


@pytest.mark.parametrize("bad", [
    {"title": " "}, {"spent_on": "2026-02-30"}, {"items": []}, {"total": 1},
    {"author_id": 1}, {"status": "approved"},
    *[{"items": [{"description": "비용", "amount": amount}]} for amount in (0, -1, 1.5, True, 10**12)],
])
def test_invalid_expense(client, actors, bad):
    path, staff, _ = actors
    assert client.post(path, headers=staff, json=BODY | bad).status_code == 422


def test_expense_cycle(client, actors, live_scenario):
    path, staff, admin = actors
    assert client.get(path).status_code == 401
    result = client.post(path, headers=staff, json=BODY)
    assert result.status_code == 201, result.text
    doc = result.json()
    assert doc["total"] == 45000 and doc["status"] == "draft"
    assert client.get(path, headers=admin).json() == []
    assert client.get(path+"?inbox=true", headers=staff).json() == []
    target = f"{path}/{doc['id']}"
    other = f"/api/v1/churches/{live_scenario.other_church.id}/expenses"
    assert client.get(other, headers=staff).status_code == 403

    def act(headers, action, version, comment=""):
        return client.post(target+"/actions", headers=headers,
                           json=dict(action=action, version=version, comment=comment))

    assert act(staff, "submit", 1).json()["status"] == "pending"
    assert client.get(path+"?inbox=true", headers=admin).json()[0]["actions"] == ["approve", "reject"]
    assert client.patch(target, headers=staff, json=BODY | {"version":2}).status_code == 403
    assert client.get(path+"?awaiting=true", headers=admin).json()[0]["id"] == doc["id"]
    assert client.get(path+"?awaiting=true", headers=staff).status_code == 403
    assert act(staff, "withdraw", 2).json()["status"] == "draft"
    assert act(staff, "submit", 3).status_code == 200
    assert act(admin, "reject", 4, "  ").status_code == 422
    assert act(admin, "reject", 4, "내역 보완").json()["status"] == "rejected"
    edited = client.patch(target, headers=staff, json=BODY | {"version":5, "title":"수정본"})
    assert edited.json()["version"] == 6
    assert act(staff, "submit", 6).status_code == 200
    assert act(admin, "approve", 4).status_code == 409
    approved = act(admin, "approve", 7).json()
    assert client.get(path+"?awaiting=true", headers=admin).json() == []
    assert approved["status"] == "approved" and not approved["actions"]
    assert approved["history"][0]["document"]["title"] == BODY["title"]
    assert approved["history"][3]["comment"] == "내역 보완"
    assert act(admin, "reject", 7, "중복").status_code == 409
    assert client.patch(target, headers=staff, json=BODY | {"version":8}).status_code == 403


def test_no_self_approval(client, actors):
    path, staff, admin = actors
    doc = client.post(path, headers=admin, json=BODY).json()
    actions = f"{path}/{doc['id']}/actions"
    assert client.post(actions, headers=admin, json=dict(action="submit", version=1)).status_code == 200
    assert client.get(path, headers=staff).json() == []
    assert client.post(actions, headers=admin, json=dict(action="approve", version=2)).status_code == 403


def test_no_expense_permission(client, live_scenario):
    s = live_scenario
    path = f"/api/v1/churches/{s.church.id}/expenses"
    assert client.get(path, headers=s.headers(s.member)).status_code == 403
    assert client.post(path, headers=s.headers(s.member), json=BODY).status_code == 403


def test_same_approver_cannot_decide_across_churches(client, actors, live_scenario, mysql_session):
    from datetime import UTC, datetime
    from app.models.enums import MembershipStatus

    path, staff, admin = actors
    s = live_scenario
    mysql_session.add(ChurchMembership(
        user_id=s.admin.id, church_id=s.other_church.id, status=MembershipStatus.APPROVED,
        role_id=mysql_session.scalar(select(Role.id).filter_by(code="admin", church_id=None)),
        requested_at=datetime.now(UTC),
    ))
    mysql_session.commit()
    doc = client.post(path, headers=staff, json=BODY).json()
    action = f"/{doc['id']}/actions"
    assert client.post(path+action, headers=staff, json=dict(action="submit", version=1)).status_code == 200
    other = f"/api/v1/churches/{s.other_church.id}/expenses"
    assert client.get(other, headers=admin).json() == []
    assert client.post(other+action, headers=admin, json=dict(action="approve", version=2)).status_code == 404
