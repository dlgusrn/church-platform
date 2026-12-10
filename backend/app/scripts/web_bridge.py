"""One worker per installation. Never log source SQL parameters or credentials."""
import argparse
import os
import re
import time
from datetime import UTC, date, datetime, timedelta

from sqlalchemy import create_engine, delete, select, text, update

from app.core.database import get_session_factory
from app.core.security import hash_password, verify_password
from app.models import Church, LiveBroadcast, LivePresence
from app.models.enums import LiveBroadcastStatus as Status, LiveWorshipType as Worship
from app.models.operations import AppVisit, WebBroadcast
from app.services.notifications import publish

KST = timedelta(hours=9)
TYPES = {"낮예배": Worship.DAY, "밤예배": Worship.NIGHT, "11시기도": Worship.PRAYER_11}


def snapshot(db, code):
    # Same global selection as PHP User_model::getLivePassword.
    password = db.scalar(text("SELECT passwd FROM live_list WHERE `use`='Y' ORDER BY idx DESC LIMIT 1"))
    row = db.execute(text("""
        SELECT l.idx,l.title,l.worship,l.link,l.date_insert,COALESCE(e.generation,0) AS generation
        FROM live_list l LEFT JOIN app_stream_epoch e ON e.church=l.church
        WHERE l.church=:code AND l.`use`='Y' AND l.`view`='Y' ORDER BY l.idx DESC LIMIT 1
    """), {"code": code}).mappings().first()
    return row, str(password or os.getenv("WEB_FALLBACK_PASSWORD", ""))


def sync(session, code, church_id, row, password, cache, *, detach=False):
    now = datetime.now(UTC).replace(tzinfo=None)
    church = session.scalar(select(Church).where(Church.id == church_id).with_for_update())
    if not church or not church.is_active:
        raise ValueError("inactive church")
    bridge = session.get(WebBroadcast, church_id)
    if bridge is None:
        if detach:
            return
        bridge = WebBroadcast(church_id=church_id, code=code, checked_at=now, previous_hash=church.live_entry_password_hash)
        session.add(bridge)
    if bridge.code != code:
        raise ValueError("church mapping changed")
    live = session.scalar(select(LiveBroadcast).where(LiveBroadcast.church_id == church_id,
        LiveBroadcast.status == Status.LIVE).with_for_update())
    if live and live.id != bridge.broadcast_id:
        raise RuntimeError("stop the existing app broadcast before activation")
    source = None if not row or detach else f"{row['idx']}:{row['generation']}:{row['link']}"
    if live and (source != bridge.source or not source):
        live.status, live.ended_at = Status.ENDED, now
        session.execute(delete(LivePresence).where(LivePresence.broadcast_id == live.id))
        live = None
    if detach:
        church.live_entry_password_hash = bridge.previous_hash
        session.delete(bridge)
        return
    if not re.fullmatch('[0-9]{6}', password):
        # Keep approved viewers online. Never substitute an unrelated app password.
        password = ''
    if cache.get(code) != (password, church.live_entry_password_hash):
        old = church.live_entry_password_hash
        church.live_entry_password_hash = (old if old and password and verify_password(password, old)
                                           else hash_password(password) if password else None)
        cache[code] = (password, church.live_entry_password_hash)
    if row:
        if not re.fullmatch(r'[A-Za-z0-9_-]{11}', row['link']):
            raise ValueError("invalid YouTube id")
        new = live is None
        if new:
            live = LiveBroadcast(church_id=church_id, status=Status.LIVE, started_at=now, run_number=1)
            session.add(live)
        try:
            live.broadcast_date = date.fromisoformat(str(row['title'])[:10])
        except ValueError:
            live.broadcast_date = row['date_insert'].date()
        label = str(row['worship'] or '예배')[:100]
        live.worship_type = TYPES.get(label, Worship.CUSTOM)
        live.custom_worship_name = label if live.worship_type == Worship.CUSTOM else None
        live.youtube_url = 'https://youtu.be/' + row['link']
        session.flush()
        if new:
            publish(session, 'live', live)
    bridge.source, bridge.broadcast_id, bridge.checked_at = source, live.id if live else None, now


def export(factory, engine, code, church_id):
    with factory() as session:
        visits = list(session.scalars(select(AppVisit).where(AppVisit.church_id == church_id,
            AppVisit.pending.is_(True)).order_by(AppVisit.seen_at.desc()).limit(500)))
    if not visits:
        return
    with engine.begin() as db:
        db.execute(text("""INSERT INTO app_live_history(idx,church,name,login_date,last_seen)
            VALUES (:id,:code,:name,:entered,:seen)
            ON DUPLICATE KEY UPDATE last_seen=GREATEST(last_seen,VALUES(last_seen))"""),
            [dict(id=v.id, code=code, name=v.name, entered=v.entered_at+KST, seen=v.seen_at+KST)
             for v in visits])
    with factory.begin() as session:
        for v in visits:
            session.execute(update(AppVisit).where(AppVisit.id == v.id,
                AppVisit.seen_at == v.seen_at).values(pending=False))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--once', action='store_true')
    parser.add_argument('--detach', action='store_true')
    parser.add_argument('--check', action='store_true', help='Read-only mapping and source check')
    parser.add_argument('--list', action='store_true')
    args = parser.parse_args()
    if args.check and args.detach:
        parser.error('choose --check or --detach')
    factory = get_session_factory()
    if args.list:
        with factory() as session:
            for row in session.execute(select(Church.id, Church.name)):
                print(*row)
        return
    pairs = [part.split('=') for part in os.environ['WEB_CHURCHES'].split(',')]
    mapping = {key: int(value) for key, value in pairs}
    if not mapping.keys() <= {'sky','beer'} or len(set(mapping.values())) != len(pairs):
        raise ValueError('invalid WEB_CHURCHES')
    if args.once and args.detach:
        parser.error('choose --once or --detach')
    if not args.detach:
        engine = create_engine(os.environ['WEB_DATABASE_URL'], pool_pre_ping=True, hide_parameters=True,
            connect_args=dict(connect_timeout=3, read_timeout=5, write_timeout=5))
    cache = {}
    while True:
        failed = False
        for code, church_id in mapping.items():
            try:
                row, password = None, ''
                if not args.detach:
                    with engine.begin() as db:
                        row, password = snapshot(db, code)
                if args.check:
                    with factory() as session:
                        church = session.get(Church, church_id)
                        if not church or not church.is_active:
                            raise ValueError("inactive church")
                        print(code, church.id, church.name, "LIVE" if row else "OFF",
                              "password ready" if re.fullmatch('[0-9]{6}', password) else "password unavailable")
                        if row and (not re.fullmatch('[0-9]{6}', password) or
                                    not re.fullmatch('[A-Za-z0-9_-]{11}', row['link'])):
                            raise ValueError("invalid active broadcast")
                    with engine.connect() as db:
                        db.execute(text("SELECT idx FROM app_live_history LIMIT 0"))
                    continue
                with factory.begin() as session:
                    sync(session, code, church_id, row, password, cache, detach=args.detach)
                if not args.detach:
                    export(factory, engine, code, church_id)
            except Exception as exc:
                failed = True
                reason = str(exc) if type(exc) is RuntimeError else type(exc).__name__
                print(f'{code} integration failed: {reason}', flush=True)
        if args.once or args.detach or args.check:
            raise SystemExit(int(failed))
        time.sleep(1)


if __name__ == '__main__':
    main()
