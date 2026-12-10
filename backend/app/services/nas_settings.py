"""Shared DSM connection and explicitly published per-church folders."""
import ipaddress
import json
import socket
import os
import tempfile
from pathlib import Path
from threading import Lock
from urllib.parse import urlsplit

from fastapi import HTTPException
from app.core.config import get_settings as defaults
from app.services.video_sources.synology.client import SynologyFileStationClient

LOCK = Lock()
KEYS = ('base_url', 'username', 'password', 'video_root', 'audio_root')


def location():
    return Path(os.getenv('STATE_DIRECTORY', '.church-state').split(':')[0]) / 'nas.json'


def read():
    try:
        return json.loads(location().read_text())
    except FileNotFoundError:
        s = defaults()
        return dict(connection={k: getattr(s, 'synology_' + k) or '' for k in KEYS},
                    shares={}, version='', allow_http=os.getenv('SYNOLOGY_ALLOW_HTTP') == '1')


def get_settings():
    return defaults().model_copy(update={'synology_' + k: v for k, v in read()['connection'].items()})


def write(data):
    path = location()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, mode='w') as f:
        json.dump(data, f)
    os.replace(f.name, path)


def relative(path):
    if len(path) > 2048 or any(p in ('', '..') or p.startswith(('.', '@')) or
            chr(92) in p or not p.isprintable() for p in path.split('/')):
        raise HTTPException(422, '폴더 또는 파일 경로를 확인해주세요.')
    return path


def absolute(path):
    path = path.strip().rstrip('/')
    if not path.startswith('/'):
        raise HTTPException(422, '공유 폴더는 /로 시작해야 합니다.')
    return '/' + relative(path[1:])


def address(value, allow_http):
    try:
        u = urlsplit(value.strip())
        if (u.scheme in (('https', 'http') if allow_http else ('https',)) and u.hostname
                and u.username is None and u.port != 0 and not u.query and u.fragment in ('', '/signin')
                and chr(92) not in value and not any(c.isspace() for c in value.strip())):
            return u._replace(fragment='').geturl().rstrip('/')
    except ValueError:
        pass
    raise HTTPException(422, 'NAS 주소와 HTTP 허용 여부를 확인해주세요.')


def client(c):
    return SynologyFileStationClient(c['base_url'], c['username'], c['password'],
                                     verify=defaults().synology_tls_verify)


def validate_target(url):
    host = urlsplit(url).hostname
    try:
        addresses = socket.getaddrinfo(host, None, type=socket.SOCK_STREAM)
    except (OSError, UnicodeError):
        raise HTTPException(422, 'NAS 호스트를 찾지 못했습니다.') from None
    for item in addresses:
        ip = ipaddress.ip_address(item[4][0])
        ip = getattr(ip, 'ipv4_mapped', None) or ip
        if ip.is_loopback or ip.is_link_local or ip.is_unspecified or ip.is_multicast or ip.is_reserved:
            raise HTTPException(422, '허용되지 않는 NAS 주소입니다.')


def verify(c, shares):
    validate_target(c['base_url'])
    label = '로그인'
    try:
        with client(c) as nas:
            for folder in dict.fromkeys([c['video_root'], c['audio_root'], *shares.values()]):
                if folder:
                    label = folder + ' 읽기'
                    nas.list_directory(folder, limit=1)
    except Exception:
        raise HTTPException(503, 'NAS ' + label + ' 실패. 주소, 계정과 폴더 권한을 확인해주세요.') from None
