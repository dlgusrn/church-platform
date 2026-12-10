"""Church-specific overrides. Paths are relative to the configured media base."""
from hashlib import sha256
from unicodedata import normalize

import sqlalchemy as sa
from fastapi import HTTPException

rules = sa.Table(
    'nas_media_rules', sa.MetaData(),
    sa.Column('church_id', sa.BigInteger, primary_key=True),
    sa.Column('kind', sa.String(8), primary_key=True),
    sa.Column('digest', sa.String(64), primary_key=True),
    sa.Column('path', sa.Text, nullable=False),
    sa.Column('visible', sa.Boolean, nullable=False),
    sa.Column('title', sa.String(255)),
    sa.Column('day', sa.Date),
    sa.Column('automatic', sa.Boolean, nullable=False),
)


def key(path):
    return normalize('NFC', path).casefold()


def digest(path):
    return sha256(key(path).encode()).hexdigest()


def ancestors(path):
    while path:
        yield path
        path = path.rpartition('/')[0]


class Policy:
    def __init__(self, session, church, kind, data, root, only=None):
        base = data['connection'][kind + '_root'].rstrip('/')
        if not base or not (root == base or root.startswith(base + '/')):
            raise HTTPException(403, '연결 경로를 확인해주세요.')
        self.prefix = root[len(base):].strip('/')
        self.session = session
        self.scope = (rules.c.church_id == church) & (rules.c.kind == kind)
        self.church, self.kind = church, kind
        query = sa.select(rules).where(self.scope)
        if only is not None:
            query = query.where(rules.c.digest.in_([digest(p) for p in ancestors(self.full(only))]))
        self.rows = {key(r.path): r for r in session.execute(query)}

    def full(self, path):
        return '/'.join(filter(None, (self.prefix, path)))

    def visible(self, path):
        return all(self.rows[p].visible for p in ancestors(key(self.full(path))) if p in self.rows)

    def require(self, path):
        if not self.visible(path):
            raise HTTPException(404, '공개되지 않은 항목입니다.')

    def decorate(self, item, manage=False):
        path = item['path']
        row = self.rows.get(key(self.full(path)))
        result = dict(item)
        if row and row.title:
            result['name'] = row.title
        if row and not row.automatic:
            result['recorded_date'] = row.day.isoformat() if row.day else None
        if manage:
            result.update(original=item['name'], title=row.title if row else None,
                          automatic=not row or row.automatic, visible=not row or row.visible,
                          inherited=not self.visible(path.rpartition('/')[0]))
        return result

    def save(self, body):
        path = self.full(body.path)
        values = dict(path=path, visible=body.visible, title=body.title.strip() or None,
                      automatic=body.automatic, day=None if body.automatic else body.day)
        match = self.scope & (rules.c.digest == digest(path))
        if values['visible'] and not values['title'] and values['automatic']:
            self.session.execute(rules.delete().where(match))
        elif key(path) in self.rows:
            self.session.execute(rules.update().where(match).values(**values))
        else:
            self.session.execute(rules.insert().values(church_id=self.church,kind=self.kind,digest=digest(path),**values))
        self.session.commit()


def previously_unpublished(policy, files, prefix):
    """Only list files hidden individually and also unpublished in the old catalog."""
    from app.models.audio import Audio
    from app.models.video import Video

    if policy.kind == 'video':
        query = sa.select(Video.source_ref).where(
            Video.church_id == policy.church, Video.source_type == 'synology',
            Video.is_published.is_(False))
        old = {key(path.lstrip('/')) for path in policy.session.scalars(query)}
    else:
        query = sa.select(Audio.url).where(
            Audio.church_id == policy.church, Audio.published.is_(False))
        old = {key(url[4:].lstrip('/')) for url in policy.session.scalars(query)
               if url.startswith('nas:')}
    matches = {}
    for item in files:
        path = item['path']
        full = key(policy.full(path))
        row = policy.rows.get(full)
        if (path.startswith(prefix) and full in old and row and not row.visible
                and policy.visible(path.rpartition('/')[0])):
            matches[row.digest] = path
    return matches


def publish_reviewed(policy, selected, candidates):
    if not selected or not selected.issubset(candidates):
        raise HTTPException(409, '공개 대상이 변경되었습니다. 현황을 다시 확인해주세요.')
    ids = list(selected)
    for start in range(0, len(ids), 400):
        policy.session.execute(rules.update().where(
            policy.scope, rules.c.digest.in_(ids[start:start+400]),
            rules.c.visible.is_(False)).values(visible=True))
    policy.session.commit()
