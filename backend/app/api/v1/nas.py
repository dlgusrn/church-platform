from concurrent.futures import ThreadPoolExecutor
from threading import RLock
from time import monotonic
from datetime import date, timedelta
from pathlib import PurePosixPath
from typing import Annotated, Literal
from uuid import uuid4

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from pydantic import BaseModel, Field, SecretStr

from app.core.exceptions import AuthenticationError, ForbiddenError
from app.core.security import _create_token, decode_token
from app.dependencies.auth import CurrentUser, DatabaseSession
from app.models.church import Church
from app.models.user import User
from app.services.media_policy import Policy, key, rules, previously_unpublished, publish_reviewed
from app.services import nas_settings as cfg
from app.services.audio_nas import MIME
from app.services.video_sources.synology.parser import recording_date
from app.services.authorization_service import AuthorizationService
from app.services.video_playback_service import (
    PlaybackRangeError, PlaybackStreamDescriptor, PlaybackUpstreamError, VideoPlaybackService,
)

router = APIRouter()
Kind = Literal['video', 'audio']
TYPES = {'audio': MIME, 'video': {'.mp4': 'video/mp4', '.mov': 'video/quicktime', '.m4v': 'video/mp4'}}


class Settings(BaseModel):
    base_url: str = Field(max_length=512)
    username: str = Field(min_length=1, max_length=128)
    password: SecretStr = SecretStr('')
    video_root: str
    audio_root: str
    video: str = ''
    audio: str = ''
    allow_http: bool = False
    version: str


def admin(user, session, church_id):
    if not user.is_platform_admin or not session.get(Church, church_id):
        raise ForbiddenError('Platform administrator required')
    session.close()


@router.get('')
def settings(church_id: int, current_user: CurrentUser, session: DatabaseSession):
    admin(current_user, session, church_id)
    data = cfg.read()
    c = data['connection']
    return {**{k: v for k, v in c.items() if k != 'password'},
            'has_password': bool(c['password']), 'version': data['version'],
            'allow_http': data['allow_http'], **data['shares'].get(str(church_id), {})}


@router.put('')
def save(church_id: int, body: Settings, current_user: CurrentUser, session: DatabaseSession,
         test: bool = False):
    admin(current_user, session, church_id)
    with cfg.LOCK:
        data = cfg.read()
        old = data['connection']
        if body.version != data['version']:
            raise HTTPException(409, '설정이 변경되었습니다. 다시 열어주세요.')
        url = cfg.address(body.base_url, body.allow_http)
        password = body.password.get_secret_value()
        if not password and url == old['base_url'].rstrip('/') and body.username == old['username']:
            password = old['password']
        if not password:
            raise HTTPException(422, '주소나 계정 변경 시 비밀번호를 입력해주세요.')
        c = dict(base_url=url, username=body.username, password=password,
                 video_root=cfg.absolute(body.video_root), audio_root=cfg.absolute(body.audio_root))
        shares = {}
        for kind in TYPES:
            value = getattr(body, kind).strip()
            if value:
                path = cfg.absolute(value)
                root = c[kind + '_root']
                if path != root and not path.startswith(root + '/'):
                    raise HTTPException(422, '앱 공개 폴더는 해당 기본 폴더 안에 있어야 합니다.')
                shares[kind] = path
        others = any(v for k, v in data['shares'].items() if k != str(church_id))
        if others and any(c[k] != old[k] for k in ('base_url', 'video_root', 'audio_root')):
            raise HTTPException(409, '다른 교회의 폴더 공개를 먼저 해제해주세요.')
        for kind in TYPES:
            field = kind + '_root'
            if old[field] and c[field] != old[field] and session.scalar(
                rules.select().with_only_columns(rules.c.digest).where(rules.c.kind == kind, rules.c.visible.is_(False)).limit(1)
            ):
                raise HTTPException(409, '비공개 경로가 있어 기본 폴더를 변경할 수 없습니다. 교회별 공개 폴더를 선택해주세요.')
        if test or shares or c != old:
            cfg.verify(c, shares)
        if not test:
            data['shares'][str(church_id)] = shares
            data.update(connection=c, allow_http=body.allow_http, version=uuid4().hex)
            cfg.write(data)
    return {'ok': True}


def scope(session, user, church_id, kind, manage=False):
    AuthorizationService(session).require_church_permission(
        user_id=user.id, church_id=church_id, permission_code=f"media.{kind}.{'manage' if manage else 'view'}")
    data = cfg.read()
    root = data['shares'].get(str(church_id), {}).get(kind)
    if not root:
        raise HTTPException(404, '공개 폴더가 없습니다.')
    return data, root


