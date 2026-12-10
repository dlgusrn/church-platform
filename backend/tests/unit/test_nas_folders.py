from contextlib import nullcontext
from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from fastapi.testclient import TestClient
from fastapi.responses import Response

from app.main import app
from app.dependencies.auth import get_current_user
from app.core.database import get_db
from app.api.v1 import nas
from app.services.video_sources.synology.client import SynologyEntry

BASE = '/api/v1/churches/1/nas'
BODY = dict(base_url='http://example.org:5555/#/signin', allow_http=True,
            username='reader', password='private-pass', version='', video_root='/video',
            audio_root='/music', video='/video/교회', audio='/music')


@pytest.fixture
def api(tmp_path, monkeypatch):
    monkeypatch.setenv('STATE_DIRECTORY', str(tmp_path))
    monkeypatch.setattr(nas.cfg.socket, 'getaddrinfo', lambda host, *a, **kw: [(0,0,0,'',(host if host == '127.0.0.1' else '192.168.1.10',0))])
    user = SimpleNamespace(id=1, is_platform_admin=True, is_active=True, auth_version=1)
    import sqlalchemy as sa
    from sqlalchemy.orm import Session
    from app.services.media_policy import rules
    engine = sa.create_engine('sqlite://',poolclass=sa.pool.StaticPool,connect_args={'check_same_thread':False})
    rules.create(engine)
    with engine.begin() as conn:
        conn.exec_driver_sql('CREATE TABLE videos(church_id,source_type,source_ref,is_published)')
        conn.exec_driver_sql('CREATE TABLE audio_items(church_id,url,published)')
        conn.exec_driver_sql("INSERT INTO videos VALUES(1,'synology','교회/A/0.mp4',0),(1,'synology','교회/B/y.mp4',0)")
        conn.exec_driver_sql("INSERT INTO audio_items VALUES(1,'nas:A/0.mp3',0),(1,'nas:B/y.mp3',0)")
    db = Session(engine)
    db.get = Mock()
    db.get.return_value = user
    def listing(path, **kwargs):
        if path.endswith('/missing'):
            raise ValueError()
        return [SynologyEntry(path+'/'+name, name, folder) for name, folder in [
            ('설교', True), ('제목.MP4', False), ('찬양.mp3', False), ('@eaDir', True),
            ('../secret', True), ('other.txt', False)]], 108
    monkeypatch.setattr(nas.cfg, 'client', lambda c: nullcontext(SimpleNamespace(list_directory=listing)))
    monkeypatch.setattr(nas.AuthorizationService, 'require_church_permission', lambda *a, **kw: None)
    app.dependency_overrides[get_db] = lambda: db
    app.dependency_overrides[get_current_user] = lambda: user
    try:
        with TestClient(app) as client:
            yield client, user
    finally:
        db.close()
        engine.dispose()
        del app.dependency_overrides[get_db], app.dependency_overrides[get_current_user]


def test_config(api):
    c, user = api
    assert c.put(BASE+'?test=true', json=BODY).is_success
    assert not nas.cfg.location().exists()
    assert c.put(BASE, json=BODY).is_success
    assert nas.cfg.location().stat().st_mode & 0o777 == 0o600
    s = c.get(BASE).json()
    assert 'password' not in s and s['has_password']
    assert s['base_url']=='http://example.org:5555'
    assert nas.cfg.get_settings().synology_video_root=='/video'
    assert c.put(BASE, json=BODY).status_code==409
    assert c.put(BASE, json=dict(s,base_url='https://other.example')).status_code==422
    assert c.put(BASE, json=dict(s,video='/video/missing')).status_code==503
    assert c.get(BASE).json()==s
    assert c.put(BASE,json=s).is_success
    user.is_platform_admin=False
    assert c.get(BASE).status_code==403
    assert c.put(BASE,json=s).status_code==403
    assert c.get(BASE+'/video/directories').status_code==403


