# 교회 알림 설정

## 지금 사용할 수 있는 기능

마이그레이션 0015 이후 발생한 알림은 홈 오른쪽 종, 더보기 → 알림함, 가입 승인 대기 화면에서 확인합니다. 목록을 아래로 당겨 갱신합니다. 최근 50건 중 현재 열람 가능한 항목을 표시합니다. 읽음 상태는 계정 단위로 동기화됩니다.

- 일반 공지 등록 시 게시 대상 교회에서 공지 조회 권한이 있는 승인 회원에게 표시합니다. 여러 대상 교회에 속해도 한 번만 등록합니다. 공지 수정과 예약 팝업은 제외합니다.
- 생방송을 방송 중으로 시작하면 해당 교회 승인 회원에게 표시합니다. 제목 수정만으로 재발송하지 않습니다. 종료 후 다시 시작하면 새 알림을 만듭니다.
- 가입 승인 시 신청자에게 표시합니다. 승인 전에 푸시를 받으려면 대기 화면에서 미리 휴대폰 알림을 켭니다.
- 0018부터 지출결의 상신 시 같은 교회의 승인 권한자 중 작성자를 제외한 사람에게 요청을 보냅니다. 승인·반려 결과는 작성자에게 보냅니다. 회수·재상신·결재 처리 시 이전 상태의 알림과 대기 중인 발송을 정리합니다. 이미 기기에 전달된 알림은 회수되지 않습니다. 알림함에서 누르면 해당 교회의 문서 권한을 다시 확인하고 상세 화면을 엽니다.
- 새 알림은 기기 등록 이후부터 푸시 대상입니다. 휴대폰 알림을 누르면 앱이 열립니다. 상세 내용은 알림함에서 확인합니다. 교회가 자동 전환되지는 않습니다.

## 푸시 활성화 준비

인증 설정이 없으면 알림함만 사용합니다. 운영 전 HTTPS API 주소를 사용하고 서버 키는 저장소 밖에 보관합니다. 앱에 서버 키를 포함하지 마세요.

### iPhone

1. Apple Developer 팀에서 앱 식별자 `kr.churchapp.churchApp`에 Push Notifications를 활성화합니다. 서명할 팀과 실제 번들 ID를 확인합니다.
2. Xcode에서 Runner 타깃 → Signing & Capabilities → + Capability → Push Notifications를 추가하고 프로비저닝 프로필을 갱신합니다. 발급받은 APNs 인증 키 파일(.p8)은 서버에만 둡니다.
3. API 서버와 발송 프로세스에 아래 환경 변수를 설정합니다. 개발 서명은 sandbox, TestFlight와 배포 서명은 production을 사용합니다. 환경별 서버와 DB를 분리합니다.

```sh
export APNS_TEAM_ID='팀 ID'
export APNS_KEY_ID='키 ID'
export APNS_KEY_FILE='/서버경로/AuthKey.p8'
export APNS_TOPIC='kr.churchapp.churchApp'
export APNS_ENV='sandbox'
```

### Android

1. Firebase 프로젝트에 Android 앱 `kr.churchapp.church_app`을 등록하고 앱 설정 파일을 `android/app/google-services.json`에 둡니다.
2. Firebase Cloud Messaging HTTP v1 API를 활성화하고 발송 권한이 있는 서비스 계정을 준비합니다. 서비스 계정 JSON은 서버에만 둡니다.
3. API와 발송 프로세스에 아래 환경 변수를 설정합니다.

```sh
export FCM_PROJECT_ID='프로젝트 ID'
export GOOGLE_APPLICATION_CREDENTIALS='/서버경로/firebase-admin.json'
```

## 서버와 기기 확인

준비된 플랫폼부터 켤 수 있습니다. API와 발송 프로세스는 같은 DB 및 환경 변수를 사용합니다. 셸에서 사용하는 개발 환경 파일은 기존 방식으로 먼저 로드합니다. 운영용 설정과 섞지 마세요.

```sh
cd ~/workspace/church-platform/backend
.venv/bin/python -m pip install -r requirements-push.txt
.venv/bin/alembic upgrade head
export PUSH_ENABLED=1
```

위 설정으로 API를 재시작하고 동일한 환경의 별도 터미널에서 아래 명령을 실행합니다. 운영 시에는 발송 프로세스를 상시 실행합니다.

```sh
.venv/bin/python -m app.scripts.push_worker
```

1. 네이티브 설정 변경 후 앱을 완전히 다시 빌드합니다. 실기기 알림함에서 수신 스위치를 켜고 OS 권한을 허용합니다.
2. 테스트 전용 교회와 계정에서 공지 등록, 방송 시작, 가입 승인을 각각 확인합니다. 운영 회원에게 테스트 공지를 보내지 마세요.
3. 알림함에는 보이지만 휴대폰에 표시되지 않으면 OS 권한, 기기 등록, 발송 프로세스 출력, 서명 환경을 확인합니다. 스위치는 서버 설정 여부를 표시하며 외부 발송 성공을 보장하지 않습니다.
4. 발송 직전 권한과 방송 상태를 다시 확인합니다. 실패 시 최대 4회 재시도합니다. 방송은 10분, 나머지는 24시간이 지나면 대기 발송을 건너뜁니다. 제공자가 수락해도 실제 표시 여부는 기기 상태에 따라 달라집니다.
5. 로그아웃 시 기기 연결을 해제합니다. 오프라인이면 다음 로그인 시 다시 시도하므로 공용 기기는 연결된 상태에서 수신을 끄고 로그아웃합니다.

[Apple APNs 설정](https://developer.apple.com/help/account/capabilities/communicate-with-apns-using-authentication-tokens/) · [Firebase Android 설정](https://firebase.google.com/docs/android/setup)
