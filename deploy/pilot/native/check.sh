#!/bin/sh
echo '--- Python / uv ---'
python3 -V
command -v python3.12 || echo 'python3.12 미확인'
command -v uv || echo 'uv 미확인'
echo '--- MySQL 서버 / 스키마 및 계정 중복 확인 ---'
mysql -NBe "SELECT VERSION(), @@socket; SELECT COUNT(*) AS existing_db FROM information_schema.schemata WHERE schema_name='church_pilot'; SELECT COUNT(*) AS existing_user FROM mysql.user WHERE User='church_pilot';"
echo '--- 18081 (비어 있으면 사용 가능) ---'
ss -H -lnt 'sport = :18081'
echo '--- DNS / 자원 / 보안 업데이트 ---'
getent ahostsv4 app.hyungulab.com | head -1
free -h
df -h /opt
pro status 2>/dev/null | grep -E 'esm-|not attached'