@pytest.mark.parametrize('bad',[
    dict(base_url='http://127.0.0.1'),dict(allow_http=False),dict(video='/videos'),dict(video='/video/../a'),
    dict(audio='/music/@eaDir'),dict(base_url='https://u:p@example.org'),
    dict(video_root='/'),dict(base_url='file:///tmp'),dict(username=''),
])
def test_invalid(api,bad):
    c,_=api
    response=c.put(BASE,json=dict(BODY,**bad))
    assert response.status_code==422
    assert BODY['password'] not in response.text


@pytest.mark.parametrize('kind,name',[('video','제목.MP4'),('audio','찬양.mp3')])
def test_tree(api,kind,name):
    c,_=api
    assert c.put(BASE,json=BODY).is_success
    path=BASE+'/'+kind+'/folders'
    data=c.get(path,params={'folder':'하위'}).json()
    assert [r['name'] for r in data['items']]==['설교',name]
    assert data['items'][1]['path']=='하위/'+name
    assert data['next_offset']==6
    assert c.get(path.replace('/1/','/2/')).status_code==404
    assert c.get(path,params={'folder':'../escape'}).status_code==422
    preview=c.get(BASE+'/'+kind+'/directories',params={'folder':'하위'}).json()
    assert preview==data


def test_playback(api,monkeypatch):
    c,user=api
    async def stream(self,descriptor,**kw):
        assert descriptor.absolute_path=='/video/교회/설교/제목.MP4'
        assert kw['range_header']=='bytes=0-2'
        return Response(b'abc',status_code=206)
    monkeypatch.setattr(nas.VideoPlaybackService,'stream_prepared',stream)
    assert c.put(BASE,json=BODY).is_success
    url=BASE+'/video/playback-session'
    for bad in ['../other.mp4','a.mp3','/video/b.mp4','.private/a.mp4']:
        assert c.post(url,json={'path':bad}).status_code==422
    token=c.post(url,json={'path':'설교/제목.MP4'}).json()['token']
    headers={'X-Playback-Token':token,'Range':'bytes=0-2'}
    path=BASE+'/video/stream'
    assert c.get(path,headers=headers).status_code==206
    assert c.head(path,headers=headers).headers['content-type']=='video/mp4'
    assert c.get(path.replace('/video/','/audio/'),headers=headers).status_code==401
    user.auth_version+=1
    assert c.get(path,headers=headers).status_code==401
    user.auth_version-=1
    assert c.put(BASE,json=dict(c.get(BASE).json(),video='')).is_success
    assert c.get(path,headers=headers).status_code==404


def test_video_folder_preserves_filename_and_reports_only_known_dates(monkeypatch):
    names = ['261201낮w_김영식.mp4', '행사(2014년).mp4']
    entries = [SynologyEntry('/video/'+name, name, False) for name in names]
    client = Mock()
    client.list_directory.return_value = entries, len(entries)
    monkeypatch.setattr(nas.cfg, 'client', lambda _: nullcontext(client))
    items = nas.listing({'connection': {}}, '/video', 'video', '', 0)['items']
    assert items[0]['name'] == names[0]
    assert items[0]['recorded_date'] == '2026-12-01'
    assert 'recorded_date' not in items[1]


def test_counts_use_actual_tree_and_all_pages(monkeypatch):
    pages = {
        ('/root', 0): [('새이름', True), ('@eaDir', True), ('empty', True)],
        ('/root/empty', 0): [],
        ('/root/새이름', 0): [('임의 단계', True)],
        ('/root/새이름/임의 단계', 0): [('a.mp4', False)],
        ('/root/새이름/임의 단계', 1): [('b.MOV', False), ('c.txt', False)],
    }

    def listing(path, offset=0):
        entries = [SynologyEntry(path+'/'+n, n, d) for n, d in pages[path, offset]]
        return entries, 3 if path.endswith('임의 단계') else len(entries)

    monkeypatch.setattr(nas.cfg, 'client', lambda _: nullcontext(SimpleNamespace(list_directory=listing)))
    assert nas.scan_media({}, '/root', 'video')[0] == {
        '/root': 2, '/root/새이름': 2, '/root/새이름/임의 단계': 2, '/root/empty': 0,
    }


