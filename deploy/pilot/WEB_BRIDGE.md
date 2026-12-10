# 기존 관리자 웹과 앱 연결

기존 PHP 관리자는 이름과 비밀번호로 로그인한다. 성도용 웹과 앱 로그인은 독립적이다.
기존 방송 담당자는 생방송 링크 관리의 사용·송출 토글을 그대로 쓴다.
연결된 교회의 앱은 시청만 가능하다. 승인 회원은 바로 입장하고 대기 회원은 웹 비밀번호를 입력한다.
기존 웹과 동일하게 교회 구분 없이 사용 중인 최신 행의 비밀번호를 사용한다.
6자리 숫자를 설정한다. 형식이 다르면 승인 회원만 입장할 수 있다. 값이 없는 경우 PHP의 기존 대체 비밀번호를 사용하려면
동일한 값을 아래 비공개 환경 파일의 WEB_FALLBACK_PASSWORD에 설정한다.

## 1. 개발 검증

개발 PHP와 앱 시연 서버는 문서상 같은 호스트다. 운영 PHP는 다른 호스트다.
운영 DB와 개발 DB를 한 작업자에 혼합하지 않는다. 실제 연결 DB는 서버 설정에서 확인한다.
현재 시연 앱을 사용하는 사람이 있다면 검증용 앱 DB와 API를 따로 준비한다.
기본 명령의 대상은 시연 서버다. stage는 별도 폴더에 PHP 파일과 화면 리소스를 복사한다.
운영 PHP 파일, DB 설정, 첨부는 복사하지 않는다.

맥에서 실행한다.

```bash
cd ~/workspace/church-platform
bash deploy/pilot/web-bridge.sh check
bash deploy/pilot/web-bridge.sh stage
```

API 및 추가 테이블 반영은 아래 명령으로 한다. 먼저 앱 DB를 백업한다.
이 단계만으로 방송 제어권은 변경되지 않는다.

```bash
bash deploy/pilot/update-admin.sh --with-api
bash deploy/pilot/web-bridge.sh list
```

## 2. 기존 웹 DB와 작업자 설정

기존 웹 DB도 백업한다. stage에서 출력된 폴더에서 다음을 실행한다.
DB명과 교회 ID는 현장 값으로 바꾼다. 기존 앱에서 송출 중이면 먼저 종료한다.

```bash
mysql WEB_DB < scripts/integration/app.sql
install -m 644 church-web-bridge.service /etc/systemd/system/
systemctl daemon-reload
sudoedit /etc/church-web-bridge.env
chmod 600 /etc/church-web-bridge.env
```

환경 파일 예시. 비밀번호 특수 문자는 URL 인코딩한다. 다른 서버면 SSH 터널 또는 사설망을 쓴다.
작업자 DB 계정에는 live_list와 app_stream_epoch SELECT, app_live_history SELECT·INSERT·UPDATE만 부여한다.

```ini
WEB_DATABASE_URL=mysql+pymysql://USER:PASSWORD@127.0.0.1:3306/WEB_DB?charset=utf8mb4
WEB_CHURCHES=sky=하늘문ID,beer=브엘ID
```

한 교회만 연결할 때는 해당 항목만 적는다. 맥에서 아래 명령으로 이름과 ID를 먼저 대조한다.

```bash
bash deploy/pilot/web-bridge.sh check-server
```

실제 전환 시 서버에서 실행한다. 최초 성공 시 해당 교회의 앱 방송 편집이 차단된다.
송출 중 연결하면 앱 방송 시작 알림이 생성될 수 있다. 방송이 없는 시간에 전환한다.

```bash
systemctl enable --now church-web-bridge
journalctl -u church-web-bridge -n 30 --no-pager
```

작업자가 약 1초마다 확인하고 앱의 기존 조회 주기가 추가된다. 20초 이상 원본 확인에 실패하면
앱의 현재 방송과 신규 입장을 차단한다. 기존 웹 송출은 계속된다. 작업자를 중복 실행하지 않는다.

## 3. PHP 관리 메뉴

PHP cURL 및 HTTPS를 준비한다. stage 폴더는 root 전용 검증 복사본이다.
실제 PHP 반영은 sky0808net의 기존 개발 검증 및 Git 배포 절차를 따른다.
개발 서버에서 확인 후 동일 코드를 운영에 반영한다. 운영 서버가 다르면 admin_web 디렉터리만 별도 복사한다.
기존 PHP 사이트 경로가 아래와 같은지 확인한다.

