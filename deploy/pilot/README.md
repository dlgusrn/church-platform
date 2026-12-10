# app.hyungulab.com 시연 서버

현재 테스트 서버는 Docker가 없고 18080을 이미 사용합니다. [systemd 설치 안내](native/README.md)를 따라 `pack.py --native`로 준비하세요. 아래는 Docker 대안입니다.

기존 Apache가 80, 443을 처리하고 API는 서버 내부 127.0.0.1:18080에서만 수신합니다.
MySQL 8.4는 전용 컨테이너와 church_pilot 스키마를 사용하며 호스트 포트를 열지 않습니다.
기존 사이트, 개발 DB, NAS 설정, 푸시 키는 복사하지 않습니다. 시연용 가상 데이터만 사용하세요.

## 1. 테스트 서버에서 확인

Ubuntu 20.04는 표준 지원이 종료되었습니다. 공개 전 ESM 적용 또는 지원 중인 OS로 이전을 확인하세요.
아래는 호스트 Apache, Docker Compose v2 이상(up --wait 지원), Certbot을 가정합니다.
Apache가 컨테이너 안에 있거나 기존 인증서가 있으면 해당 환경에 맞춰 프록시와 인증서 경로를 조정하세요.

```sh
cat /etc/os-release | head -3
pro status
apache2ctl -S
docker version
docker compose version
certbot --version
ss -lnt | grep -E ':(80|443|18080) '
df -h /opt
```

DNS에 app A 레코드를 테스트 서버 공인 IP로 연결합니다. AAAA가 있으면 IPv6도 같은 서버로 연결해야 합니다.
18080이 이미 사용 중이면 아래 설치를 중단하고 포트 구성을 조정하세요.

## 2. Mac에서 패키지 생성 및 전송

SSH 별칭은 실제 테스트 서버 주소로 바꾸세요. 최신 작업 폴더의 서버 코드가 포함됩니다.

```sh
cd ~/workspace/church-platform
python3 deploy/pilot/pack.py
scp build/church-pilot.tar.gz root@테스트서버주소:/root/
```

## 3. 테스트 서버에서 최초 설치

```sh
install -d -m 700 /opt/church-pilot
cd /opt/church-pilot
tar xzf /root/church-pilot.tar.gz
sh start.sh first
```

터미널에서 최상위 관리자 이메일, 이름, 새 비밀번호를 입력하세요. 하늘문교회와 브엘성회가 등록됩니다.
비밀번호는 입력 중 표시되지 않습니다. 기존 개발용 비밀번호와 다른 값을 쓰세요.
초기 등록까지 성공했다면 다시 실행할 때 first를 빼세요. 실패 시 외부 공개 전에 원인을 확인하세요.

## 4. 테스트 서버에서 HTTPS 연결

기존 동일 도메인 설정이 없는지 확인하세요. 아래는 새 인증서를 발급하는 경우입니다.
먼저 HTTP 설정만 적용합니다. 각 단계가 성공한 경우에만 다음 단계로 넘어가세요.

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

발급 경로가 설정과 일치하는지 확인한 뒤 HTTPS를 활성화합니다.
인증서 갱신 시 Apache reload가 실행되도록 서버의 Certbot 갱신 훅도 확인하세요.

```sh
cp app.hyungulab.com.conf /etc/apache2/sites-available/
apache2ctl configtest && systemctl reload apache2
curl -fsS https://app.hyungulab.com/api/v1/health/database
curl -fsSI https://app.hyungulab.com/admin/
```

## 5. Mac에서 아이폰 설치

기존 앱과 번들 ID가 같아 덮어쓸 수 있습니다. 먼저 개발 앱에서 로그아웃하세요.
아이폰을 USB로 연결하고 잠금을 해제한 후 목록에서 실기기 ID를 복사하세요.
Xcode의 유효한 서명과 기기 등록이 필요합니다.

```sh
cd ~/workspace/church-platform
flutter devices
flutter run --release -d 실제아이폰ID --dart-define=API_BASE_URL=https://app.hyungulab.com
```

관리자 웹은 https://app.hyungulab.com/admin/ 입니다. 앱에서 새 관리자 계정으로 로그인하세요.
Wi-Fi를 끄고 로그인, 공지, 방송 시작과 종료, 교회 전환을 확인하세요.

## 재배포 및 중단

DB, 미디어 볼륨, 서버 .env와 이전 패키지를 별도 백업하세요. 스키마 변경은 코드만 되돌려도 복원되지 않습니다.
새 압축을 같은 디렉터리에 풀고 sh start.sh 를 실행합니다. 삭제된 소스가 있다면 이전 소스 디렉터리를 먼저 별도 보관하세요.
.env는 서버에 유지하고 공유하지 마세요. 볼륨 삭제 옵션은 사용하지 마세요.

```sh
cd /opt/church-pilot
docker compose -f compose.json ps
docker compose -f compose.json logs --tail 50 api
```

공개 중단이 필요하면 해당 사이트만 비활성화하고 컨테이너를 정지합니다.

```sh
a2dissite app.hyungulab.com.conf
apache2ctl configtest && systemctl reload apache2
docker compose -f compose.json stop
```