def test_counts_respect_connected_church_and_folder(api, monkeypatch):
    from concurrent.futures import Future
    from time import monotonic

    c, _ = api
    assert c.put(BASE, json=BODY).is_success
    job = Future()
    job.set_result(({'/video/교회/새폴더': 8, '/video/교회/새폴더/하위': 3}, [dict(path='새폴더/'+('하위/' if i<3 else '')+str(i)) for i in range(8)]))
    key = (nas.cfg.read()['version'], '/video/교회', 'video')
    monkeypatch.setattr(nas, '_count_jobs', {key: (monotonic(), job)})
    path = BASE+'/video/folder-counts'
    assert c.get(path).json()['counts'] == {'새폴더': 8}
    assert c.get(path, params={'folder': '새폴더'}).json()['counts'] == {'하위': 3}
    assert c.get(path.replace('/1/', '/2/')).status_code == 404
    assert c.get(path, params={'folder': '../other'}).status_code == 422


def test_audio_dates_and_counts_exclude_video(monkeypatch):
    names = ['261201낮.mp3', '행사.mp3', '영상.mp4']
    client = Mock()
    client.list_directory.return_value = [
        SynologyEntry('/music/'+name, name, False) for name in names
    ], len(names)
    monkeypatch.setattr(nas.cfg, 'client', lambda _: nullcontext(client))
    items = nas.listing({'connection': {}}, '/music', 'audio', '', 0)['items']
    assert [item['name'] for item in items] == names[:2]
    assert items[0]['recorded_date'] == '2026-12-01'
    assert 'recorded_date' not in items[1]
    assert nas.scan_media({}, '/music', 'audio')[0] == {'/music': 2}


def test_recent_scans_all_folders_and_pages_before_limiting(monkeypatch):
    pages = {
        ('/root', 0): [('행사', True), ('설교', True), ('날짜없음.mp4', False)],
        ('/root/행사', 0): [('행사(2026년12월8일).mp4', False)],
        ('/root/설교', 0): [('261201밤.mp4', False), ('261207밤.mp4', False)],
        ('/root/설교', 2): [('261206낮.mp4', False), ('261209음성.mp3', False)],
    }

    def listing(path, offset):
        rows = [SynologyEntry(path+'/'+n, n, d) for n, d in pages[path, offset]]
        return rows, 4 if path.endswith('설교') else len(rows)

    monkeypatch.setattr(nas.cfg, 'client', lambda _: nullcontext(SimpleNamespace(list_directory=listing)))
    counts, recent = nas.scan_media({}, '/root', 'video')
    assert counts['/root'] == 5
    assert [(i["recorded_date"],i["path"]) for i in sorted(recent,key=nas.newest,reverse=True)[:3]] == [
        ('2026-12-08', '행사/행사(2026년12월8일).mp4'),
        ('2026-12-07', '설교/261207밤.mp4'),
        ('2026-12-06', '설교/261206낮.mp4'),
    ]


def test_recent_waits_for_shared_scan_and_checks_church(api, monkeypatch):
    from concurrent.futures import Future
    c, _ = api
    assert c.put(BASE,json=BODY).is_success
    job = Future()
    monkeypatch.setattr(nas,'scan_job',lambda *args:job)
    path = BASE+'/video/recent'
    assert c.get(path).json() == dict(pending=True, items=[])
    job.set_result(({}, [dict(recorded_date='2026-12-08',path='설교/261208밤.mp4',name='밤')]))
    result = c.get(path).json()
    assert not result['pending']
    assert result['items'][0]['nas_path'] == '설교/261208밤.mp4'
    assert c.get(path.replace('/1/','/2/')).status_code == 404