```bash
install -d /var/lib/sky0808net/app-ui
install -m 644 admin_web/{admin.js,admin.css,index.html,church-logo.png} /var/lib/sky0808net/app-ui/
cd /var/www/sky0808net-app
test -f config/app.local.php || install -m 640 -o root -g www-data config/app.local.php.example config/app.local.php
sudoedit config/app.local.php
```

기존 관리자 ID(member_admin.idx) 중 허용할 1등급만 admins 배열에 등록한다.
기존 계정과 성도 계정은 매칭하지 않는다. 서버가 API를 호출할 전용 기술 계정을 관리 담당자별로
별도 생성하고 그 아이디와 무작위 비밀번호를 설정한다. 개인 계정 재사용 금지.
작업 이력에는 기술 계정명이 남으므로 담당자를 구분할 수 있게 이름을 붙인다.
필요한 교회·기능 권한만 부여한다. 전체 교회·NAS 설정과 회원 초기화가 필요한 담당자만
별도 기술 계정에 플랫폼 권한을 부여한다. 초기화 시 기존 웹 관리자 비밀번호를 다시 확인한다.
일반 방송 담당자는 이 설정 없이 기존 메뉴를 계속 쓸 수 있다.
신규 권한은 API도 검사한다. 사용하지 않는 기술 계정은 비활성화한다.
설정 파일과 API 토큰은 브라우저로 보내지 않는다. 관리자 접속은 HTTPS로 제한한다.
대용량 업로드는 PHP post_max_size, Apache LimitRequestBody 및 프록시 시간 제한을 경로별로 점검한다.

기존 웹 Apache 가상 호스트에 아래 항목을 넣고 설정 검사 후 reload한다.
PHP DB 계정도 app_live_history 조회 권한이 필요하다.

```apache
SetEnv SKY_APP_HISTORY 1
```

기존 웹 공지는 아래 공지 연동 서비스를 켜면 앱에도 표시된다. 앱 교회 관리 → 앱 공지사항에서 앱 일반·팝업 공지를 등록한다.

기존 접속 이력과 앱 이력을 한 목록에서 검색한다. 앱은 계정·방송별 7초 초과 공백 뒤 재입장을
별도 행으로 저장한다. 앱 마지막 시각은 마지막 응답 시각이며 실제 시청 종료를 보장하지 않는다.
웹과 앱의 이름이 같아도 합치지 않는다. 과거 앱 이력은 소급되지 않는다.
양쪽 DB에 접속 이력이 남으므로 보존·삭제 시 양쪽을 함께 관리한다.

## 4. 검증 및 복구

기존 웹 로그인, 송출 켜기·끄기·재시작, 승인/대기 입장, 두 교회 분리, 접속 이력 검색,
앱 권한 변경과 NAS 폴더를 확인한다. 기존 앱은 권한을 다시 불러오도록 재로그인한다.
검증 중에는 두 주소를 유지한다. 자동 이동 설정은 마지막 절을 참고한다.

복구 시 작업자를 먼저 중지하고 기존 매핑을 유지한 채 detach한다.
연동 방송이 종료되고 앱의 이전 비밀번호와 편집 권한이 복원된다. 이력은 보존된다.

```bash
ssh root@49.247.175.56 'systemctl disable --now church-web-bridge'
bash deploy/pilot/web-bridge.sh detach
```

PHP의 SKY_APP_HISTORY 설정을 제거하고 config/app.local.php를 웹 루트 밖의 보호된 장소로 옮기면
기존 메뉴만 보인다. 이전 API 코드로 복원하기 전에 반드시 detach한다.

## 전체 관리 담당자용 기술 계정 생성 도구

전체 교회와 NAS, 회원 초기화까지 허용할 기존 1등급 관리자에게만 사용한다.
실행하면 지정한 번호마다 별도의 플랫폼 관리자 기술 계정이 생성된다.
개인 앱 계정은 수정하지 않는다. 비밀번호를 화면에 출력하지 않고 새 PHP 설정 파일에 저장한다.
기존 설정이 있다면 덮어쓰지 말고 필요한 항목만 병합한다. 일반 담당자에게는 이 도구를 사용하지 않는다.

stage 폴더에서 실제 관리자 번호를 확인한 뒤 실행한다.

```bash
read -rp '전체 관리 담당자의 기존 member_admin.idx: ' ADMIN_ID
systemd-run --quiet --wait --pipe --collect -p WorkingDirectory=/opt/church-pilot \
  -p EnvironmentFile=/etc/church-pilot.env /opt/church-pilot/venv/bin/python -B \
  "$PWD/create-web-identity.py" --full-access-web-admin "$ADMIN_ID" --output /root/sky-app.local.php
```

새 설정일 때만 /root/sky-app.local.php를 PHP 서버의 config/app.local.php로 안전하게 옮기고
소유자 root, 그룹 웹 서버 실행 그룹, 모드 640으로 지정한다. Git과 공개 웹 경로에 넣지 않는다.

