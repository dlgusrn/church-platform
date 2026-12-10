# 교회 통합 모바일 앱

Android/iOS용 Flutter 기반 교회 통합 앱입니다. 기본 실행 경로는 FastAPI Backend를
사용하며, Mock Repository는 명시적인 Debug 옵션에서만 사용합니다.

## 관리자 웹

기존 PHP 관리자에서 앱을 함께 운영하려면 [연결 및 복구 절차](deploy/pilot/WEB_BRIDGE.md)를 참고하세요.

시연 서버의 화면만 수정했다면 맥에서 `bash deploy/pilot/update-admin.sh`를 실행합니다. [변경 종류별 배포 방법](deploy/pilot/UPDATES.md)을 참고하세요.

FastAPI를 실행한 뒤 Mac에서 [교회 관리](http://127.0.0.1:8000/admin/)를 엽니다.
별도 프런트엔드 실행 명령은 없습니다. 앱 계정으로 로그인하면 관리 권한이 있는 교회와 메뉴가 표시됩니다.
같은 탭을 새로고침하면 인증을 갱신하고 선택한 교회와 메뉴를 복원합니다. 아이디 저장을 선택하면 이메일 또는 휴대전화만 저장합니다.

- 대시보드에는 방송 미리보기와 실시간 접속자 수, 이름을 표시합니다.
  앱의 방송 화면에서 3초마다 접속을 보고합니다. 대시보드는 1초마다 조회하며 최근 7초 내 응답한 계정만 한 명씩 집계합니다.
  같은 계정으로 여러 기기에서 동시에 시청할 수 있습니다. 방송 종료 또는 재시작 시 접속 명단과 입장 시각을 초기화합니다.
  같은 링크를 다시 사용해도 이전 방송의 접속 요청은 거부합니다. 방송별 시청 이력과 누적 시청 시간은 저장하지 않습니다.
  홈 조회, 구버전 앱, 기존 PHP 사이트, YouTube 직접 시청은 포함되지 않습니다. 실제 재생 여부는 집계하지 않습니다.
- 동명이인은 전체 계정 생성 시각과 ID 순으로 A, B, …, Z, AA를 붙입니다. 중복이 없는 이름은 그대로 표시합니다.
  현재 이름 기준으로 다시 계산하므로 개명이나 삭제로 표시가 달라질 수 있습니다. 계정 식별과 비밀번호 초기화에는 원본 정보를 사용합니다.
  현재 가입 이름은 본인인증을 거치지 않습니다.
- 교회 관리 권한자는 관리 기록에서 최근 100건의 작업자, 시각, 대상 번호와 작업 종류를 조회합니다.
  방송, 공지, 팝업, 일정, 회원 승인 및 권한 등 주요 변경이 대상입니다. 비밀번호나 공지 본문은 저장하지 않습니다.
- 생방송은 **생방송 등록**에서 예배 종류를 선택하고 새 YouTube 링크를 입력합니다.
  예정으로 저장하고 링크를 확인한 뒤 방송 시작을 누릅니다. 시작과 종료는 앱의 공개 상태를 변경하며 YouTube 송출은 별도로 조작합니다.
- 공지사항 메뉴에서 일반과 팝업을 각각 등록합니다. 최상위 관리자는 게시 대상을 전체 또는 여러 교회로 정할 수 있습니다.
  전체에는 이후 추가되는 교회도 포함됩니다. 수정은 작성한 교회를 선택해서 진행합니다.
- 노출 기간은 팝업에만 적용하며 한국 시간으로 입력합니다. 이미지가 있으면 비활성으로 저장하고 이미지를 추가한 뒤 활성화합니다.
- 예배 일정은 홈 표시 여부와 순서를 설정합니다. 가입 대기 상단에는 승인 회원 수와 대기 인원이 표시됩니다. 관리자는 역할을 선택해 승인하거나 신청을 거절할 수 있습니다.

기존 서버 배포 시 `backend/app/admin_web`을 포함하고 동일한 HTTPS 도메인의
`/admin/`과 `/api/v1/`을 FastAPI로 전달합니다. 서버 업데이트 전 DB를 백업하고 backend에서 환경 설정을 불러온 뒤 `alembic upgrade head`로 접속자 및 관리 기록 테이블을 추가합니다.
웹 로직 테스트는 프로젝트 루트에서 Node.js 22 이상으로 `node --test tool/admin_web.test.cjs`를 실행합니다.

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
- `member@church.app`: `live.access`, `vod.view`, `notice.view`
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
- 홈이 표시되는 동안 3초 간격으로 현재 방송을 확인합니다. LIVE 입장 후 YouTube 플레이어에서 재생합니다.
- 홈에는 고정 우선 공지 3건과 촬영일 기준 공개 영상 3건을 표시합니다.
- 일반 영상, 컬렉션, 공지 목록은 20건씩 표시합니다. 다음 페이지 확인을 위해 한 건을 추가로 요청합니다.
- 서버의 목록 API는 선택 인자 `offset`과 `limit`을 지원합니다. 기존 앱과 호환되도록 생략 시 전체 목록을 반환합니다. 새 앱을 배포하기 전에 백엔드를 먼저 업데이트하세요.

## 변경 후 확인

저장소 루트에서 `flutter analyze`와 `flutter test`를 실행합니다.
백엔드는 `backend`에서 개발 가상환경을 활성화한 뒤 `python -m pytest -m "not integration" -q`로 검사합니다.
MySQL 통합 테스트는 backend/README.md의 테스트 DB 설정을 따릅니다.
실기기에서는 방송 입장과 재생, 백그라운드 복귀, NAS 재생 실패 후 재시도, 교회 전환 중 목록 갱신을 확인합니다.

## 방송과 공지 시연

Mac에서 예시 데이터로 앱 화면 7장을 다시 만들려면 프로젝트 루트에서 실행합니다.
결과 HTML은 인터넷 없이 열리며 실제 교회 데이터를 변경하지 않습니다.

```bash
flutter test tool/demo/screens_test.dart && python3 tool/demo/gallery.py
open build/demo/church-demo.html
```

실제 동작은 로컬 API 서버를 8000 포트로 실행한 후 아래 명령을 각각 별도 터미널에서 실행합니다.
시뮬레이터는 미리 켜두고 실제 iPhone은 Mac과 같은 네트워크에 연결합니다.
VPN 등으로 주소가 다르면 phone 뒤에 `--host 맥의WiFi주소`를 지정합니다.

```bash
python3 tool/demo/run_ios.py sim
python3 tool/demo/run_ios.py phone
```

1. 시뮬레이터 관리자 계정과 iPhone 일반 성도 계정에서 같은 테스트 교회를 선택합니다.
2. 관리자가 방송을 시작하고 성도 홈에서 카드와 재생을 확인합니다. 다른 예배 시작은 차단되어야 합니다.
3. 승인 대기 계정으로 교회 공용 비밀번호를 확인합니다. 방송 종료 또는 영상 교체 후 3초 간격으로 변화를 감지합니다.
4. 일반 공지를 등록한 뒤 성도 홈, 목록 상단, 상세에서 30초 간격으로 갱신되는지 확인합니다.
5. 팝업을 활성화하고 홈에서 확인합니다. 열린 상태에서 비활성화하면 10초 간격으로 확인해 닫힙니다.
