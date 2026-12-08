# Ubuntu 시연 서버 설치

기존 Apache와 로컬 MySQL 8을 사용합니다. heat 사이트와 18080 서비스는 유지합니다.
전용 서비스는 127.0.0.1:18081에만 연결하며 MySQL은 로컬 소켓을 사용합니다.
공개 전 서버 보안 업데이트, DNS와 백업을 확인하세요. 시연에는 테스트 데이터만 사용하세요.

## Mac

프로젝트 루트에서 실행합니다. SSH주소는 실제 테스트 서버 주소로 바꾸세요.

```sh
cd ~/workspace/church-platform
python3 deploy/pilot/pack.py --native
scp build/church-native.tar.gz root@SSH주소:/root/
```

## 서버에서 root로 준비

기존 /opt/church-pilot이 있다면 내용을 먼저 확인하세요. Docker 패키지와 섞지 마세요.

```sh
install -d -m 755 /opt/church-pilot
cd /opt/church-pilot
tar --no-same-owner -xzf /root/church-native.tar.gz
sh check.sh
```

MySQL 8 서버 버전과 소켓, 중복 수 0 두 개, 18081 미사용을 확인합니다.
mysql 접속이 거부되면 관리자 로그인 설정을 먼저 준비하세요. 비밀번호는 공유하지 마세요.
Python 3.12와 venv가 있으면 바로 설치합니다. 없다면 시스템 Python을 유지하고 별도 런타임을 사용합니다.
uv가 없으면 아래 공식 설치 스크립트를 확인 후 실행합니다. install.sh가 uv를 이용해 /opt/church-python 아래에 Python 3.12를 준비합니다.
API는 단일 프로세스이며 메모리 고갈 시 기존 서비스 보호를 위해 종료 우선순위를 높였습니다.

```sh
curl -fsSL https://astral.sh/uv/install.sh -o /root/church-uv-install.sh
less /root/church-uv-install.sh
UV_UNMANAGED_INSTALL=/opt/church-tools sh /root/church-uv-install.sh
```

## 최초 설치

```sh
cd /opt/church-pilot
bash install.sh first
```

전용 DB와 계정, /etc/church-pilot.env, /var/lib/church-pilot, systemd 서비스를 생성합니다.
최상위 관리자 이메일과 이름, 새 비밀번호를 입력하세요. 하늘문교회와 브엘성회를 생성합니다.
DB 생성 후 관리자 입력만 중단했다면 resume을 사용합니다. SQL 단계 오류는 생성 상태부터 확인하세요.
이미 관리자가 있으면 DB와 미디어, 설정, 기존 소스를 백업하고 update를 사용합니다.
재배포 시 서비스를 먼저 중지하고 app과 alembic 디렉터리를 새 버전으로 교체하세요.
기존 설정과 DB는 유지합니다. 스키마 변경 후 복구에는 DB 백업이 필요할 수 있습니다.

## Apache와 인증서

app.hyungulab.com A 레코드를 서버 공인 IP로 연결하고 AAAA도 확인합니다.
기존 동일 이름 사이트와 인증서가 없는 경우 아래를 순서대로 실행하세요.
오류 발생 시 다음 단계로 넘어가지 마세요. 반드시 압축 파일에 들어 있는 18081 설정을 사용하세요.

```sh
cd /opt/church-pilot
mkdir -p /var/www/church-acme
a2enmod ssl headers proxy proxy_http
conf=/etc/apache2/sites-available/app.hyungulab.com.conf
sed '/^<VirtualHost \*:443>/,$d' app.hyungulab.com.conf > "$conf"
a2ensite app.hyungulab.com.conf
apache2ctl configtest && systemctl reload apache2
certbot certonly --webroot -w /var/www/church-acme -d app.hyungulab.com
```

인증서 경로가 설정과 일치하는지 확인한 다음 HTTPS를 활성화합니다.
기존 Certbot 갱신 일정과 Apache reload 훅도 확인하세요.

```sh
cp app.hyungulab.com.conf /etc/apache2/sites-available/
apache2ctl configtest && systemctl reload apache2
curl -fsS https://app.hyungulab.com/api/v1/health/database
curl -fsSI https://app.hyungulab.com/admin/
```

공개를 중단할 때는 a2dissite app.hyungulab.com.conf 실행 후 설정 검사와 reload를 하고
systemctl disable --now church-pilot 을 실행합니다. 기존 heat 설정은 유지합니다.

## Mac에서 아이폰 설치

기존 개발 앱과 번들 ID가 같으므로 먼저 로그아웃하세요. 유효한 Xcode 서명이 필요합니다.
실기기ID는 flutter devices 결과로 바꾸세요.

```sh
cd ~/workspace/church-platform
flutter devices
flutter run --release -d 실기기ID --dart-define=API_BASE_URL=https://app.hyungulab.com
```

Wi-Fi를 끄고 새 계정 로그인, 교회 전환, 공지, 방송 시작 및 종료를 확인하세요.