# Count independently of browsing. A large archive must never block opening a folder.
_count_lock = RLock()
_count_jobs = {}
_count_pool = ThreadPoolExecutor(max_workers=1, thread_name_prefix='nas-count')


def scan_media(connection, root, kind):
    counts = {}
    files = []
    pending = [root]
    with cfg.client(connection) as nas:
        while pending:
            path = pending.pop()
            counts[path] = 0
            offset = 0
            while True:
                entries, total = nas.list_directory(path, offset=offset)
                for entry in entries:
                    if '/' in entry.name or entry.path != path + '/' + entry.name:
                        continue
                    try:
                        cfg.relative(entry.path[len(root)+1:])
                    except HTTPException:
                        continue
                    if entry.is_dir:
                        pending.append(entry.path)
                    elif PurePosixPath(entry.name).suffix.lower() in TYPES[kind]:
                        counts[path] += 1
                        stamp = recording_date(PurePosixPath(entry.name).stem)
                        files.append(dict(path=entry.path[len(root)+1:], name=entry.name, folder=False,
                                          recorded_date=stamp.date().isoformat() if stamp else None))
                offset += len(entries)
                if not entries or offset >= total:
                    break
    for path in reversed(list(counts)):
        if path != root:
            counts[path.rsplit('/', 1)[0]] += counts[path]
    return counts, files


def scan_job(data, root, kind):
    key = (data['version'], root, kind)
    def finished(job):
        with _count_lock:
            if key in _count_jobs and _count_jobs[key][1] is job:
                job.previous_files = None
                _count_jobs[key] = (monotonic(), job)

    with _count_lock:
        now = monotonic()
        previous = None
        for old, (completed, job) in list(_count_jobs.items()):
            if job.done() and (old[0] != data['version'] or now-completed > (60 if job.exception() else 300)):
                if old == key and not job.exception():
                    previous = job.result()[1]
                del _count_jobs[old]
        if key not in _count_jobs:
            job = _count_pool.submit(scan_media, data['connection'], root, kind)
            job.previous_files = previous
            _count_jobs[key] = (float('inf'), job)
            job.add_done_callback(finished)
        job = _count_jobs[key][1]
    return job


def newest(item):
    return item.get('recorded_date') or '', item['path']


@router.get('/{kind}/folder-counts')
def folder_counts(church_id: int, kind: Kind, current_user: CurrentUser,
                  session: DatabaseSession, folder: str = '', manage: bool = False):
    data, root = scope(session, current_user, church_id, kind, manage)
    prefix = cfg.relative(folder) + '/' if folder else ''
    directory = root + ('/' + folder if folder else '')
    job = scan_job(data, root, kind)
    policy = Policy(session, church_id, kind, data, root)
    if not manage:
        policy.require(folder)
    if not job.done():
        return dict(pending=True, counts={})
    if job.exception():
        raise HTTPException(503, 'NAS 파일 수를 확인하지 못했습니다.')
    folders, files = job.result()
    groups = {}
    for path in folders:
        parent, _, name = path.rpartition('/')
        if parent == directory and (manage or policy.visible(prefix + name)):
            groups[name] = dict(total=0, visible=0, hidden=0)
    direct = dict(total=0, visible=0, hidden=0)
    for item in files:
        path = item['path']
        if not path.startswith(prefix):
            continue
        name, separator, _ = path[len(prefix):].partition('/')
        group = groups.get(name) if separator else direct
        if group is not None:
            group['total'] += 1
            group['visible' if policy.visible(path) else 'hidden'] += 1
    if not manage:
        return dict(pending=False, counts={name: g['visible'] for name,g in groups.items()})
    rows = list(groups.items())
    if direct['total']:
        rows.append(('현재 폴더의 파일',direct))
    summary = {k: sum(g[k] for _,g in rows) for k in direct}
    candidates = previously_unpublished(policy, files, prefix)
    return dict(pending=False, path=directory, summary=summary, groups=rows,
                version=data['version'], candidates=sorted(candidates.items(), key=lambda pair: pair[1]))


class ReviewedFiles(BaseModel):
    version: str
    folder: str = ''
    selected: set[str] = Field(min_length=1, max_length=50000)


@router.post('/{kind}/publish-reviewed')
def publish_files(church_id: int, kind: Kind, body: ReviewedFiles,
                  current_user: CurrentUser, session: DatabaseSession):
    data, root = scope(session, current_user, church_id, kind, True)
    if body.version != data['version']:
        raise HTTPException(409, 'NAS 연결이 변경되었습니다. 다시 확인해주세요.')
    prefix = cfg.relative(body.folder) + '/' if body.folder else ''
    job = scan_job(data, root, kind)
    if not job.done() or job.exception():
        raise HTTPException(409, 'NAS 목록을 다시 확인해주세요.')
    policy = Policy(session, church_id, kind, data, root)
    candidates = previously_unpublished(policy, job.result()[1], prefix)
    publish_reviewed(policy, body.selected, candidates)
    return dict(published=len(body.selected))