@pytest.mark.parametrize('kind,name',[('video','제목.MP4'),('audio','찬양.mp3')])
def test_visibility_everywhere(api,monkeypatch,kind,name):
    from concurrent.futures import Future
    c,_=api
    assert c.put(BASE,json=BODY).is_success
    base=BASE+'/'+kind
    path='설교/'+name
    job=Future()
    job.set_result(({},[dict(path=path,name=name,folder=False)]))
    monkeypatch.setattr(nas,'scan_job',lambda *args:job)
    edit=dict(version=c.get(BASE).json()['version'],path=path,visible=True,
              title='주일',automatic=False,day='2026-01-01')
    assert c.put(base+'/settings',json=edit).is_success
    assert c.get(base+'/search?q=주일').json()['items'][0]['recorded_date']=='2026-01-01'
    assert c.get(base+'/search?q=20260101').json()['items'][0]['name']=='주일'
    token=c.post(base+'/playback-session',json=dict(path=path)).json()['token']
    assert c.put(base+'/settings',json=dict(edit,path='설교',visible=False)).is_success
    assert c.get(base+'/folders',params=dict(folder='설교')).status_code==404
    assert c.get(base+'/folders',params=dict(folder='설교',manage=True)).json()['items'][1]['inherited']
    assert c.get(base+'/search?q=주일').json()['items']==[]
    assert c.post(base+'/playback-session',json=dict(path=path)).status_code==404
    assert c.get(base+'/stream',headers={'X-Playback-Token':token}).status_code==404
    if kind=='video':
        assert c.get(base+'/recent').json()['items']==[]
    assert c.put(base+'/settings',json=dict(edit,version='old')).status_code==409
    assert c.put(base+'/settings',json=dict(edit,path='설교',title='',automatic=True)).is_success
    assert c.get(base+'/folders',params=dict(folder='설교')).json()['items'][1]['name']=='주일'


def test_upload(api,monkeypatch):
    c,_=api
    assert c.put(BASE,json=BODY).is_success
    received=[]
    async def upload(folder,name,mime,size,chunks):
        received.append((folder,name,size,b''.join([chunk async for chunk in chunks])))
    monkeypatch.setattr(nas.cfg,'client',lambda _:Mock(upload=upload))
    params=dict(path='설교/밤.mp4',version=c.get(BASE).json()['version'])
    assert c.post(BASE+'/video/upload',params=params,content=b'abc').is_success
    assert received==[('/video/교회/설교','밤.mp4',3,b'abc')]
    assert c.post(BASE+'/audio/upload',params=params,content=b'abc').status_code==422
    assert c.post(BASE+'/video/upload',params=dict(params,path='../x.mp4'),content=b'x').status_code==422


def test_migration_keeps_private_paths_and_korean_day():
    import runpy
    from pathlib import Path
    import sqlalchemy as sa
    from alembic.migration import MigrationContext
    from alembic.operations import Operations
    from app.services.media_policy import rules

    migrate=runpy.run_path(str(Path(__file__).parents[2]/'alembic/versions/20261208_0024_nas_media.py'))
    with sa.create_engine('sqlite://').begin() as db:
        db.exec_driver_sql('CREATE TABLE churches(id BIGINT PRIMARY KEY)')
        db.exec_driver_sql('CREATE TABLE videos(church_id,source_type,source_ref,title,is_published,recorded_at)')
        db.exec_driver_sql('CREATE TABLE audio_items(church_id,url,title,published)')
        db.exec_driver_sql("INSERT INTO videos VALUES(1,'synology','A/v.mp4','밤',0,'2026-12-07 16:00:00')")
        db.exec_driver_sql("INSERT INTO audio_items VALUES(1,'nas:A/a.mp3','찬양',1)")
        with Operations.context(MigrationContext.configure(db)):
            migrate['upgrade']()
            migrate['upgrade']()
        audio,video=db.execute(rules.select().order_by(rules.c.kind)).all()
        assert audio.visible and audio.path=='A/a.mp3' and audio.automatic
        assert not video.visible and video.title=='밤' and str(video.day)=='2026-12-08'


