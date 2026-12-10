from collections.abc import Iterator
from datetime import UTC, datetime
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.main import app
from app.models.refresh_token import RefreshToken
from app.models.user import User

pytestmark = pytest.mark.integration


@pytest.fixture
def client(mysql_session: Session) -> Iterator[TestClient]:
    def override_database() -> Iterator[Session]:
        yield mysql_session

    app.dependency_overrides[get_db] = override_database
    with TestClient(app) as test_client:
        yield test_client
    app.dependency_overrides.clear()


def test_register_variants_and_validation(client: TestClient, mysql_session: Session) -> None:
    suffix = uuid4().hex
    password = "strong-password-123"
    payloads = [
        {
            "name": "Email User",
            "email": f"email-{suffix}@example.com",
            "password": password,
        },
        {
            "name": "Phone User",
            "phone": f"010{uuid4().int % 100000000:08d}",
            "password": password,
        },
        {
            "name": "Both User",
            "email": f"both-{suffix}@example.com",
            "phone": f"010{uuid4().int % 100000000:08d}",
            "password": password,
        },
    ]

    for payload in payloads:
        response = client.post("/api/v1/auth/register", json=payload)
        assert response.status_code == 201, response.text
        user = mysql_session.scalar(select(User).where(User.id == response.json()["id"]))
        assert user is not None
        assert user.password_hash != password
        assert user.password_hash.startswith("$argon2")

    invalid = client.post(
        "/api/v1/auth/register",
        json={"name": "No Identifier", "password": password},
    )
    assert invalid.status_code == 422


@pytest.mark.parametrize("duplicate_field", ["email", "phone"])
def test_register_duplicate_identifier_returns_conflict(
    client: TestClient,
    duplicate_field: str,
) -> None:
    suffix = uuid4().hex
    value = (
        f"duplicate-{suffix}@example.com"
        if duplicate_field == "email"
        else f"010{uuid4().int % 100000000:08d}"
    )
    payload = {
        "name": "Original",
        duplicate_field: value,
        "password": "strong-password-123",
    }

    assert client.post("/api/v1/auth/register", json=payload).status_code == 201
    duplicate = client.post("/api/v1/auth/register", json=payload | {"name": "Duplicate"})

    assert duplicate.status_code == 409


def test_login_me_and_refresh_rotation(client: TestClient, mysql_session: Session) -> None:
    suffix = uuid4().hex
    email = f"login-{suffix}@example.com"
    phone = f"010{uuid4().int % 100000000:08d}"
    password = "strong-password-123"
    register = client.post(
        "/api/v1/auth/register",
        json={"name": "Login User", "email": email, "phone": phone, "password": password},
    )
    assert register.status_code == 201, register.text

    email_login = client.post(
        "/api/v1/auth/login",
        json={"identifier": email.upper(), "password": password},
    )
    assert email_login.status_code == 200, email_login.text
    phone_login = client.post(
        "/api/v1/auth/login",
        json={"identifier": phone, "password": password},
    )
    assert phone_login.status_code == 200, phone_login.text

    assert client.post(
        "/api/v1/auth/login",
        json={"identifier": email, "password": "wrong-password"},
    ).status_code == 401
    missing = client.post(
        "/api/v1/auth/login",
        json={"identifier": f"missing-{suffix}@example.com", "password": password},
    )
    assert missing.status_code == 401
    assert missing.json()["detail"] == "Invalid credentials"

    tokens = email_login.json()
    me = client.get(
        "/api/v1/users/me",
        headers={"Authorization": f"Bearer {tokens['access_token']}"},
    )
    assert me.status_code == 200
    assert me.json()["email"] == email

    rotated = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": tokens["refresh_token"]},
    )
    assert rotated.status_code == 200, rotated.text
    assert rotated.json()["refresh_token"] != tokens["refresh_token"]
    assert client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": tokens["refresh_token"]},
    ).status_code == 401

    # Refreshing the first device must leave the second device signed in.
    assert client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": phone_login.json()["refresh_token"]},
    ).status_code == 200

    stored_tokens = mysql_session.scalars(select(RefreshToken)).all()
    assert stored_tokens
    assert all(token.token_hash != tokens["refresh_token"] for token in stored_tokens)
    assert any(token.revoked_at is not None for token in stored_tokens)


def test_health_and_openapi(client: TestClient) -> None:
    assert client.get("/api/v1/health").json() == {"status": "ok"}
    assert client.get("/api/v1/health/database").json() == {
        "status": "ok",
        "database": "ok",
    }

    schema = client.get("/openapi.json")
    assert schema.status_code == 200
    paths = schema.json()["paths"]
    assert {
        "/api/v1/health",
        "/api/v1/health/database",
        "/api/v1/auth/register",
        "/api/v1/auth/login",
        "/api/v1/auth/refresh",
        "/api/v1/users/me",
    } <= set(paths)


