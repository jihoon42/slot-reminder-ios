# slot-reminder-ios

42 평가 슬롯 리마인더의 iOS 앱(SwiftUI, iOS 17+, Swift 6). 서버는 형제 폴더 `../server`(`jihoon42/slot-reminder-server`, 운영 `https://api.slotremind.com/v1`). 설계 문서를 먼저 읽는다.

| 경로 | 내용 |
|---|---|
| `docs/app-ios.md` | 앱 설계 v0.1 — 결정, 구조, 화면, 흐름, 격자, 다국어, 테스트, 계정·키, 구현 순서, 열린 문제 |
| `CLAUDE.md` | Claude Code 세션용 작업 지침(규칙, 명령, 코드 관례) |
| `project.yml` | XcodeGen 정의. `make generate`가 `SlotRemind.xcodeproj`와 `SlotRemind/Info.plist`를 만든다(둘 다 생성물, 커밋하지 않음). 테스트 타깃 둘의 Info.plist는 `GENERATE_INFOPLIST_FILE`로 빌드 때 Xcode가 만든다(없으면 서명 단계에서 실패) |
| `Config/` | `Debug.xcconfig`·`Release.xcconfig`(`API_BASE_URL`), `Local.xcconfig.example`(실기기 서명 팀 → `Local.xcconfig`, 커밋하지 않음) |
| `SlotRemind/` | 앱 소스 — `App`(진입점, `AppDependencies` 조립: `SessionStore` + `AgendaStore`, `RootView` 로그인 게이트와 포그라운드 로드, 탭 4개), `Features`(`Auth`: 로그인·심사용 로그인, `Upcoming`: 다가오는 목록 + 순수 `UpcomingSections`, `Week`: 순수 `WeekLayout`(격자 그리기는 3b, 뷰는 자리만), `Settings`: 계정·정보, `Timetable`은 자리만), `Services`(`AppConfiguration`, `SecretStore`/Keychain, `SessionVault`, `SessionStore`, `UserProfileCache`, `AgendaStore`, `AgendaCache`, Debug 전용 `UITestTransport`), `Model`(`User`, `SessionState`, `APIFailure`, `LoginError`, `LoginLink`, `AgendaItem`과 케이스 타입, `Agenda`·`SyncStatus`, `AgendaState`, `TimeRules`), `Resources`(String Catalog en·ko·fr, 에셋) |
| `SlotRemindTests/` | Swift Testing 단위 테스트(순수 함수는 테이블 테스트). `Support/`의 가짜 `ClientTransport`와 `Fixtures/*.json`(스펙대로 손으로 쓴 응답 — `agenda.json`은 4주짜리 합성 아젠다, 종류 전부·비공개 평가자·자정 넘김·종일·취소 포함; 실서버 캡처로 바꿀 때 토큰·코드·다른 학생 로그인은 지운다) |
| `SlotRemindUITests/` | XCUITest 스모크 1개 — `-uiTesting`으로 실행해 로그인 화면 → 심사용 로그인(가짜 서버) → 탭 4개 → 다가오는 탭의 슬롯·평가 행 → 로그아웃 |
| `Packages/APIClient/` | 서버 스펙 사본(`openapi.yaml`, 원본 서버 커밋은 `openapi.commit`)에서 swift-openapi-generator 플러그인이 **빌드 때** 클라이언트를 생성(생성물은 커밋하지 않음). `AuthMiddleware`(Bearer 헤더, 인증된 요청의 401 → `SessionExpiredError`), `LenientISO8601DateTranscoder`(서버가 소수점 초를 붙이거나 안 붙이거나 디코드), `APIClientFactory` |
| `scripts/sync-spec.sh` | `../server/api/openapi.yaml`을 패키지로 복사하고 서버 커밋 해시를 기록(`make spec`) |
| `.github/workflows/ci.yml` | **PR에서만** 도는 CI(macOS 분은 10배; `*.md`·`docs/`만 바뀐 PR은 건너뛴다) — xcodegen → swift-format lint → iPhone 16 시뮬레이터 테스트 |
| `.swift-format` | 코드 스타일(들여쓰기 4, 120자, 강제 언래핑 금지) |

## 처음 한 번

1. **Xcode 16.4 이상**(App Store; 이 맥은 27.0으로 확인). Command Line Tools만으로는 `xcodebuild`도 시뮬레이터도 없다.
   ```sh
   sudo xcode-select -s /Applications/Xcode.app
   sudo xcodebuild -license accept
   xcodebuild -runFirstLaunch                 # 시뮬레이터 런타임 등 추가 컴포넌트
   xcrun simctl list devices available        # iPhone 16, iPhone SE (3rd generation)이 보여야 한다
   ```
   Xcode 27은 iPhone 17·18 기기만 만들어 두므로 두 대가 목록에 없으면 직접 만든다(기종 정의는 들어 있다). 런타임 id는 `xcrun simctl list runtimes`로 확인:
   ```sh
   xcrun simctl create "iPhone 16" com.apple.CoreSimulator.SimDeviceType.iPhone-16 com.apple.CoreSimulator.SimRuntime.iOS-27-0
   xcrun simctl create "iPhone SE (3rd generation)" com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation com.apple.CoreSimulator.SimRuntime.iOS-27-0
   ```