@router.get('/video/recent')
def recent_videos(church_id: int, current_user: CurrentUser, session: DatabaseSession):
    data, root = scope(session, current_user, church_id, 'video')
    job = scan_job(data, root, 'video')
    pending = not job.done()
    if pending:
        raw = getattr(job, 'previous_files', None) or []
    elif job.exception():
        return dict(pending=False, items=[], unavailable=True)
    else:
        raw = job.result()[1]
    policy = Policy(session, church_id, 'video', data, root)
    visible = (policy.decorate(item) for item in raw if policy.visible(item['path']))
    files = sorted(visible, key=newest, reverse=True)[:3]
    return dict(pending=pending, items=[
        dict(id='nas/'+f['path'], church_id=church_id, source_type='synology', title=f['name'],
             nas_path=f['path'], is_published=True, recorded_at=f.get('recorded_date')) for f in files])


@router.get('/{kind}/search')
def search(church_id: int, kind: Kind, current_user: CurrentUser, session: DatabaseSession,
           q: str = Query(min_length=1,max_length=150), offset: int = Query(0,ge=0), manage: bool=False):
    data, root = scope(session,current_user,church_id,kind,manage)
    job = scan_job(data,root,kind)
    if not job.done():
        return dict(pending=True,items=[],next_offset=None)
    if job.exception():
        raise HTTPException(503,'NAS 검색 목록을 만들지 못했습니다.')
    policy = Policy(session,church_id,kind,data,root)
    terms = key(q).split()
    matches = []
    for raw in job.result()[1]:
        if not manage and not policy.visible(raw['path']):
            continue
        item = policy.decorate(raw,manage)
        day = item.get('recorded_date') or ''
        text = key(' '.join([raw['path'], item['name'], day, day.replace('-', '')]))
        if all(t in text for t in terms):
            matches.append(item)
    matches.sort(key=newest,reverse=True)
    return dict(pending=False,items=matches[offset:offset+100],total=len(matches),
                next_offset=offset+100 if offset+100<len(matches) else None,version=data['version'])


@router.get('/{kind}/folders')
def folders(church_id: int, kind: Kind, current_user: CurrentUser, session: DatabaseSession,
            folder: str = '', offset: int = Query(0, ge=0), manage: bool=False):
    data, root = scope(session, current_user, church_id, kind, manage)
    if folder:
        cfg.relative(folder)
    if not manage:
        Policy(session,church_id,kind,data,root,folder).require(folder)
    session.close()
    result = listing(data, root, kind, folder, offset)
    policy = Policy(session,church_id,kind,data,root)
    if not manage:
        policy.require(folder)
    else:
        result.update(version=data['version'],hidden=not policy.visible(folder))
    result['items'] = [policy.decorate(i,manage) for i in result['items']
                       if manage or policy.visible(i['path'])]
    return result


class Edit(BaseModel):
    version: str
    path: str
    visible: bool
    title: str = Field(default='',max_length=255)
    automatic: bool = True
    day: date | None = None


@router.put('/{kind}/settings')
def change(church_id: int, kind: Kind, body: Edit, current_user: CurrentUser, session: DatabaseSession):
    data,root = scope(session,current_user,church_id,kind,True)
    if body.version != data['version']:
        raise HTTPException(409,'연결 폴더가 변경되었습니다. 다시 열어주세요.')
    cfg.relative(body.path)
    Policy(session,church_id,kind,data,root,body.path).save(body)
    return {'ok':True}


def listing(data, root, kind, folder, offset):
    path = root + ('/' + cfg.relative(folder) if folder else '')
    try:
        with cfg.client(data['connection']) as nas:
            entries, total = nas.list_directory(path, offset=offset, limit=100)
    except Exception:
        raise HTTPException(503, 'NAS 폴더를 열 수 없습니다.') from None
    items = []
    for entry in entries:
        if '/' in entry.name or entry.path != path + '/' + entry.name:
            continue
        try:
            name = cfg.relative(entry.name)
        except HTTPException:
            continue
        if entry.is_dir or PurePosixPath(name).suffix.lower() in TYPES[kind]:
            item = dict(name=name, folder=entry.is_dir, path='/'.join(filter(None, [folder, name])))
            if not entry.is_dir:
                date = recording_date(PurePosixPath(name).stem)
                if date:
                    item['recorded_date'] = date.date().isoformat()
            items.append(item)
    items.sort(key=lambda x: (not x['folder'], x['name'].casefold()))
    end = offset + len(entries)
    return dict(items=items, next_offset=end if entries and end < total else None)


