#!/bin/sh
set -eu
cd "$(dirname "$0")"
umask 077
dc() { docker compose -f compose.json "$@"; }
if [ ! -f .env ]; then
    if [ -n "$(docker volume ls -q --filter name=church-pilot_mysql)" ]; then
        echo '기존 DB가 있습니다. 기존 .env를 복원하세요.' >&2
        exit 1
    fi
    tmp=$(mktemp .env.XXXXXX)
    for key in DB_PASSWORD DB_ROOT_PASSWORD JWT_SECRET_KEY; do
        secret=$(openssl rand -hex 32)
        printf '%s=%s\n' "$key" "$secret" >> "$tmp"
    done
    mv "$tmp" .env
fi
dc config -q
dc build api
dc up -d --wait db
dc run --rm --no-deps api alembic upgrade head
dc run --rm --no-deps api python -m app.scripts.seed_permissions
if [ "${1:-}" = first ]; then
    dc run --rm --no-deps api python initialize.py
fi
dc up -d api
curl --retry 8 --retry-connrefused --retry-delay 2 -fsS http://127.0.0.1:18080/api/v1/health/database
curl -fsS http://127.0.0.1:18080/admin/ >/dev/null
echo ' API, DB, 관리자 화면 응답 확인 완료'