2. `brew install xcodegen`
3. `make generate && open SlotRemind.xcodeproj` — Xcode가 swift-openapi-generator 플러그인 신뢰를 물으면 **Trust & Enable**. 명령줄(`make build`·`make test`)은 `-skipPackagePluginValidation`으로 그 물음을 건너뛴다.

## 명령

| 명령 | 하는 일 |
|---|---|
| `make spec` | `../server/api/openapi.yaml` → `Packages/APIClient/Sources/APIClient/openapi.yaml`, 서버 커밋을 `openapi.commit`에 |
| `make generate` | `project.yml` → `SlotRemind.xcodeproj`(`build`·`test`는 `project.yml`이 더 새로우면 알아서 다시 만든다) |
| `make build` | Debug 빌드, iPhone 16 시뮬레이터 |
| `make test` | 단위(Swift Testing) + APIClient 패키지 테스트 + UI 스모크. 결과 번들 `TestResults.xcresult` |
| `make lint` / `make format` | swift-format 검사(경고도 실패) / 자동 정리 |
| `make clean` | DerivedData, 생성 프로젝트, 결과 번들, 패키지 `.build` 삭제 |

375pt 폭 확인은 SE 시뮬레이터로, 실패 내용은 결과 번들에서:

```sh
DESTINATION='platform=iOS Simulator,name=iPhone SE (3rd generation)' make test
xcrun xcresulttool get test-results tests --path TestResults.xcresult
```

Xcode 없이(Command Line Tools만) 되는 것은 패키지뿐 — 스펙에서 생성이 되는지와 `AuthMiddleware`를 확인한다:

```sh
cd Packages/APIClient && swift build && swift test --disable-xctest
```

## 서버 주소

`Config/Debug.xcconfig`·`Config/Release.xcconfig`의 `API_BASE_URL`이 `Info.plist`(`project.yml`의 `info.properties`)를 거쳐 `AppConfiguration.apiBaseURL`이 된다. xcconfig에서 `//`는 주석이라 `https:/$()/api.slotremind.com/v1`처럼 쓴다. 로컬 서버(`../server`: `make db-up && ./bin/slotreminder serve`)에 붙일 때는 Debug 값을 `http:/$()/localhost:8080/v1`로 바꾼다. 시뮬레이터에서 `localhost` 같은 비정규 호스트명은 ATS 대상이 아니라 예외 없이 붙는 것이 기대값이고, 막히면 그때 `project.yml`의 Info.plist에 `NSAppTransportSecurity`(`localhost` 예외)를 Debug 전용으로 넣는 방법을 정한다(Info.plist가 설정별로 나뉘지 않아 아직 미결).

## 실제 로그인 확인(시뮬레이터)

`make test`가 만든 앱을 그대로 올린다(Xcode에서 ⌘R 해도 같다):

```sh
xcrun simctl boot "iPhone 16" 2>/dev/null; open -a Simulator
xcrun simctl install booted DerivedData/Build/Products/Debug-iphonesimulator/SlotRemind.app
xcrun simctl launch booted com.slotremind.app
```

1. "Log in with 42" → iOS가 "SlotRemind"이 api.slotremind.com으로 로그인하려 한다는 창을 띄우면 계속 → 42 로그인·동의 → 앱으로 돌아오면 탭 4개.
2. 다가오는 탭 → 인트라에서 연 슬롯 창이 "Open slot" 행(시각 범위 · 길이 · 남은 시간)으로, 예약된 평가가 프로젝트명 행으로 보인다. 아무것도 없으면 안심 문구 한 줄. Debug 빌드는 하단에 `sync: synced 12:55 · refresh: requested=true · tz: ok · loading: false` 같은 한 줄이 붙는다(3b의 상태 줄이 대신할 때까지).
3. 다가오는 목록을 당겨서 새로고침 → 하단 줄의 `refresh:`가 `requested=true`(서버가 동기화를 당김) 또는 `requested=false`(60초 안에 이미 돌았음)로 바뀐다. 콘솔로 보려면: `xcrun simctl spawn booted log stream --predicate 'subsystem == "com.slotremind.app" AND category == "agenda"' --style compact`.
4. 설정 탭 → 계정 절에 로그인·이름·캠퍼스(스펙에 id만 있다)·시간대. "Log out" → 로그인 화면(아젠다 캐시도 지워진다).
5. 앱을 죽였다 켜면 로그인 없이 바로 탭이 뜨고(Keychain의 토큰 + 캐시된 프로필, 뒤에서 `getMe`), 다가오는 목록은 디스크 캐시로 먼저 채워진 뒤 갱신된다. 비행기 모드로 켜면 하단 줄이 `offline`이 되고 목록은 남는다.
6. 실패하면 로그인 화면의 문구만 보면 된다(토큰·코드는 안 들어간다). 콘솔 출력을 옮길 때는 URL의 `code=` 뒤 값을 지운다.

