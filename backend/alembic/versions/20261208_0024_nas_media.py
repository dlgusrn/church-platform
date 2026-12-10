"""Keep existing NAS publication decisions, titles and dates without moving files."""
from hashlib import sha256
from unicodedata import normalize
from datetime import datetime, timedelta, timezone
from alembic import op
import sqlalchemy as sa

revision = '20261208_0024'
down_revision = '20261208_0023'
branch_labels = depends_on = None


def upgrade():
    db = op.get_bind()
    if not sa.inspect(db).has_table('nas_media_rules'):
        op.create_table('nas_media_rules',
            sa.Column('church_id', sa.BigInteger, sa.ForeignKey('churches.id', ondelete='CASCADE'), primary_key=True),
            sa.Column('kind', sa.String(8), primary_key=True),
            sa.Column('digest', sa.String(64), primary_key=True),
            sa.Column('path', sa.Text, nullable=False),
            sa.Column('visible', sa.Boolean, nullable=False),
            sa.Column('title', sa.String(255)),
            sa.Column('day', sa.Date),
            sa.Column('automatic', sa.Boolean, nullable=False))
    table = sa.Table('nas_media_rules', sa.MetaData(), autoload_with=db)
    rows = {}
    for kind, sql in [('video', "SELECT church_id,source_ref,title,is_published,recorded_at FROM videos WHERE source_type='synology'"),
                      ('audio', "SELECT church_id,url,title,published,NULL FROM audio_items WHERE url LIKE 'nas:%'")]:
        for church, ref, title, visible, stamp in db.execute(sa.text(sql)):
            path = (ref[4:] if kind == 'audio' else ref).lstrip('/')
            digest = sha256(normalize('NFC', path).casefold().encode()).hexdigest()
            identity = (church,kind,digest)
            if identity in rows and not rows[identity]['visible']:
                continue
            if isinstance(stamp, str):
                stamp = datetime.fromisoformat(stamp)
            if stamp and stamp.tzinfo is None:
                stamp = stamp.replace(tzinfo=timezone.utc)
            day = stamp.astimezone(timezone(timedelta(hours=9))).date() if stamp else None
            rows[identity] = dict(church_id=church,kind=kind,digest=digest,path=path,
                                  title=title,visible=visible,day=day,automatic=not day)
    existing = set(db.execute(sa.select(table.c.church_id,table.c.kind,table.c.digest)).tuples())
    batch = [v for k,v in rows.items() if k not in existing]
    for i in range(0,len(batch),250):
        db.execute(table.insert(),batch[i:i+250])


def downgrade():
    # Preserve privacy decisions for re-upgrade.
    pass
