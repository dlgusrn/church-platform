from datetime import datetime
import pytest
from PIL import Image
from sqlalchemy import create_engine, event, select, text
from sqlalchemy.orm import Session

from app.models import Base, Church, User
from app.models.membership import ChurchMembership
from app.models.enums import MembershipStatus
from app.models.notice import Notice
from app.scripts import web_notice as bridge
from app.services.notice_service import NoticeService
from app.core.exceptions import ForbiddenError, NotFoundError
from app.api.v1.notices import notice_image


@pytest.mark.parametrize("name", ["../a.jpg", "/a.jpg", "bad.svg", "a.png\n", "bad;id.jpg"])
def test_path(tmp_path, name):
    with pytest.raises(ValueError):
        bridge.image(tmp_path, name)


@pytest.mark.parametrize("kind", ["GIF", "JPEG", "PNG"])
def test_attachment(tmp_path, kind, monkeypatch):
    monkeypatch.delenv("WEB_NOTICE_SFTP", raising=False)
    name = "a." + kind.lower()
    Image.new("RGB", (2, 2)).save(tmp_path / name)
    assert bridge.image(tmp_path, name)[0] == "image/" + kind.lower()


def test_dates():
    with create_engine("sqlite://").begin() as db:
        db.execute(text("create table notice(idx,title,contents,attached,insert_date,enable,start_date,end_date)"))
        db.execute(text("insert into notice values(1,'','','','','Y','2026-12-08','2026-12-08'),(2,'','','','','N','2026-12-08','2026-12-08')"))
        assert len(bridge.active(db, "2026-12-08")) == 1
        assert not bridge.active(db, "2026-12-09")


def test_sync(tmp_path, monkeypatch):
    monkeypatch.delenv("WEB_NOTICE_SFTP", raising=False)
    sent = []
    monkeypatch.setattr(bridge, "publish", lambda db, kind, item: sent.append(item.web_id))
    engine = create_engine("sqlite://")
    Base.metadata.create_all(engine)
    with Session(engine, expire_on_commit=False) as db:
        @event.listens_for(db, "before_flush")
        def assign(session, *_):
            for obj in session.new:
                if isinstance(obj, Notice) and obj.id is None:
                    obj.id = 9
        user = User(id=1, name="worker", password_hash="unused", is_platform_admin=True)
        db.add_all([user, Church(id=1,name="A",code="a"), Church(id=2,name="B",code="b"),
                    ChurchMembership(id=1,user_id=1,church_id=1,status=MembershipStatus.APPROVED,requested_at=datetime.now())])
        db.commit()
        row = dict(idx=3,title="공지",contents="첫줄<br>다음",attached="a.png",insert_date=datetime.now())
        assert bridge.mirror(db,1,[row],tmp_path)
        db.commit()
        Image.new("RGB",(2,2)).save(tmp_path/"a.png")
        row["title"]="수정"
        assert not bridge.mirror(db,1,[row],tmp_path)
        db.commit()
        item = db.get(Notice,9)
        assert item.title=="수정" and item.content=="첫줄\n다음" and item.has_image
        assert sent==[3]
        assert notice_image(1,9,None,None,user,db).body==(tmp_path/"a.png").read_bytes()
        with pytest.raises(NotFoundError):
            notice_image(2,9,None,None,user,db)
        with pytest.raises(ForbiddenError):
            NoticeService(db,1).delete(1,9)
        bridge.mirror(db,1,[],tmp_path)
        db.commit()
        assert not db.scalar(select(Notice))


def test_redirect_is_optional(monkeypatch, tmp_path):
    import asyncio
    from app.main import AdminFiles
    files = AdminFiles(directory=tmp_path, html=True)
    for name in ("index.html", "admin.js"):
        (tmp_path / name).write_text("ok")
    scope = {"method": "GET", "headers": [], "path": "/admin/"}
    monkeypatch.delenv("SKY_ADMIN_REDIRECT", raising=False)
    assert asyncio.run(files.get_response("index.html",scope)).status_code == 200
    monkeypatch.setenv("SKY_ADMIN_REDIRECT","1")
    assert asyncio.run(files.get_response(".",scope)).status_code == 302
    assert asyncio.run(files.get_response("admin.js",scope)).status_code == 200


def test_migration():
    import runpy
    from pathlib import Path
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from sqlalchemy import inspect
    script = runpy.run_path(str(Path(__file__).parents[2]/"alembic/versions/20261208_0026_web_notice.py"))
    with create_engine("sqlite://").begin() as db:
        db.execute(text("create table notices(id integer, church_id integer)"))
        with Operations.context(MigrationContext.configure(db)):
            script["upgrade"]()
            assert len(inspect(db).get_columns("notices")) == 6
            script["downgrade"]()
            assert len(inspect(db).get_columns("notices")) == 2
