#!/usr/bin/env bash
# Run from any directory. Only the explicit MySQL mode touches a test database.
set -eu
cd "$(dirname "$0")/.."
python="$PWD/backend/.venv/bin/python"
case "${1:-}" in
  --mysql)
    : "${TEST_DATABASE_URL:?Set TEST_DATABASE_URL to a dedicated MySQL test database}"
    cd backend
    exec "$python" -m pytest -m integration -q
    ;;
  "") ;;
  *) echo "Usage: $0 [--mysql]" >&2; exit 2 ;;
esac

failed=0
dart tool/check_core.dart || failed=1
if flutter pub get; then
  flutter analyze --no-pub --no-fatal-infos || failed=1
  flutter test --no-pub --reporter expanded --timeout 60s || failed=1
else
  failed=1
fi
(cd backend && "$python" -m pytest -m 'not integration' -q) || failed=1
exit "$failed"