## 기존 웹 공지와 첨부 이미지

운영 PHP와 운영 웹 DB는 49.247.173.113에 있다. 앱 서버 49.247.175.56에서 운영 전환할 때는
운영 DB까지 사설망 또는 상시 SSH 터널을 준비한다. 위 SQL은 대상 웹 DB에서 실행한다.
앱 서버의 localhost에 운영 DB가 있다고 가정하지 않는다. 기존 연결 계정에 notice SELECT를 추가한다.
개발 검증은 개발 DB와 개발 첨부 폴더를 함께 사용한다.

기존 웹 notice에는 교회 구분이 없다. 앱에 전달할 교회마다 전용 작성자 소속 번호를 하나씩 지정한다.
맥에서 아래 명령으로 생성된 기술 계정의 소속 번호와 교회명을 확인한다.

```bash
bash deploy/pilot/web-bridge.sh notice-members
```

앱 서버의 /etc/church-web-bridge.env에 다음 값을 추가한다. 123은 실제 소속 번호로 교체한다.
여러 교회에 같은 공지를 보낼 때만 쉼표로 추가한다. 개인 회원 번호나 웹 관리자 번호를 넣지 않는다.
전용 계정은 활성 상태이고 해당 교회의 승인 및 notice.create 권한이 필요하다.

```ini
WEB_NOTICE_MEMBERS=123
WEB_NOTICE_DIR=/var/lib/sky0808net/notice
WEB_NOTICE_SFTP=sky-notice
```

WEB_NOTICE_DIR은 PHP storage/notice가 가리키는 실제 경로를 확인한다. SFTP 격리 계정이면
해당 계정에서 보이는 경로를 사용한다. 같은 서버의 읽기 가능한 폴더라면 WEB_NOTICE_SFTP를 생략한다.
운영에서는 공지 폴더만 읽는 SFTP 계정을 준비하고 앱 서버 /etc/ssh/ssh_config.d/에 sky-notice 별칭을 설정한다.
HostName은 운영 PHP 주소, User는 읽기 전용 계정, IdentityFile은 church-pilot만 읽을 수 있는 서비스 키 경로로 지정한다.
ProtectHome 설정을 고려해 키는 /etc/church-pilot-ssh 아래에 두고 검증한 서버 키를 /etc/ssh/ssh_known_hosts에 등록한다.
웹과 DB의 등록 시각은 한국 시간으로 해석한다.

앱 서버의 stage 폴더에서 서비스를 설치한다.

```bash
install -m 644 church-web-notice.service /etc/systemd/system/
systemctl daemon-reload
```

맥에서 연결과 첨부 읽기를 검증하고 첫 등록은 알림 없이 실행한다.

```bash
cd ~/workspace/church-platform
bash deploy/pilot/web-bridge.sh notice-check &&
bash deploy/pilot/web-bridge.sh notice-initial &&
ssh root@49.247.175.56 'systemctl enable --now church-web-notice && journalctl -u church-web-notice -n 20 --no-pager'
```

15초마다 한국 날짜 기준 게시 중인 모든 일반 공지를 반영한다. 기존 웹은 최신 한 건을 계속 표시한다.
본문은 텍스트로 변환하고 JPG, PNG, GIF 첨부 한 장을 권한이 있는 사용자에게 제공한다.
첨부 읽기 실패 시 본문을 먼저 표시하고 다음 조회에서 재시도한다. 웹에서 수정하면 앱 공지 ID가 유지된다.
비활성화·삭제·기간 종료 시 연동된 앱 사본만 제거한다. 재게시하면 새 알림 대상이 된다.
앱 전용 일반·팝업 공지는 독립적으로 유지된다. 연결 장애 또는 서비스 중지 중에는 마지막 반영 내용이 남는다.
교회 연결 해제 전에는 해당 교회의 연동 사본 처리 여부를 확인한다. 중지는 아래와 같다.

```bash
ssh root@49.247.175.56 'systemctl disable --now church-web-notice'
```

## 검증 후 관리자 주소 전환

기존 https://live.sky0808.net/admin/ 인증서와 로그인, 메뉴, 앱 연동 검증 후에만
앱 서버 /etc/church-pilot.env에 SKY_ADMIN_REDIRECT=1을 추가하고 아래 명령을 실행한다.
기본값은 꺼짐이다. 복구하려면 값을 0으로 바꾸고 재시작한다. API와 정적 파일 주소는 유지된다.

```bash
systemctl restart church-pilot
curl -sSI https://app.hyungulab.com/admin/
```
