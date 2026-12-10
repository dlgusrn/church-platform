from fastapi.testclient import TestClient

from app.main import app


def test_admin_entry_and_assets():
    with TestClient(app) as client:
        page = client.get("/admin")
        assert page.url.path == "/admin/"
        assert "관리자 로그인" in page.text
        for name, mime in [("admin.js", "javascript"), ("admin.css", "text/css"), ("church-logo.png", "image/png")]:
            assert f'./{name}' in page.text
            asset = client.get("/admin/" + name)
            assert asset.status_code == 200
            assert mime in asset.headers["content-type"]
            assert asset.headers["cache-control"] == "no-store"
        assert "frame-ancestors 'none'" in page.headers["content-security-policy"]
        assert page.headers["x-content-type-options"] == "nosniff"


def test_admin_static_boundary_and_api_auth():
    with TestClient(app) as client:
        assert client.get("/admin/%2e%2e/main.py").status_code == 404
        assert client.get("/admin/.env.local").status_code == 404
        assert client.get("/api/v1/churches/1/live-broadcasts").status_code == 401


def test_admin_session_rotation_origin_and_logout(monkeypatch):
    from itertools import count
    from sqlalchemy import create_engine, event
    from sqlalchemy.orm import Session
    from sqlalchemy.pool import StaticPool
    from app.core.config import get_settings
    from app.core.database import get_db
    from app.core.security import hash_password
    from app.models.user import User
    from app.models.refresh_token import RefreshToken

    engine = create_engine("sqlite://", poolclass=StaticPool, connect_args={"check_same_thread": False})
    User.__table__.create(engine)
    RefreshToken.__table__.create(engine)
    ids = count(1)

    def assign_id(mapper, connection, target):
        target.id = next(ids)  # SQLite does not autoincrement BIGINT.

    event.listen(RefreshToken, "before_insert", assign_id)
    monkeypatch.setattr(get_settings(), "app_env", "production")
    try:
        with Session(engine) as db:
            db.add(User(id=1, name="Test", email="test@example.org", password_hash=hash_password("example")))
            db.commit()
            app.dependency_overrides[get_db] = lambda: db
            base = "/api/v1/auth/admin/"
            headers = {"Origin": "https://testserver", "X-Admin-Tab": "a"*32}
            with TestClient(app, base_url="https://testserver", headers=headers) as client:
                login = client.post(base+"login", json={"identifier":"test@example.org","password":"example"})
                assert login.status_code == 200
                assert set(login.json()) == {"access_token"}
                assert login.headers["cache-control"] == "no-store"
                cookie = login.headers["set-cookie"].lower()
                assert all(flag in cookie for flag in ("httponly", "secure", "samesite=strict"))
                assert client.post(base+"refresh", headers={"Origin":"https://other.example"}).status_code == 403
                assert client.post(base+"refresh", headers={"X-Admin-Tab":"b"*32}).status_code == 401
                assert client.post(base+"refresh").status_code == 200
                old = "church_admin_"+"a"*32
                token = client.cookies[old]
                assert client.post(base+"logout").status_code == 200
                assert old not in client.cookies
                assert client.post(base+"refresh", headers={"Cookie":old+"="+token}).status_code == 401
    finally:
        app.dependency_overrides.pop(get_db, None)
        event.remove(RefreshToken, "before_insert", assign_id)
        engine.dispose()