def test_manage_requires_separate_permission_and_old_routes_are_closed(api,monkeypatch):
    c,_=api
    assert c.put(BASE,json=BODY).is_success
    def check(self,*,permission_code,**kwargs):
        if permission_code.endswith('.manage'):
            raise nas.HTTPException(403)
    monkeypatch.setattr(nas.AuthorizationService,'require_church_permission',check)
    for kind in ('video','audio'):
        url=BASE+'/'+kind+'/folders'
        assert c.get(url).is_success
        assert c.get(url+'?manage=true').status_code==403
    assert c.get('/api/v1/churches/1/videos').status_code==410


def test_streaming_multipart_has_exact_size_and_no_overwrite(monkeypatch):
    import asyncio
    import httpx
    from app.services.video_sources.synology.client import SynologyFileStationClient
    client=SynologyFileStationClient('https://example.org','user','secret')
    client._sid='test'
    async def receive(request):
        body=await request.aread()
        assert len(body)==int(request.headers['content-length'])
        assert '설교.mp4'.encode() in body and b'abcdef' in body
        assert b'overwrite' not in body
        return httpx.Response(200,json={'success':True})
    original=httpx.AsyncClient
    monkeypatch.setattr(httpx,'AsyncClient',lambda **kw:original(transport=httpx.MockTransport(receive),**kw))
    async def chunks():
        yield b'abc'
        yield b'def'
    try:
        asyncio.run(client.upload('/video','설교.mp4','video/mp4',6,chunks()))
    finally:
        client.close()


@pytest.mark.parametrize('kind,ext',[('video','mp4'),('audio','mp3')])
def test_report_distinguishes_hidden_and_visible_without_disclosing_private_counts(api,monkeypatch,kind,ext):
    from concurrent.futures import Future
    c,_=api
    assert c.put(BASE,json=BODY).is_success
    base=BASE+'/'+kind
    root=BODY[kind]
    paths=['A/'+str(i)+'.'+ext for i in range(4)]+['A/private/x.'+ext,'B/y.'+ext,'z.'+ext]
    job=Future()
    job.set_result(({root+'/'+d:0 for d in ['A','A/private','B']},[dict(path=p,name=p) for p in paths]))
    monkeypatch.setattr(nas,'scan_job',lambda *args:job)
    for path in ['A/private','B']:
        assert c.put(base+'/settings',json=dict(version=c.get(BASE).json()['version'],path=path,visible=False)).is_success
    url=base+'/folder-counts'
    assert c.get(url).json()==dict(pending=False,counts={'A':4})
    report=c.get(url,params=dict(manage=True)).json()
    assert report['summary']==dict(total=7,visible=5,hidden=2)
    assert dict(report['groups'])['A']==dict(total=5,visible=4,hidden=1)
    assert c.get(url,params=dict(manage=True,folder='A')).json()['summary']==dict(total=5,visible=4,hidden=1)
    assert c.get(url,params=dict(folder='B')).status_code==404

    version=c.get(BASE).json()['version']
    for name in ['A/0.','A/1.','B/y.']:
        assert c.put(base+'/settings',json=dict(version=version,path=name+ext,visible=False,title='보존')).is_success
    report=c.get(url,params=dict(manage=True)).json()
    assert [path for _,path in report['candidates']]==['A/0.'+ext]
    payload=dict(version=version,selected=[report['candidates'][0][0]])
    publish=base+'/publish-reviewed'
    assert c.post(publish,json=dict(payload,folder='B')).status_code==409
    assert c.post(publish,json=dict(payload,version='stale')).status_code==409
    assert c.post(publish,json=dict(payload,selected=['forged'])).status_code==409
    assert c.post(publish,json=payload).json()==dict(published=1)
    assert c.get(url).json()['counts']=={'A':3}
    assert c.get(base+'/search?q=보존').json()['items'][0]['path']=='A/0.'+ext
    assert c.post(publish,json=payload).status_code==409