def test_account_profile_and_password_changes(client: TestClient, mysql_session: Session):
    email = f"{uuid4().hex}@example.com"
    other = f"{uuid4().hex}@example.com"
    password = "original-test-password"
    updated = "replacement-test-password"
    me = "/api/v1/users/me"
    auth = "/api/v1/auth"
    for address in (email, other):
        assert client.post(auth + "/register", json={
            "name": "회원", "email": address, "password": password,
        }).status_code == 201

    def login(identifier, secret):
        return client.post(auth + "/login", json={"identifier": identifier, "password": secret})

    sessions = [login(email, password).json() for _ in range(2)]
    headers = {"Authorization": "Bearer " + sessions[0]["access_token"]}
    phone = "010" + str(uuid4().int)[:8]
    profile = {"name": " 변경 회원 ", "email": None, "phone": phone, "current_password": password}
    assert client.put(me, json=profile).status_code == 401
    for fields, status in [
        ({"current_password": "wrong"}, 403), ({"phone": None}, 422),
        ({"name": " "}, 422), ({"email": other}, 409), ({"phone": "short"}, 422),
    ]:
        response = client.put(me, headers=headers, json=profile | fields)
        assert response.status_code == status
        assert password not in response.text
    account = mysql_session.scalar(select(User).where(User.email == email))
    account.email_verified_at = datetime.now(UTC)
    mysql_session.commit()
    same = client.put(me, headers=headers, json=profile | {"email": email.upper()})
    assert same.json()["email_verified_at"] is not None
    account.phone_verified_at = datetime.now(UTC)
    mysql_session.commit()
    result = client.put(me, headers=headers, json=profile | {
        "phone": f"{phone[:3]}-{phone[3:7]}-{phone[7:]}",
    })
    assert result.status_code == 200
    assert result.json()["email_verified_at"] is None
    assert result.json()["phone_verified_at"] is not None
    assert result.json()["name"] == "변경 회원"
    assert result.json()["email"] is None and result.json()["phone"] == phone
    assert login(email, password).status_code == 401
    assert login(phone, password).status_code == 200
    change = {"current_password": password, "new_password": updated}
    for fields, status in [
        ({"current_password": "wrong"}, 403), ({"new_password": password}, 422),
        ({"new_password": "short"}, 422),
    ]:
        response = client.put(me + "/password", headers=headers, json=change | fields)
        assert response.status_code == status
        assert password not in response.text and updated not in response.text
    assert client.put(me + "/password", headers=headers, json=change).status_code == 204
    for tokens in sessions:
        assert client.get(me, headers={"Authorization": "Bearer " + tokens["access_token"]}).status_code == 401
        assert client.post(auth + "/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401
    assert login(phone, password).status_code == 401
    fresh = login(phone, updated).json()
    assert client.get(me, headers={"Authorization": "Bearer " + fresh["access_token"]}).status_code == 200
    assert client.post(auth + "/refresh", json={"refresh_token": fresh["refresh_token"]}).status_code == 200
    assert login(other, password).status_code == 200


def test_administrator_password_reset(client, mysql_session):
    auth = "/api/v1/auth"
    issue = auth + "/password-reset/issue"
    complete = auth + "/password-reset/complete"
    old = "test-original-password"
    new = "test-updated-password"
    admin_email = f"{uuid4().hex}@example.com"
    phone = "010" + str(uuid4().int)[:8]

    def login(identifier, password):
        return client.post(auth + "/login", json={"identifier": identifier, "password": password})

    def headers(tokens):
        return {"Authorization": "Bearer " + tokens["access_token"]}

    for contact in ({"email": admin_email}, {"phone": phone}):
        assert client.post(auth + "/register", json=dict(name="회원", password=old, **contact)).status_code == 201
    admin = mysql_session.scalar(select(User).where(User.email == admin_email))
    user = mysql_session.scalar(select(User).where(User.phone == phone))
    admin.is_platform_admin = True
    mysql_session.commit()
    manager = headers(login(admin_email, old).json())
    sessions = [login(phone, old).json() for _ in range(2)]
    data = dict(identifier=phone, name="회원", current_password=old)
    assert client.post(issue, json=data).status_code == 401
    assert client.post(issue, headers=headers(sessions[0]), json=data).status_code == 403
    assert client.post(issue, headers=manager, json=data | dict(current_password="wrong")).status_code == 403
    for change in (dict(name="다른 회원"), dict(identifier=admin_email)):
        assert client.post(issue, headers=manager, json=data | change).status_code == 422

    def generate():
        result = client.post(issue, headers=manager, json=data)
        assert result.status_code == 200 and result.headers["cache-control"] == "no-store"
        return result.json()["code"]

    def reset(code, password=new):
        return client.post(complete, json=dict(identifier=phone, code=code, new_password=password))

    expired = generate()
    mysql_session.refresh(user)
    assert user.reset_digest and expired not in user.reset_digest
    user.reset_expires_at = datetime(2020, 1, 1, tzinfo=UTC)
    mysql_session.commit()
    assert reset(expired).status_code == 422
    previous, code = generate(), generate()
    assert reset(previous).status_code == 422
    assert reset(code, old).status_code == 422
    invalid = reset(code, "short")
    assert invalid.status_code == 422 and code not in invalid.text
    assert client.get("/api/v1/users/me", headers=headers(sessions[0])).status_code == 200
    assert reset(code.lower().replace("-", "")).status_code == 200
    assert reset(code, old).status_code == 422
    assert login(phone, old).status_code == 401
    assert login(phone, new).status_code == 200
    for tokens in sessions:
        assert client.get("/api/v1/users/me", headers=headers(tokens)).status_code == 401
        assert client.post(auth + "/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401

    outstanding = generate()
    changed = client.put("/api/v1/users/me/password", headers=headers(login(phone, new).json()),
                         json={"current_password": new, "new_password": "changed-by-member"})
    assert changed.status_code == 204
    assert reset(outstanding).status_code == 422
