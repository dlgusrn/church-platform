"""Run independently of LIVE. Source uploads have immutable random filenames."""
import argparse
import io
import os
import re
import subprocess
import tempfile
import time
from datetime import UTC, datetime, timedelta
from html.parser import HTMLParser
from pathlib import Path

from PIL import Image
from sqlalchemy import create_engine, select, text

from app.core.database import get_session_factory
from app.models.membership import ChurchMembership
from app.models.notice import Notice
from app.services.authorization_service import AuthorizationService
from app.services.notifications import publish


class Body(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []
        self.links = []

    def handle_data(self, data):
        self.parts.append(data)

    def handle_starttag(self, tag, attrs):
        if tag in ("br", "p", "div", "li", "tr"):
            self.parts.append("\n")
        if tag == "a":
            self.links.append(dict(attrs).get("href") or "")

    def handle_endtag(self, tag):
        if tag in ("p", "div", "li", "tr"):
            self.parts.append("\n")
        if tag == "a" and self.links:
            url = self.links.pop()
            if url.startswith(("https://", "http://")):
                self.parts.append(f" ({url})")


def image(root, name):
    if not re.fullmatch(r"[a-zA-Z0-9_-]+\.(jpg|jpeg|png|gif)", name, re.I):
        raise ValueError("invalid attachment")
    remote = os.getenv("WEB_NOTICE_SFTP")
    if remote:
        if not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.@-]*", remote) or not re.fullmatch(r"/[a-zA-Z0-9_./-]*", str(root)):
            raise ValueError("invalid SFTP settings")
        with tempfile.TemporaryDirectory() as folder:
            subprocess.run(["sftp", "-q", "-oStrictHostKeyChecking=yes", "-oConnectTimeout=5",
                            "-b", "-", remote], cwd=folder, timeout=30, check=True,
                           input=f'get "{root / name}" attachment\n', text=True)
            return read_image(Path(folder) / "attachment")
    return read_image(root / name)


def read_image(path):
    if path.is_symlink():
        raise ValueError("invalid attachment")
    with path.open("rb") as stream:
        data = stream.read(5242881)
    if len(data) > 5242880:
        raise ValueError("oversize attachment")
    with Image.open(io.BytesIO(data), formats=["JPEG", "PNG", "GIF"]) as img:
        mime = Image.MIME[img.format]
        img.verify()
    return mime, data


def active(db, today):
    return db.execute(text("""
        SELECT idx,title,contents,attached,insert_date FROM notice
        WHERE enable='Y' AND DATE(start_date)<=:today AND DATE(end_date)>=:today
        ORDER BY idx
    """), {"today": today}).mappings().all()


def mirror(session, member_id, rows, root, check=False, silent=False):
    member = session.get(ChurchMembership, member_id)
    if not member or not member.church.is_active or not member.user.is_active:
        raise ValueError("invalid publishing membership")
    auth = AuthorizationService(session)
    ids = dict(user_id=member.user_id, church_id=member.church_id)
    auth.require_approved_membership(**ids)
    auth.require_church_permission(**ids, permission_code="notice.create")
    existing = {n.web_id: n for n in session.scalars(select(Notice).where(
        Notice.church_id == member.church_id, Notice.web_id.is_not(None)))}
    errors = []
    for row in rows:
        key = row["idx"]
        item = existing.pop(key, None)
        new = item is None
        if new:
            stamp = row["insert_date"]
            item = Notice(web_id=key, church_id=member.church_id,
                          published_at=stamp - timedelta(hours=9) if stamp else datetime.now(UTC))
        body = Body()
        body.feed(row["contents"] or "")
        body.close()
        item.title = row["title"]
        item.content = re.sub(r"\n{3,}", "\n\n", "".join(body.parts)).strip()
        item.author_membership_id = member_id
        name = row["attached"] or None
        if check or name != item.image_name:
            try:
                item.image_type, item.image_data = image(root, name) if name else (None, None)
                item.image_name = name
            except (subprocess.SubprocessError, OSError, ValueError, SyntaxError, Image.DecompressionBombError) as exc:
                item.image_type = item.image_data = item.image_name = None
                errors.append((key, type(exc).__name__))
        if new and not check:
            session.add(item)
            if not silent:
                publish(session, "notice", item)
    for item in existing.values():
        session.delete(item)
    return errors


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--initial", action="store_true", help="Import once without notifications")
    parser.add_argument("--members", action="store_true")
    args = parser.parse_args()
    if args.members:
        with get_session_factory()() as session:
            for member in session.scalars(select(ChurchMembership)):
                if member.user.name.startswith("웹 관리 #"):
                    print(member.id, member.church.name, member.user.name)
        return
    engine = create_engine(os.environ["WEB_DATABASE_URL"], pool_pre_ping=True, hide_parameters=True)
    factory = get_session_factory()
    members = [int(x) for x in os.environ["WEB_NOTICE_MEMBERS"].split(",")]
    root = Path(os.environ["WEB_NOTICE_DIR"])
    while True:
        failed = False
        try:
            with engine.connect() as db:
                rows = active(db, (datetime.now(UTC) + timedelta(hours=9)).date())
            for member in members:
                with factory() as session:
                    errors = mirror(session, member, rows, root, args.check, args.initial)
                    if args.check:
                        print("church", session.get(ChurchMembership, member).church.name, "active", len(rows))
                        session.rollback()
                    else:
                        session.commit()
                    if errors:
                        print("attachment errors", errors, flush=True)
                        failed = True
        except Exception as exc:
            print("notice bridge failed", type(exc).__name__, flush=True)
            failed = True
        if args.check or args.once or args.initial:
            raise SystemExit(int(failed))
        time.sleep(15)


if __name__ == "__main__":
    main()
