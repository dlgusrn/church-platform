"""Run on the Mac. Transfer only NAS settings through SSH stdin."""
import argparse
import getpass
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent if "__file__" in globals() else None
KEYS = ('BASE_URL', 'USERNAME', 'PASSWORD', 'VIDEO_ROOT', 'AUDIO_ROOT')


def local_settings(path, url, manual, allow_http=False):
    env = {}
    if not manual and path.exists():
        for token in shlex.split(path.read_text(), comments=True):
            key, sep, value = token.partition('=')
            if sep and key in {'SYNOLOGY_' + k for k in KEYS}:
                env[key] = value
    url = url or input('NAS 주소 (포트 포함) > ').strip()
    parsed = urlsplit(url)
    if (parsed.scheme not in ('https', 'http') or not parsed.hostname
            or parsed.username is not None or parsed.query or parsed.port == 0
            or parsed.fragment not in ('', '/signin') or chr(92) in url
            or any(c.isspace() or not c.isprintable() for c in url)):
        raise ValueError('잘못된 NAS 주소')
    if parsed.scheme == 'http':
        if not allow_http:
            raise SystemExit('HTTP는 암호화되지 않습니다. 보호된 경로에서만 --allow-http를 지정하세요.')
        saved = urlsplit(env.get('SYNOLOGY_BASE_URL', ''))
        if env.get('SYNOLOGY_PASSWORD') and (saved.scheme, saved.hostname, saved.port) != (
                parsed.scheme, parsed.hostname, parsed.port):
            raise SystemExit('저장된 NAS 주소와 다릅니다. 주소 확인 후 --manual로 직접 입력하세요.')
        print('주의! 서버와 NAS 사이의 HTTP 통신에서 계정과 파일이 노출될 수 있습니다.', file=sys.stderr)
        env['SYNOLOGY_ALLOW_HTTP'] = '1'
    env['SYNOLOGY_BASE_URL'] = parsed._replace(fragment='').geturl().rstrip('/')
    env.setdefault('SYNOLOGY_AUDIO_ROOT', '/music')
    for key in KEYS[1:]:
        name = 'SYNOLOGY_' + key
        if not env.get(name):
            env[name] = (getpass.getpass if key == 'PASSWORD' else input)(key + ' > ')
        if not env[name] or any(c in env[name] for c in '\r\n\0'):
            raise ValueError('설정값을 확인해주세요.')
    return env


def encode(env):
    def quote(value):
        return '"' + value.replace('\\', '\\\\').replace('"', '\\"') + '"'
    return ''.join(k + '=' + quote(v) + '\n' for k, v in env.items()).encode()


def replace(path, content):
    if content is None:
        path.unlink(missing_ok=True)
        return
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        temp.write(content)
    os.replace(temp.name, path)


def restart():
    subprocess.run(['systemctl', 'daemon-reload'], check=True)
    subprocess.run(['systemctl', 'restart', 'church-pilot'], check=True)
    for _ in range(20):
        result = subprocess.run(['curl', '-fs', '--max-time', '2',
            'http://127.0.0.1:18081/api/v1/health/database'], capture_output=True)
        if result.returncode == 0 and json.loads(result.stdout).get('database') == 'ok':
            return
        time.sleep(1)
    raise RuntimeError('service health')


def remote():
    import pwd
    if Path('/var/lib/church-pilot/nas.json').exists():
        raise SystemExit('관리자 웹의 NAS 설정에서 변경해주세요.')
    payload = json.load(sys.stdin)
    env = payload['env']
    account = pwd.getpwnam('church-pilot')
    probe = payload['probe'].split('if __name__ ==')[0] + """
logging.disable(logging.CRITICAL)
from app.services.video_sources.synology.client import SynologyFileStationClient
sys.exit(0 if check(dict(os.environ), SynologyFileStationClient) else 1)
"""
    result = subprocess.run(['/opt/church-pilot/venv/bin/python', '-B', '-c', probe],
        cwd='/opt/church-pilot', env=dict(os.environ, **env), user=account.pw_uid,
        group=account.pw_gid, extra_groups=[], stderr=subprocess.DEVNULL, timeout=120)
    if result.returncode or not payload['apply']:
        print('서버 설정 변경 없음')
        return result.returncode
    config = Path('/etc/church-pilot-nas.env')
    drop = Path('/etc/systemd/system/church-pilot.service.d/60-nas.conf')
    drop.parent.mkdir(parents=True, exist_ok=True)
    files = {config:encode(env), drop:b'[Service]\nEnvironmentFile=/etc/church-pilot-nas.env\n'}
    old = {p:p.read_bytes() if p.exists() else None for p in files}
    if old[drop] not in (None, files[drop]):
        raise RuntimeError('existing override')
    try:
        for p, data in files.items():
            replace(p, data)
        restart()
        pid = int(subprocess.check_output(['systemctl','show','-p','MainPID','--value','church-pilot']))
        active = Path(f'/proc/{pid}/environ').read_bytes().split(b'\0')
        if not all((k+'='+v).encode() in active for k,v in env.items()):
            raise RuntimeError('environment mismatch')
    except BaseException:
        for p, data in old.items():
            replace(p, data)
        print('설정 복원 후 서비스 재시작 중')
        restart()
        raise
    print('NAS 적용 및 API·DB 확인 완료')
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--url')
    parser.add_argument('--allow-http', action='store_true', help='암호화되지 않은 NAS HTTP 연결 허용')
    parser.add_argument('--manual', action='store_true', help='기존 설정 대신 직접 입력')
    parser.add_argument('--apply', action='store_true', help='검증 성공 후 적용하고 서비스 재시작')
    args = parser.parse_args()
    env = local_settings(HERE.parents[1]/'backend/.env.local', args.url, args.manual, args.allow_http)
    payload = dict(env=env, apply=args.apply, probe=(HERE/'check-nas.py').read_text())
    code = Path(__file__).read_text() + "\n"
    command = '/opt/church-pilot/venv/bin/python -B -c ' + shlex.quote(code) + ' remote'
    return subprocess.run(['ssh','-T','root@49.247.175.56',command],
                          input=json.dumps(payload).encode()).returncode


if __name__ == '__main__':
    try:
        sys.exit(remote() if sys.argv[1:] == ['remote'] else main())
    except ValueError:
        print('NAS 주소, 포트와 설정값을 확인해주세요.')
        sys.exit(2)
    except Exception as exc:
        print('NAS 설정 실패', type(exc).__name__)
        sys.exit(2)
