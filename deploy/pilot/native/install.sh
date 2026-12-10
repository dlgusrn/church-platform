#!/bin/bash
set -euo pipefail
cd /opt/church-pilot
umask 022
die() { echo "$*" >&2; exit 1; }
[[ $EUID == 0 ]] || die 'root로 실행하세요.'
case ${1:-} in first|resume|update) mode=$1 ;; *) die '사용법: bash install.sh first | resume | update' ;; esac
envfile=/etc/church-pilot.env
if [[ $mode == first ]]; then
    [[ ! -e $envfile && ! -e /etc/systemd/system/church-pilot.service ]] || die '기존 설치가 있습니다.'
    listeners=$(ss -H -ltn 'sport = :18081')
    [[ -z $listeners ]] || die '18081 포트 사용 중'
    socket=$(mysql -NBe 'SELECT @@socket')
    [[ $socket =~ ^/[a-zA-Z0-9_./-]+$ && -S $socket ]] || die '로컬 MySQL 소켓을 확인하세요.'
    used=$(mysql -NBe "SELECT (SELECT COUNT(*) FROM information_schema.schemata WHERE schema_name='church_pilot') + (SELECT COUNT(*) FROM mysql.user WHERE User='church_pilot')")
    [[ $used == 0 ]] || die '동일한 DB 또는 계정이 있습니다. 덮어쓰지 않습니다.'
else
    [[ -f $envfile ]] || die '기존 설정이 없습니다.'
fi
if ! id church-pilot >/dev/null 2>&1; then
    useradd --system --user-group --home-dir /var/lib/church-pilot --shell /usr/sbin/nologin church-pilot
fi
install -d -m 700 -o church-pilot -g church-pilot /var/lib/church-pilot
if [[ ! -x venv/bin/python ]]; then
    if [[ -z ${PYTHON:-} ]] && ! command -v python3.12 >/dev/null; then
        uv_bin=/opt/church-tools/uv
        [[ -x $uv_bin ]] || uv_bin=$(command -v uv) || die '먼저 uv 또는 Python 3.12를 설치하세요.'
        export UV_PYTHON_INSTALL_DIR=/opt/church-python
        "$uv_bin" python install 3.12
        PYTHON=$("$uv_bin" python find --managed-python 3.12)
    fi
    "${PYTHON:-python3.12}" -m venv venv
fi
runuser -u church-pilot -- venv/bin/python -c 'import sys; assert sys.version_info >= (3,12)'
venv/bin/python -m pip install --no-cache-dir --only-binary=:all: -r requirements.txt
venv/bin/python -m pip check
runuser -u church-pilot -- env APP_ENV=production DATABASE_URL=sqlite:// JWT_SECRET_KEY=import-check-only \
    venv/bin/python -B -c 'from app.main import app'
if [[ $mode == first ]]; then
    pass="Aa9!$(openssl rand -hex 24)"
    jwt=$(openssl rand -hex 48)
    (umask 077; set -C; cat > "$envfile" <<ENV
APP_ENV=production
DATABASE_URL=mysql+pymysql://church_pilot:$pass@localhost/church_pilot?charset=utf8mb4&unix_socket=$socket
JWT_SECRET_KEY=$jwt
POPUP_MEDIA_ROOT=/var/lib/church-pilot/media
ENV
    )
    mysql <<SQL
CREATE DATABASE church_pilot CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
CREATE USER 'church_pilot'@'localhost' IDENTIFIED BY '$pass';
GRANT ALL PRIVILEGES ON \`church\\_pilot\`.* TO 'church_pilot'@'localhost';
SQL
fi
# Pass only the generated settings to the unprivileged migration process.
run() {
    (unset DATABASE_URL JWT_SECRET_KEY
     while IFS= read -r line; do export "$line"; done < "$envfile"
     [[ $DATABASE_URL == mysql+pymysql://church_pilot:*@localhost/church_pilot\?* ]] || die 'DB 설정 확인 필요'
     export PYTHONDONTWRITEBYTECODE=1
     runuser -u church-pilot -- venv/bin/python "$@")
}
run -m alembic upgrade head
run -m app.scripts.seed_permissions
if [[ $mode != update ]]; then run initialize.py; fi
install -m 644 church-pilot.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable church-pilot
systemctl restart church-pilot
for i in {1..15}; do
    if systemctl is-active --quiet church-pilot && curl -fsS http://127.0.0.1:18081/api/v1/health/database && curl -fsS http://127.0.0.1:18081/admin/ >/dev/null; then
        echo ' API, DB, 관리자 화면 확인 완료'
        exit 0
    fi
    sleep 1
done
die 'journalctl -u church-pilot -n 40 으로 확인하세요.'
