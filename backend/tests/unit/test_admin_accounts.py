from datetime import UTC, datetime, time

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool
from sqlalchemy.schema import CreateTable

from app.core.database import get_db
from app.core.security import create_access_token, verify_password
from app.main import app
from app.models.base import Base
from app.models.church import Church
from app.models.enums import MembershipStatus
from app.models.membership import ChurchMembership
from app.models.operations import AdminEvent
from app.models.role import Role
from app.models.user import User
from app.models.worship_schedule import WorshipSchedule
from app.scripts.seed_permissions import add_console_roles, seed_permissions_and_roles


def test_admin_delegation_and_schedule_delete():
    engine = create_engine("sqlite://", poolclass=StaticPool, connect_args={"check_same_thread": False})
    tables = ("web_broadcasts", "users", "churches", "roles", "permissions", "role_permissions", "church_memberships",
              "membership_permission_overrides", "admin_events", "worship_schedules")
    with engine.begin() as conn:
        for name in tables:
            ddl = str(CreateTable(Base.metadata.tables[name]).compile(engine))
            conn.exec_driver_sql(ddl.replace("BIGINT", "INTEGER"))
            for index in Base.metadata.tables[name].indexes:
                index.create(conn)
    with Session(engine, expire_on_commit=False, autoflush=False) as db:
        seed_permissions_and_roles(db)
        add_console_roles(db)
        db.add_all([Church(id=i, name=str(i), code=str(i)) for i in (1, 2)])
        db.add(User(id=1, name="owner", password_hash="unused", is_platform_admin=True))
        db.add(ChurchMembership(user_id=1, church_id=1, status=MembershipStatus.APPROVED,
                                requested_at=datetime.now(UTC)))
        db.add_all([WorshipSchedule(id=i, church_id=i, title="예배", day_label="일", time=time(10)) for i in (1, 2)])
        db.commit()
        roles = {r.code:r.id for r in db.scalars(select(Role))}
        app.dependency_overrides[get_db] = lambda: db
        base = "/api/v1/churches/1/"
        def auth(uid):
            return {"Authorization":"Bearer "+create_access_token(uid)}
        account = {"name":"담당", "email":"Admin@example.org", "password":"unique-test-password"}
        payload = dict(account=account, role_id=roles["member"], granted_permissions=["schedule.manage"])
        try:
            with TestClient(app, headers=auth(1)) as client:
                url = base+"administrators"
                assert client.post(url,json=dict(payload,role_id=9999)).status_code == 404
                assert client.post(url,json=dict(payload,granted_permissions=[])).status_code in (400,422)
                response = client.post(url,json=payload)
                assert response.status_code == 201, response.text
                assert "schedule.manage" in response.json()["effective_permissions"]
                assert "password_hash" not in response.text
                directory = base+"memberships/approved?admins_only=true"
                assert len(client.get(directory).json()) == 1
                member_id = response.json()["membership_id"]
                user = db.scalar(select(User).where(User.email=="admin@example.org"))
                assert not user.is_platform_admin and verify_password(account["password"],user.password_hash)
                assert client.post(url,json=payload).status_code == 409
                restricted = auth(user.id)
                assert client.post(url,json=payload,headers=restricted).status_code == 403
                path = base+"worship-schedules/"
                assert client.delete(path+"2",headers=restricted).status_code == 404
                assert client.delete(path+"1",headers=restricted).status_code == 204
                assert client.delete(path+"1",headers=restricted).status_code == 404
                assert db.get(WorshipSchedule,2)
                assert "삭제" in db.scalars(select(AdminEvent.action)).all()
                rights = base+f"memberships/{member_id}/permissions"
                limited = dict(role_id=roles["member"],granted_permissions=["member.view","role.view","permission.manage"])
                assert client.patch(rights,json=limited).status_code == 200
                assert client.delete(path+"2",headers=restricted).status_code == 403
                assert client.patch(rights,json={"role_id":roles["admin"]},headers=restricted).status_code == 403
                account["email"]="another@example.org"
                assert client.post(url,json=payload,headers=restricted).status_code == 403
                assert db.scalar(select(User).where(User.email==account["email"])) is None
                for level in range(1,5):
                    account["email"] = f"level{level}@example.org"
                    result = client.post(url,json=dict(account=account,role_id=roles[f"console_{level}"]))
                    assert result.status_code == 201, result.text
                    codes = result.json()["effective_permissions"]
                    assert "live.monitor" in codes
                    assert ("live.manage" in codes) == (level <= 3)
                    assert ("schedule.manage" in codes) == (level <= 2)
                    assert ("permission.manage" in codes) == (level == 1)
                assert len(client.get(directory).json()) == 5
                assert client.patch(rights,json={"role_id":roles["member"]}).status_code == 200
                assert len(client.get(directory).json()) == 4
                viewer = db.scalar(select(User).where(User.email=="level4@example.org"))
                assert client.get(base+"live-broadcasts",headers=auth(viewer.id)).status_code == 403
        finally:
            app.dependency_overrides.pop(get_db,None)
    engine.dispose()