## 실기기(사용자가 Xcode에서)

`cp Config/Local.xcconfig.example Config/Local.xcconfig` 뒤 Apple ID 개인 팀의 id를 넣으면 무료 계정으로도 설치된다(7일마다 재서명, `docs/app-ios.md` §10). 푸시는 유료 계정이 생기는 6단계부터.

## 상태

- **3a(아젠다 데이터·`WeekLayout`·다가오는 탭) — 로컬 완료(2026-10-06, 브랜치 `step3a-agenda`), 운영 서버 확인 대기(사용자, 위 "실제 로그인 확인" 2·3).** `Model`의 아젠다 타입(`AgendaItem` enum + 케이스 struct, `Agenda`, `SyncStatus`; 스펙의 nullable만 Optional, 서버가 생략한 키와 명시적 null 둘 다 nil), `TimeRules`(월요일 시작 주 경계, DST), `WeekLayout`(순수: 열·lane·오버레이·자정 분할·축 확장, `docs/app-ios.md` §7), `AgendaCache`(Application Support의 사용자별·주별 JSON), `AgendaStore`(현재 주 −1~+2주를 `getAgenda` 하나로, 캐시 먼저, `requestSync` → `requested`면 1.5초 → `getAgenda`, 60초 안 재요청은 `getSyncStatus`, `SyncState`/`TimeZoneMismatch`/`RefreshOutcome`/`isLoading`), 다가오는 탭(시스템 `List`, 날짜 섹션, 평가·슬롯 창·일정만, 14일, 취소 제외, 당겨서 새로고침, 빈 상태 한 줄, Debug 상태 줄), 문자열 ko·fr(새 키와 탭 제목 4개). 주간 탭은 자리 표시 그대로; 격자 그리기·상세 시트·배너는 3b. 검증: `make lint` 통과, `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 88건(앱 82: `SessionStore` 18·`WeekLayout` 16·`AgendaStore` 14·Model 변환 7·`TimeRules` 6·`AgendaCache` 5·`UpcomingSections` 5·`AppConfiguration` 4·`APIFailure` 3·`KeychainStore` 2·`LoginLink` 2, 패키지 5, UI 스모크 1 — 다가오는 행 확인 추가).
- **2단계(세션·로그인) — 로컬 완료(2026-09-18), 운영 서버 실제 로그인 확인 대기(사용자).** `SessionStore` 상태 기계(§5.1: signedOut → authenticating → signedIn; 401·만료·로그아웃), `SessionVault`(Keychain의 세션 토큰·`install_id`, 401 신호), 로그인 화면(앱 이름·한 줄·"Log in with 42"·작은 심사용 로그인, 시스템 컴포넌트만), `WebAuthenticationSession`으로 `/auth/login?platform=ios` → `slotreminder://auth?code=` → `exchangeLoginCode`, 심사용(데모) 로그인 시트, 로그아웃, 설정 탭의 계정 절, 오류 매핑(`APIFailure`·`LoginError`, §5.5), 재시작 때 캐시된 프로필로 바로 복원한 뒤 `getMe` 갱신, 패키지의 관대한 RFC 3339 날짜 디코더(서버가 소수점 초를 붙이기도 안 붙이기도 해서 필요).
- 검증된 것: `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 35건(앱 29: `SessionStore` 전이 18·`AppConfiguration` 4·`APIFailure` 3·`LoginLink` 2·`KeychainStore` 2, 패키지 5, UI 스모크 1: 로그인 화면 → 심사용 로그인(가짜 서버) → 탭 4개 → 로그아웃). `make lint` 통과. `xcodebuild`는 String Catalog를 갱신하지 않아 새 키는 스크립트로 넣었다(Xcode 빌드가 다시 동기화해도 같은 형식).
- 남은 것(사용자): 위 "실제 로그인 확인"대로 시뮬레이터에서 운영 서버 42 로그인 → 설정 탭에 로그인·캠퍼스가 보이면 2단계, 다가오는 탭에 내 열린 슬롯 창이 보이고 당겨서 새로고침이 `requested`를 반영하면 3a 완료 기준(§11) 충족. 그다음 3b(격자 그리기). `registerDevice`는 6단계(푸시)에서 `install_id`와 함께 붙인다.
- 1단계(골격): PR #1로 `main`에 머지. 첫 빌드 로그의 `error: the following command failed with exit code 0 but produced no further output` 두 줄은 무해하다(재빌드에서 사라짐, 원인 미확인).
