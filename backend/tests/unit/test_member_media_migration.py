from pathlib import Path
import runpy
import sqlite3

from alembic import op

from app.scripts.seed_permissions import SYSTEM_ROLE_PERMISSIONS


def test_member_media_defaults_and_upgrade(monkeypatch):
    assert {p.value for p in SYSTEM_ROLE_PERMISSIONS["member"]} == {
        "live.access", "vod.view", "notice.view", "media.video.view", "media.audio.view",
    }
    db = sqlite3.connect(":memory:")
    db.executescript("""
        CREATE TABLE roles(id, church_id, is_system, code);
        CREATE TABLE permissions(id, code);
        CREATE TABLE role_permissions(role_id, permission_id, UNIQUE(role_id, permission_id));
        CREATE TABLE church_memberships(id, role_id);
        CREATE TABLE membership_permission_overrides(
            membership_id, permission_id, effect, UNIQUE(membership_id, permission_id)
        );
        INSERT INTO roles VALUES (1,NULL,1,'member'),(2,42,0,'member');
        INSERT INTO permissions VALUES (1,'vod.view'),(2,'media.video.view'),
            (3,'media.audio.view'),(4,'media.video.manage');
        INSERT INTO role_permissions VALUES (1,1),(1,3);
        INSERT INTO church_memberships VALUES (10,1),(11,1),(12,2);
        INSERT INTO membership_permission_overrides VALUES
            (10,1,'deny'),(10,3,'deny'),(11,1,'deny'),(11,2,'grant'),(12,1,'deny');
    """)
    monkeypatch.setattr(op, "execute", db.execute)
    path = Path(__file__).resolve().parents[2] / "alembic/versions/20261208_0023_member_media.py"
    upgrade = runpy.run_path(str(path))["upgrade"]
    upgrade()
    upgrade()
    assert sorted(db.execute("SELECT * FROM role_permissions")) == [(1, 1), (1, 2), (1, 3)]
    assert sorted(db.execute("SELECT * FROM membership_permission_overrides")) == [
        (10, 1, "deny"), (10, 2, "deny"), (10, 3, "deny"),
        (11, 1, "deny"), (11, 2, "grant"), (12, 1, "deny"),
    ]
    db.close()
