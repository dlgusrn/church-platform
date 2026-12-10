#!/usr/bin/env bash
# Run on the Mac. --with-api also installs the API changes and missing role presets.
set -euo pipefail
cd "$(dirname "$0")/../../backend/app"
files=(admin_web/{church-logo.png,admin.css,admin.js,index.html})
mode=web
case ${1:-} in
  --with-api)
    mode=api
    files+=(models/notice.py schemas/notice.py services/notice_service.py api/v1/notices.py scripts/web_notice.py models/operations.py services/web_broadcast.py scripts/web_bridge.py repositories/live_broadcast_repository.py services/video_service.py repositories/video_repository.py api/v1/videos.py models/video.py schemas/video.py services/video_sources/synology/parser.py api/v1/nas.py services/nas_settings.py services/media_policy.py services/video_sources/synology/client.py api/v1/router.py core/security.py main.py
      services/audio_nas.py services/video_playback_service.py services/video_sources/synology/service.py
      api/v1/auth.py services/live_broadcast_service.py services/operations.py
      repositories/membership_repository.py core/permission_codes.py scripts/seed_permissions.py api/v1/churches.py api/v1/worship_schedules.py schemas/membership.py
      services/membership_service.py services/permission_service.py services/worship_schedule_service.py)
    ;;
  "") ;;
  *) echo "사용법: bash deploy/pilot/update-admin.sh [--with-api]" >&2; exit 2 ;;
esac

remote=$(cat <<'REMOTE'
set -euo pipefail
cd /opt/church-pilot/app
stage=$(mktemp -d)
trap "rm -rf -- $stage" EXIT
tar -xzf - -C "$stage" --no-same-owner
base=http://127.0.0.1:18081
if [[ $mode == web ]] && ! grep -q "def synology_catalog(" api/v1/videos.py; then echo "영상 API 업데이트를 위해 --with-api 옵션으로 배포해주세요." >&2; exit 1; fi
if [[ $mode == web && ! -f services/media_policy.py ]]; then echo "NAS API 배포에 --with-api 옵션이 필요합니다." >&2; exit 1; fi
if [[ $mode == web ]] && ! grep -q "def add_console_roles(" scripts/seed_permissions.py; then
  echo "이번에는 --with-api 옵션으로 배포해주세요." >&2
  exit 1
fi
backup=$(mktemp -d /root/church-admin-backup.XXXXXXXX)
echo "백업 경로 $backup"
for f in "$@"; do
  test -s "$stage/$f"
  mkdir -p "$backup/${f%/*}"
  if [[ -f $f ]]; then cp -p "$f" "$backup/$f"
  elif [[ $f != admin_web/church-logo.png && $f != api/v1/nas.py && $f != services/nas_settings.py && $f != services/media_policy.py && $f != services/web_broadcast.py && $f != scripts/web_bridge.py && $f != scripts/web_notice.py ]]; then exit 1
  fi
done
vhost=/etc/apache2/sites-available/app.hyungulab.com.conf
restore() {
  trap - ERR
  echo "반영 실패. 백업을 복원합니다." >&2
  for f in "$@"; do
    if [[ -f $backup/$f ]]; then cp -p "$backup/$f" "$f"
    elif [[ $f == admin_web/church-logo.png || $f == api/v1/nas.py || $f == services/nas_settings.py || $f == services/media_policy.py || $f == services/web_broadcast.py || $f == scripts/web_bridge.py || $f == scripts/web_notice.py ]]; then rm -f -- "$f"
    fi
  done
  if [[ -f $backup/vhost ]]; then
    cp -p "$backup/vhost" "$vhost"
    apache2ctl configtest && systemctl reload apache2
  fi
  if [[ $mode == api ]]; then systemctl restart church-pilot; fi
  exit 1
}
trap "restore \"\$@\"" ERR
for f in "$@"; do
  install -m 644 "$stage/$f" "$f.new"
  mv -f "$f.new" "$f"
done
if [[ $mode == api ]]; then
  (
    trap - ERR
    cd /opt/church-pilot
    while IFS= read -r line; do export "$line"; done < /etc/church-pilot.env
    for migration in "$stage"/alembic/versions/*.py; do
      install -m 644 "$migration" alembic/versions/
    done
    runuser -u church-pilot -- venv/bin/python -B -m alembic upgrade head
    runuser -u church-pilot -- venv/bin/python -B -c "from app.core.database import get_session_factory; from app.scripts.seed_permissions import add_console_roles; add_console_roles(get_session_factory()())"
  )
  systemctl restart church-pilot
  curl -fsS --retry 6 --retry-connrefused --retry-delay 1 --max-time 5 "$base/api/v1/health/database"
  code=$(curl -sS --max-time 10 -o /dev/null -w "%{http_code}" -X POST -H "Origin: $base" -H "X-Admin-Tab: 00000000000000000000000000000000" "$base/api/v1/auth/admin/refresh")
  test "$code" = 401
  if [[ -f $vhost ]] && ! grep -Fq "/nas/(video|audio)/upload" "$vhost"; then
    cp -p "$vhost" "$backup/vhost"
    python3 - "$vhost" <<PYTHON
import pathlib, sys
p = pathlib.Path(sys.argv[1])
blocks = p.read_text().split("<VirtualHost ")
indices = [i for i,b in enumerate(blocks) if i and ":443>" in b.splitlines()[0] and "ServerName app.hyungulab.com" in b]
if len(indices) != 1:
    raise RuntimeError("Check HTTPS VirtualHost before configuring uploads")
i = indices[0]
blocks[i] = blocks[i].replace("</VirtualHost>", """    <LocationMatch "^/api/v1/churches/[0-9]+/nas/(video|audio)/upload$">
        LimitRequestBody 0
    </LocationMatch>
</VirtualHost>""", 1)
p.write_text("<VirtualHost ".join(blocks))
PYTHON
    apache2ctl configtest
    systemctl reload apache2
  fi
fi
for f in "$@"; do
  if [[ $f == admin_web/* ]]; then
    url="$base/admin/${f##*/}"
    if [[ $f == admin_web/index.html && $(curl -fsS --max-time 10 -o /dev/null -w "%{http_code} %{redirect_url}" "$url") == "302 https://live.sky0808.net/admin/" ]]; then
      continue
    fi
    curl -fsS --max-time 15 "$url" | cmp - "$f"
  fi
done
trap - ERR
echo "서버 반영 완료"
REMOTE
)
archive=("${files[@]}")
if [[ $mode == api ]]; then
  archive+=(-C .. alembic/versions/20261208_0022_optional_video_date.py
    alembic/versions/20261208_0023_member_media.py alembic/versions/20261208_0024_nas_media.py alembic/versions/20261208_0025_web_bridge.py alembic/versions/20261208_0026_web_notice.py)
fi
COPYFILE_DISABLE=1 tar --no-xattrs -czf - "${archive[@]}" |
  ssh root@49.247.175.56 "mode=$mode bash -c '$remote' -- ${files[*]}"
for f in "${files[@]}"; do
  if [[ $f == admin_web/* ]]; then
    url="https://app.hyungulab.com/admin/${f##*/}"
    if [[ $f == admin_web/index.html && $(curl -fsS --max-time 10 -o /dev/null -w "%{http_code} %{redirect_url}" "$url") == "302 https://live.sky0808.net/admin/" ]]; then
      continue
    fi
    curl -fsS --max-time 15 "$url" | cmp - "$f"
  fi
done
echo '외부 관리자 화면 확인 완료. 브라우저를 새로고침하세요.'
