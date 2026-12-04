# 교회 통합 모바일 앱

Android/iOS용 Flutter 기반 교회 통합 앱입니다. 기본 실행 경로는 FastAPI Backend를
사용하며, Mock Repository는 명시적인 Debug 옵션에서만 사용합니다.

## Backend 연결

API 주소는 빌드에 하드코딩하지 않고 `dart-define`으로 전달합니다. iPhone 실기기에서는
Mac과 같은 네트워크에 연결하고 FastAPI를 외부 접속 가능하게 실행합니다.

```bash
cd backend
source .venv/bin/activate
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000

cd ..
flutter run -d <IPHONE_DEVICE_ID> \
  --dart-define=API_BASE_URL=http://<MAC_LAN_IP>:8000
```

`API_BASE_URL`이 없으면 앱은 로그인 화면을 표시하지만 API 요청 시 설정 안내 오류를
보여줍니다. iOS는 Local Network 범위만 ATS 예외로 선언하며, Android의 cleartext 허용은
Debug manifest에만 있습니다.

Access/Refresh Token은 SharedPreferences에 저장하지 않습니다. iOS Keychain 및 Android
Keystore로 보호되는 앱 전용 저장소를 사용합니다. 401 응답 시 Refresh Token rotation 후
원 요청을 한 번 재시도하고, 실패하면 Token 및 앱의 사용자/교회/Permission 상태를
초기화합니다.

## 명시적 Mock 모드

Mock 모드는 Debug 빌드에서만 다음처럼 활성화할 수 있습니다.

```bash
flutter run --dart-define=USE_MOCK_REPOSITORIES=true
```

Mock 계정의 공통 로그인 비밀번호는 `test1234`입니다.

- `new@church.app`: 별도 권한 없음, 두 교회 소속
- `member@church.app`: `live.access`, `vod.view`
- `staff@church.app`: 하늘문교회 직원 권한, 브엘성회 성도 권한

Mock 모드도 교회 공통 방송 비밀번호를 직접 설정합니다. 앱을 다시 시작하면 초기화됩니다.

## 구조

- `lib/app`: 앱 조립, 세션/Active Church 전역 상태, 동적 Shell
- `lib/core`: 인증 계약, Permission 계산, Navigation 정책, Theme
- `lib/features`: 인증, 교회 선택, 홈, LIVE, 영상, 공지, 팝업 및 관리자 화면
- `lib/shared`: 공통 모델과 Permission Guard

`AppState`는 로그인/로그아웃 및 교회 전환 때 Permission Context와 홈 데이터를
함께 초기화합니다. 메뉴는 `NavigationPolicy.available`이 Effective Permission에
따라 매번 생성하므로 고정 인덱스에 의존하지 않습니다.

## Mock 회원가입과 승인

로그인 화면의 회원가입에서 계정을 생성하고 Repository가 제공하는 교회 목록 중
하나에 가입을 신청할 수 있습니다. 가입 신청은 Membership 단위로 `pending`,
`approved`, `rejected` 상태를 가지며 pending 상태에서는 Role과 Permission이
적용되지 않습니다.

Mock 실행에서는 `더보기 → 개발 도구 → 가입 승인 관리`에서 Role과 사용자별
추가/제외 Permission을 선택해 승인하거나 거절할 수 있습니다. 로그인 화면의 Mock
계정 목록과 관리자 도구, 실행 중 권한 변경 도구는 Release 빌드에 노출되지 않습니다.

실제 API 모드에서도 Debug 관리자 화면은 현재 Active Church의 `member.view`,
`member.manage`, `role.view`, `permission.manage` Effective Permission에 따라 노출되며,
Backend가 매 요청 최종 권한을 다시 검사합니다.

홈, 예배 일정, 현재 방송, 영상 목록과 방송 입장 비밀번호 확인은 API에 연결되어 있습니다.
더보기 → 교회 관리 → LIVE 방송 관리 → 교회 공통 방송 비밀번호에서 숫자 6자리를 설정합니다.
해당 교회의 승인 회원은 바로 시청하고, 승인 대기 회원만 공통 비밀번호를 입력합니다.
배포 시 DB를 0008로 올리고 교회마다 공통 비밀번호를 새로 설정합니다.

검증 순서와 후속 작업은 [개발 진행표](STABILITY.md)를 참고하세요.

## 홈 및 목록 동작

- 홈은 LIVE, 예배 일정, 공지, 영상을 따로 불러옵니다. 화면을 아래로 당기거나 앱으로 돌아오면 다시 조회합니다.
- 홈이 표시되는 동안 45초 간격으로 현재 방송을 확인합니다. LIVE 입장 후 YouTube 플레이어에서 재생합니다.
- 홈에는 고정 우선 공지 3건과 촬영일 기준 공개 영상 3건을 표시합니다.
- 일반 영상, 컬렉션, 공지 목록은 20건씩 표시합니다. 다음 페이지 확인을 위해 한 건을 추가로 요청합니다.
- 서버의 목록 API는 선택 인자 `offset`과 `limit`을 지원합니다. 기존 앱과 호환되도록 생략 시 전체 목록을 반환합니다. 새 앱을 배포하기 전에 백엔드를 먼저 업데이트하세요.

## 변경 후 확인

저장소 루트에서 `flutter analyze`와 `flutter test`를 실행합니다.
백엔드는 `backend`에서 개발 가상환경을 활성화한 뒤 `python -m pytest -m "not integration" -q`로 검사합니다.
MySQL 통합 테스트는 backend/README.md의 테스트 DB 설정을 따릅니다.
실기기에서는 방송 입장과 재생, 백그라운드 복귀, NAS 재생 실패 후 재시도, 교회 전환 중 목록 갱신을 확인합니다.
