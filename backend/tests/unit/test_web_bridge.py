from datetime import datetime, timedelta, UTC
from pathlib import Path
import runpy

import pytest
from alembic.migration import MigrationContext
from alembic.operations import Operations
from sqlalchemy import create_engine, select, event, inspect
from sqlalchemy.orm import Session

from app.core.exceptions import ForbiddenError
from app.core.security import verify_password
from app.models import Base, Church, User, LiveBroadcast, LivePresence
from app.models.operations import WebBroadcast, AppVisit
from app.scripts.web_bridge import sync
from app.services.live_broadcast_service import LiveBroadcastService
from app.services.web_broadcast import available, record_visit

ROW = dict(idx=17, generation=1, title='2026-12-08', worship='밤예배', link='abcdefghijk')


def test_migration():
    script = runpy.run_path(str(Path(__file__).parents[2]/'alembic/versions/20261208_0025_web_bridge.py'))
    with create_engine('sqlite://').begin() as db:
        with Operations.context(MigrationContext.configure(db)):
            script['upgrade']()
            assert set(inspect(db).get_table_names()) == {'web_broadcasts','app_visits'}
            script['downgrade']()
            assert not inspect(db).get_table_names()


def test_web_controls_and_history(monkeypatch):
    pushes = []
    monkeypatch.setattr('app.scripts.web_bridge.publish',lambda db,kind,item: pushes.append(item.id))
    engine = create_engine('sqlite://')
    Base.metadata.create_all(engine, tables=[m.__table__ for m in
        (Church,User,LiveBroadcast,LivePresence,WebBroadcast,AppVisit)])
    with Session(engine,expire_on_commit=False,autoflush=False) as db:
        @event.listens_for(db,'before_flush')
        def assign_id(session,*_):
            for item in session.new:
                if isinstance(item,LiveBroadcast):
                    item.id = len(pushes)+1
        db.add_all([Church(id=1,name='A',code='a'),Church(id=2,name='B',code='b'),
                    User(id=1,name='성도',password_hash='unused')])
        db.commit()
        cache = {}
        def poll(row, password='123456', **kw):
            sync(db,'sky',1,row,password,cache,**kw)
            db.commit()
        poll(ROW)
        poll(ROW)
        assert pushes == [1]
        service = LiveBroadcastService(db)
        live = service.broadcasts.current(1)
        assert live.youtube_url.endswith(ROW['link'])
        assert db.get(WebBroadcast,2) is None
        assert verify_password('123456',db.get(Church,1).live_entry_password_hash)
        with pytest.raises(ForbiddenError):
            service.set_password(1,'999999')
        now = datetime.now(UTC).replace(tzinfo=None)
        for offset in (0,3,12):
            record_visit(db,live,1,now+timedelta(seconds=offset),timedelta(seconds=7))
            db.commit()
        visits = list(db.scalars(select(AppVisit).order_by(AppVisit.id)))
        assert len(visits)==2 and visits[0].name=='성도'
        assert visits[0].seen_at==now+timedelta(seconds=3)
        bridge = db.get(WebBroadcast,1)
        bridge.checked_at=now-timedelta(minutes=1)
        assert not available(bridge,1) and service.broadcasts.current(1) is None
        poll(dict(ROW,generation=2),'654321')
        assert pushes == [1,2] and live.status=='ended'
        assert verify_password('654321',db.get(Church,1).live_entry_password_hash)
        poll(None)
        assert service.broadcasts.current(1) is None
        poll(None,detach=True)
        assert db.get(WebBroadcast,1) is None
        assert db.get(Church,1).live_entry_password_hash is None
        assert len(list(db.scalars(select(AppVisit))))==2


def test_source_selection_and_global_password():
    from app.scripts.web_bridge import snapshot
    with create_engine('sqlite://').begin() as db:
        db.exec_driver_sql('CREATE TABLE live_list(idx,church,title,worship,link,date_insert,passwd,`use`,`view`)')
        db.exec_driver_sql('CREATE TABLE app_stream_epoch(church,generation)')
        db.exec_driver_sql("INSERT INTO app_stream_epoch VALUES ('sky',4)")
        db.exec_driver_sql("""INSERT INTO live_list VALUES
            (1,'sky','','','a',NULL,'111111','Y','Y'),
            (2,'beer','','','b',NULL,'222222','Y','N'),
            (3,'sky','','','c',NULL,'333333','N','Y')""")
        row, password = snapshot(db,'sky')
        assert (row['link'],row['generation'],password)==('a',4,'222222')
        assert snapshot(db,'beer')==(None,'222222')