class File(BaseModel):
    path: str


def file_type(kind, path):
    mime = TYPES[kind].get(PurePosixPath(cfg.relative(path)).suffix.lower())
    if not mime:
        raise HTTPException(422, '지원하지 않는 파일입니다.')
    return mime


@router.post('/{kind}/playback-session')
def playback(church_id: int, kind: Kind, body: File, current_user: CurrentUser, session: DatabaseSession):
    data, root = scope(session, current_user, church_id, kind)
    file_type(kind, body.path)
    Policy(session,church_id,kind,data,root,body.path).require(body.path)
    return dict(token=_create_token(current_user.id, 'nas_playback', timedelta(hours=3),
                auth_version=current_user.auth_version,
                nas_scope=[church_id, kind, data['version'], body.path]))


def authorize(church_id: int, kind: Kind, session: DatabaseSession,
              token: str = Header('', alias='X-Playback-Token')):
    claims = decode_token(token, 'nas_playback')
    user = session.get(User, int(claims['sub']))
    if not user or not user.is_active or user.auth_version != claims.get('auth_version'):
        raise AuthenticationError('Invalid session')
    data, root = scope(session, user, church_id, kind)
    session.close()
    cid, media, version, path = claims['nas_scope']
    if (cid, media, version) != (church_id, kind, data['version']):
        raise AuthenticationError('Expired folder access')
    Policy(session,church_id,kind,data,root,path).require(path)
    session.close()
    return root + '/' + path, file_type(kind, path), data['connection']


@router.api_route('/{kind}/stream', methods=['GET', 'HEAD'], include_in_schema=False)
async def stream(request: Request, source: Annotated[tuple, Depends(authorize)]):
    path, mime, connection = source
    try:
        response = await VideoPlaybackService(None).stream_prepared(
            PlaybackStreamDescriptor('nas-folder', path), range_header=request.headers.get('range'),
            method=request.method, connection=connection)
    except PlaybackRangeError as exc:
        raise HTTPException(416, 'Invalid range', headers=getattr(exc, 'headers', None)) from None
    except PlaybackUpstreamError as exc:
        raise HTTPException(exc.status_code, 'Media unavailable') from None
    response.headers['Content-Type'] = mime
    response.headers['Cache-Control'] = 'private, no-store'
    return response


@router.get('/{kind}/directories')
def directories(church_id: int, kind: Kind, current_user: CurrentUser, session: DatabaseSession,
                folder: str = '', offset: int = Query(0, ge=0)):
    admin(current_user, session, church_id)
    data = cfg.read()
    root = data['connection'][kind + '_root']
    if not root or not data['connection']['base_url']:
        raise HTTPException(422, '먼저 NAS 연결 정보를 저장해주세요.')
    return listing(data, cfg.absolute(root), kind, folder, offset)


@router.post('/{kind}/upload')
async def upload(church_id: int, kind: Kind, current_user: CurrentUser, session: DatabaseSession,
                 request: Request, path: str, version: str):
    from starlette.concurrency import run_in_threadpool
    from app.services.video_sources.synology.client import SynologyError

    data, root = await run_in_threadpool(scope, session, current_user, church_id, kind, True)
    await run_in_threadpool(session.close)
    if version != data['version']:
        raise HTTPException(409, '연결 폴더가 변경되었습니다.')
    mime = file_type(kind, path)
    folder, _, name = path.rpartition('/')
    if '"' in name or len(name.encode()) > 255:
        raise HTTPException(422, '파일 이름을 확인해주세요.')
    length = request.headers.get('content-length', '')
    if not length.isdigit() or not 0 < int(length) <= 16 * 1024**3:
        raise HTTPException(413, '파일 크기를 확인해주세요. 최대 16GB입니다.')
    nas = cfg.client(data['connection'])
    try:
        await run_in_threadpool(nas.connect)
        await nas.upload(root + ('/'+folder if folder else ''), name, mime, int(length), request.stream())
    except SynologyError as exc:
        if exc.error_code == 1805:
            raise HTTPException(409, '같은 이름의 파일이 있습니다.') from None
        raise HTTPException(502, '업로드 실패. 같은 이름의 파일과 NAS 쓰기 권한을 확인해주세요.') from None
    except Exception:
        raise HTTPException(502, 'NAS 업로드에 실패했습니다.') from None
    finally:
        await run_in_threadpool(nas.close)
    with _count_lock:
        for cache_key in list(_count_jobs):
            if cache_key[2] == kind:
                _count_jobs.pop(cache_key)
    return {'ok': True}
