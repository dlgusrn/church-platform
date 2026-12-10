#!/usr/bin/env bash
# Run on the Mac. No arguments performs local checks only.
set -euo pipefail
cd "$(dirname "$0")/../.."
web=${SKY_PROJECT:-../sky0808net}
host=${PILOT_SSH:-root@49.247.175.56}
test -f "$web/app/helpers/App_console.php"
test -f backend/app/scripts/web_bridge.py
bash -n deploy/pilot/update-admin.sh
git -C "$web" diff --check
git diff --check
case ${1:-check} in
 check)
   (cd backend && .venv/bin/python -m pytest -q tests/unit/test_web_bridge.py tests/unit/test_web_notice.py)
   if command -v php >/dev/null; then APP_UI_TEST_DIR="$PWD/backend/app/admin_web" php "$web/tests/app_bridge.php"; fi
   echo '로컬 점검 완료. 서버 변경 없음.'
   ;;
 stage)
   # Stage a separate PHP checkout, never replace the running PHP site or its config.
   dir=$(ssh "$host" 'mktemp -d /var/tmp/sky-preview.XXXXXXXX')
   [[ $dir == /var/tmp/sky-preview.* ]]
   (cd "$web" && COPYFILE_DISABLE=1 tar --exclude=database.local.php --exclude=app.local.php -czf - app config core public scripts tests) |
      ssh "$host" "tar -xzf - -C '$dir' --no-same-owner"
   COPYFILE_DISABLE=1 tar -czf - -C backend/app admin_web |
      ssh "$host" "tar -xzf - -C '$dir' --no-same-owner"
   scp deploy/pilot/native/church-web-{bridge,notice}.service deploy/pilot/create-web-identity.py "$host:$dir/"
   echo "검증 폴더 $dir"
   ssh "$host" "cd '$dir' && APP_UI_TEST_DIR='$dir/admin_web' bash scripts/release/check.sh"
   ;;
 notice-members|notice-check|notice-initial|notice-once|list|check-server|once|detach)
   module=web_bridge
   flag=--$1
   if [[ $1 == notice-* ]]; then module=web_notice; flag=--${1#notice-}; fi
   [[ $1 != check-server ]] || flag=--check
   ssh "$host" "systemd-run --quiet --wait --pipe --collect -p User=church-pilot -p WorkingDirectory=/opt/church-pilot -p EnvironmentFile=/etc/church-pilot.env -p EnvironmentFile=-/etc/church-web-bridge.env /opt/church-pilot/venv/bin/python -B -m app.scripts.$module $flag"
   ;;
 *) echo 'check | stage | list | check-server | once | detach | notice-members | notice-check | notice-initial | notice-once' >&2; exit 2 ;;
esac
