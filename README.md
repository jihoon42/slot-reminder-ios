# slot-reminder-ios

42 평가 슬롯 리마인더의 iOS 앱(SwiftUI, iOS 17+, Swift 6). 서버는 형제 폴더 `../server`(`jihoon42/slot-reminder-server`, 운영 `https://api.slotremind.com/v1`). 설계 문서를 먼저 읽는다.

| 경로 | 내용 |
|---|---|
| `docs/app-ios.md` | 앱 설계 v0.1 — 결정, 구조, 화면, 흐름, 격자, 다국어, 테스트, 계정·키, 구현 순서, 열린 문제 |
| `docs/design.md` | 디자인 규칙 v0.2 — 토큰 값(§4), 격자 시각 규칙(§5), 상태별 Preview 목록(§6), 코드로 옮기는 규칙(§8), 고칠 것(§10) |
| `CLAUDE.md` | Claude Code 세션용 작업 지침(규칙, 명령, 코드 관례) |
| `project.yml` | XcodeGen 정의. `make generate`가 `SlotRemind.xcodeproj`와 `SlotRemind/Info.plist`를 만든다(둘 다 생성물, 커밋하지 않음). 테스트 타깃 둘의 Info.plist는 `GENERATE_INFOPLIST_FILE`로 빌드 때 Xcode가 만든다(없으면 서명 단계에서 실패) |
| `Config/` | `Debug.xcconfig`·`Release.xcconfig`(`API_BASE_URL`), `Local.xcconfig.example`(실기기 서명 팀 → `Local.xcconfig`, 커밋하지 않음) |
| `SlotRemind/` | 앱 소스 — `App`(진입점, `AppDependencies` 조립: `SessionStore` + `AgendaStore` + `TimetableStore` + `EventStore` + `BannerDismissals`, `RootView` 로그인 게이트와 포그라운드 로드·계정 전환, 탭 4개), `Features`(`Auth`: 로그인·심사용 로그인, `Week`: 주간 격자(`WeekGrid`·`DayColumn`, 순수 `WeekLayout`·`WeekGridMetrics`·`WeekText`·`WeekSelection`·`WeekLongPress`, UIKit 길게 누르기 층 `WeekPressLayer`)와 상태 줄·배너(`WeekStatusBar`, 순수 `WeekStatus`), 빈 칸 길게 누르기 → 일정/반복 일정 추가, `Detail`: 블록·종일 칩·다가오는 행이 여는 상세 시트(수업·일정은 "편집"), `Upcoming`: 다가오는 목록 + 순수 `UpcomingSections`, `Settings`: 설정 탭(`SettingsView`·`LeadsPicker`, 순수 `SettingsText`), `Feeds`: 피드 목록·만들기(URL 1회)·상세(`FeedsView`·`FeedCreateSheet`·`FeedDetailView`, 순수 `FeedText`), `Notifications`: 알림 이력(`NotificationHistoryView`, 순수 `NotificationSections`·`NotificationText`), `Timetable`: 세트 목록·세트 화면·세트 시트·수업 편집기(`TimetableListView`·`TimetableSetView`·`TimetableSetEditor`·`TimetableItemEditor`·`CellEditor`, UIKit 15분 피커 `QuarterHourPicker`, 순수 `TimetableSections`·`TimetableText`·`TimetableItemDraft`·`ColorChoice`·`TimetableFormErrors`), `Events`: 일정 편집기(`EventEditor`, 순수 `EventDraft`·`EventFormErrors`)), `Services`(`AppConfiguration`, `SecretStore`/Keychain, `SessionVault`, `SessionStore`, `UserProfileCache`, `AgendaStore`, `AgendaCache`, `TimetableStore`, `EventStore`, `SettingsStore`, `FeedStore`, `NotificationHistoryStore`, `LocaleSync`, `BannerDismissals`, Debug 전용 `UITestTransport`·`SampleAgenda`·`SampleTimetables`·`FakeEventServer`·`FakeSettingsServer`·`SampleNotifications`), `Model`(`User`, `SessionState`, `APIFailure`, `LoginError`, `LoginLink`, `AgendaItem`과 케이스 타입, `AgendaItemText`, `Agenda`·`SyncStatus`, `AgendaState`, `TimeRules`, `IntraLinks`, `LocalDate`, `Timetable`과 입력 타입, `PersonalEventInput`), `Resources`(String Catalog en·ko·fr, 에셋의 colorset, `DesignTokens`) |
| `SlotRemindTests/` | Swift Testing 단위 테스트(순수 함수는 테이블 테스트). `Support/`의 가짜 `ClientTransport`와 `Fixtures/*.json`(스펙대로 손으로 쓴 응답 — `agenda.json`은 4주짜리 합성 아젠다, 종류 전부·비공개 평가자·자정 넘김·종일·취소 포함; `timetables.json`은 세트 둘에 키 생략·명시적 null, 그 밖에 생성·수정·수업·일정 응답과 409·400·404 본문; 실서버 캡처로 바꿀 때 토큰·코드·다른 학생 로그인은 지운다) |
| `SlotRemindUITests/` | XCUITest 스모크 1개 — `-uiTesting`으로 실행해 로그인 화면 → 심사용 로그인(가짜 서버) → 탭 4개 → 주간 격자의 블록 → 상세 시트(평가·슬롯 창, 스크린샷을 첨부로 남김) → 주 이동(격자 위 스와이프·빈 칸 탭은 길게 누르기로 잡히지 않는다) → 다가오는 탭의 슬롯·평가 행 → 시간표 탭에서 샘플 세트에 수업 추가(토요일) → 주간 격자에 그 블록 → 다음 주 일요일 빈 칸 길게 누르기 → 일정 추가·저장 → 격자의 블록 → 다가오는 탭의 그 행 → 상세 시트("Edit") → 로그아웃 |
| `Packages/APIClient/` | 서버 스펙 사본(`openapi.yaml`, 원본 서버 커밋은 `openapi.commit`)에서 swift-openapi-generator 플러그인이 **빌드 때** 클라이언트를 생성(생성물은 커밋하지 않음). `AuthMiddleware`(Bearer 헤더, 인증된 요청의 401 → `SessionExpiredError`; 스펙의 `security: []` operation에는 토큰을 붙이지 않는다), `LenientISO8601DateTranscoder`(서버가 소수점 초를 붙이거나 안 붙이거나 디코드), `APIClientFactory` |
| `scripts/sync-spec.sh` | `../server/api/openapi.yaml`을 패키지로 복사하고 서버 커밋 해시를 기록(`make spec`) |
| `scripts/check-design.sh` | `docs/design.md` §8.2의 금지 패턴(고정 글자 크기, 색 리터럴, `DesignTokens.swift` 밖의 색 이름, 그림자, 그라데이션) 검사 — `make lint`에 들어 있다 |
| `.github/workflows/ci.yml` | **PR에서만** 도는 CI(macOS 분은 10배; `*.md`·`docs/`만 바뀐 PR은 건너뛴다) — xcodegen → `make lint`(swift-format + `check-design.sh`) → iPhone 16 시뮬레이터 테스트. CI는 macos-15 이미지 기본 Xcode(16.4, iOS 18.5 시뮬레이터)로 돌고 로컬은 최신 iOS라, 날짜·시간 포맷은 로컬 통과 ≠ CI 통과다. 구형 iOS 검증이라 일부러 둔다. |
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
| `make lint` / `make format` | swift-format 검사(경고도 실패) + `scripts/check-design.sh` / 자동 정리 |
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
# Xcode 27부터 Simulator.app이 Device Hub(com.apple.dt.Devices)로 바뀌었다. 그 전 Xcode는 `open -a Simulator`.
xcrun simctl boot "iPhone 16" 2>/dev/null; open -b com.apple.dt.Devices
xcrun simctl install booted DerivedData/Build/Products/Debug-iphonesimulator/SlotRemind.app
xcrun simctl launch booted com.slotremind.app
```

1. "Log in with 42" → iOS가 "SlotRemind"이 api.slotremind.com으로 로그인하려 한다는 창을 띄우면 계속 → 42 로그인·동의 → 앱으로 돌아오면 탭 4개.
2. 주간 탭 → 인트라에서 연 슬롯 창이 격자에 점선 블록("Open slot")으로, 예약된 평가가 채운 블록(프로젝트명 + 역할)으로 보인다(3b 완료 기준). 툴바 아래 상태 줄은 "Updated 2 minutes ago" 같은 한 줄. 블록을 누르면 상세 시트가 뜨고(슬롯 창: 청크 수 × 15분, "Open slots page on Intra"), "Done"으로 닫는다. 화살표·좌우 스와이프로 주를 옮기고 "Today"로 돌아온다.
3. 다가오는 탭 → 같은 슬롯 창이 "Open slot" 행(시각 범위 · 길이 · 남은 시간)으로, 평가가 프로젝트명 행으로 보인다. 아무것도 없으면 안심 문구 한 줄.
4. 격자나 다가오는 목록을 당겨서 새로고침 → 결과는 화면이 아니라 **로그**로 본다(3b 완료 기준의 `requested`): 다른 터미널에서 아래를 켜 두면 `sync requested=true trigger=pullToRefresh`(서버가 동기화를 당김) 또는 `requested=false`(60초 안에 이미 돌았음)와 `agenda loaded weeks=4 items=…`가 찍힌다. `requested=true`면 그 사이에 `sync finished (read N)`(2초 간격의 N번째 상태 읽기에서 `last_success_at`이 바뀜) 또는 `sync still running after 10 status reads`(20초 안에 안 끝남)가 하나 더 찍힌다. 화면의 상태 줄은 "Updating…"(동기화를 기다리는 동안 길게는 20초)을 거쳐 "Updated just now"가 된다.
   ```sh
   xcrun simctl spawn booted log stream --predicate 'subsystem == "com.slotremind.app" AND category == "agenda"' --style compact
   ```
5. 설정 탭 → 계정 절에 로그인·이름·캠퍼스(스펙에 id만 있다)·시간대. "Log out" → 로그인 화면(아젠다 캐시도 지워진다).
6. 앱을 죽였다 켜면 로그인 없이 바로 탭이 뜨고(Keychain의 토큰 + 캐시된 프로필, 뒤에서 `getMe`), 격자와 다가오는 목록은 디스크 캐시로 먼저 채워진 뒤 갱신된다. 비행기 모드로 켜면 상태 줄이 "Offline · last updated …"가 되고 격자·목록은 남는다.
7. 기기 시간대가 서버의 `timezone`과 다른 오프셋이면(예: 시뮬레이터의 맥 시간대를 바꾼 뒤) 주간 탭에 시간대 배너가 뜬다. "Keep"은 앱을 다시 켤 때까지 숨기고, "Switch time zone"은 확인 뒤 서버 값을 바꾼다 — 실제 계정의 알림 시각이 바뀌므로 확인만 하려면 "Keep".
8. 실패하면 로그인 화면의 문구만 보면 된다(토큰·코드는 안 들어간다). 콘솔 출력을 옮길 때는 URL의 `code=` 뒤 값을 지운다(로그 스트림의 `agenda` 줄에는 토큰·코드·로그인이 들어가지 않는다).
9. **4a 완료 기준(시간표) — 확인됨(2026-10-07).** 시간표 탭 → "+"로 세트 하나(이름·기간) → 바로 그 세트 화면 → "+"로 수업 하나(제목, 칸 하나) → 저장하면 목록에 보이고, 주간 탭의 그 요일에 `class` 블록이 뜬다(쓰기 뒤 아젠다를 다시 받는다; 로그에 `agenda loaded weeks=…`). 같은 수업을 열어 "시간 추가"로 같은 요일·같은 시각의 칸을 하나 더 넣고 저장하면 그 칸 아래에 "이 시간표의 다른 시간과 겹쳐요."가 뜬다(409, 서버의 EXCLUDE 제약). 다 보고 나면 세트 정보(ⓘ)에서 세트를 지운다 — 운영 데이터이므로.
11. **5단계 완료 기준(설정·피드·알림 이력).** 설정 탭 → 토글 하나를 바꾸면 반 초 뒤 저장되고(실패하면 그 절 아래 한 줄과 함께 값이 돌아온다), 앱을 죽였다 켜도 그대로다; "평가 리마인더" → 프리셋을 고르거나 분을 직접 넣으면 요약이 바뀐다 → 서버 왕복 확인. "캘린더 피드" → "+" → 만들기 → URL 화면에서 **"캘린더에 구독"** → iOS가 구독을 묻는다 → 아이폰 캘린더에 알림 언어 이름의 캘린더(피드의 `X-WR-CALNAME`: ko "42 슬롯 리마인더", en·fr·pt "42 Slot Reminder")가 생기고 열어 둔 슬롯 창이 빈 시간으로, 예약된 평가가 일정으로 보인다(**실기기 권장**: 시뮬레이터의 캘린더는 네트워크 구독이 불안정하다). "완료" → 확인 창 → 목록에 행 → 행을 열어 "피드 폐기" → 캘린더가 더는 갱신되지 않는다(캘린더 앱에서 구독 삭제는 손으로). 주간 탭 종 아이콘 → 알림 이력에 서버가 만든 알림이 보이고, 평가 알림 행을 누르면 상세 시트. **계정 삭제는 운영 계정에서 하지 말 것**(가짜 서버 스모크까지만 확인했다).
10. **4b 완료 기준(일정·격자 편집 진입).** 주간 탭의 빈 칸을 0.5초 누르면 인디고 실선 자리 표시와 다이얼로그가 뜬다(블록 위에서는 뜨지 않는다). "일정 추가" → 제목만 넣고 저장 → 그 자리에 테두리 블록이 뜨고(로그에 `agenda loaded weeks=…`), 다가오는 탭에도 행이 생긴다. 같은 일정을 블록이나 다가오는 행으로 열어 "편집" → 종일을 켜고 저장 → 격자 위 종일 띠에 칩으로 옮겨 간다(서버 시간대의 자정으로 보낸다 — 기기 시간대가 다르면 §12-9대로 두 열에 보일 수 있다). 다시 열어 "일정 삭제". 길게 누르기에서 "{시간표}에 수업 추가"를 고르면 그 요일·시각부터 1시간 30분의 칸이 든 수업 편집기가 열리고, 그날 적용 중인 시간표가 없으면 "시간표 만들기"가 대신 뜬다. 격자의 수업 블록 → "편집" → 수업 편집기. 다 보고 나면 넣은 일정·수업·세트를 지운다 — 운영 데이터이므로.

## 서버 없이 화면 보기(스크린샷)

`simctl`에는 탭할 방법이 없어서, Debug 빌드의 실행 인자로 가짜 서버(`-uiTesting`)와 상태를 고른다. 스크린샷은 저장소 밖에 둔다(예: `~/GS-Hackathon/screenshots/`).

```sh
xcrun simctl boot "iPhone SE (3rd generation)" 2>/dev/null    # 375pt 폭
xcrun simctl install booted DerivedData/Build/Products/Debug-iphonesimulator/SlotRemind.app
# 일반 학생 계정(student1)으로 로그인 화면 없이 탭에서 시작한다. 이미 떠 있으면 다시 띄운다.
xcrun simctl launch --terminate-running-process booted com.slotremind.app -uiTesting -uiTestSignedIn
xcrun simctl io booted screenshot ~/GS-Hackathon/screenshots/week.png   # 첫 프레임까지 10초쯤 걸릴 수 있다. 격자는 지금 − 1시간부터 보이고 패턴은 다음 시(8~19시)에 걸리므로 낮에 찍어야 첫 화면에 블록이 있다; 밤에는 임시 XCUITest로 끌어내려 찍는다. 열린 슬롯 창은 지금(15분 올림)부터 남은 부분만 보이므로 지난 요일의 창은 없다
xcrun simctl ui booted appearance dark                                   # 다크(되돌리기: light)
# 언어: -AppleLanguages "(fr)" -AppleLocale fr_FR 를 덧붙인다(ko는 "(ko)" ko_KR).
# 상태: -uiTestScenario paused(일시정지 배너) | timezone(시간대 배너) | offline(아래)
xcrun simctl launch --terminate-running-process booted com.slotremind.app -uiTesting -uiTestSignedIn -uiTestScenario paused
```

- `offline`은 첫 아젠다만 답하고 그 뒤로 연결이 끊긴 서버다: 띄운 뒤 다른 앱에 갔다 오면(`xcrun simctl launch booted com.apple.Preferences`, 이어서 `xcrun simctl launch booted com.slotremind.app`) 상태 줄이 "Offline · last updated …"가 된다.
- 상세 시트는 탭이 필요하므로 스모크 테스트가 남긴 첨부에서 꺼낸다(`detail-evaluation`, `detail-slot-window`): `xcrun xcresulttool export attachments --path TestResults.xcresult --output-path <폴더>` — 파일 이름은 그 폴더의 `manifest.json`에 있다.
- 심사용 로그인(로그인 화면의 "Reviewer login", 아무 코드)은 데모 계정이다: 동기화가 없어 상태 줄이 비고 배너가 뜨지 않는다.
- 설정·피드·알림 이력(5단계)도 가짜 서버가 든다: 설정은 기본값으로 시작해 PUT을 서버 규칙(정렬·중복 제거·빠진 불리언 false, 조용한 시간 시작=끝 400)대로 받고, 피드는 만들 때 한 번 `https://uitest.invalid/v1/feeds/<토큰>.ics`를 주며(20개 상한), 알림 이력은 8종·4상태 45건을 두 페이지로 준다(평가 알림을 누르면 이번 주 평가는 캐시에서, 3주 뒤 평가는 `listEvaluations`로 받아 상세 시트가 뜬다; 슬롯 리마인더는 캐시에 그 슬롯 창이 있을 때만 눌리고 같은 시트를 연다). 계정 삭제는 204와 함께 그 계정의 설정·피드를 초기화한다. 탭이 필요한 화면(설정의 리드 피커, 피드 URL 시트, 이력)의 스크린샷은 임시 XCUITest의 첨부로 찍는다.
- 시간표 탭의 세트 셋(지난 학기·이번 학기·다음 세션)은 가짜 서버가 메모리에 든 것이다(`SampleTimetables`): 만들고 고치고 지운 것은 앱을 다시 켤 때까지 남고, 저장한 수업은 주간 격자에도 바로 보인다. 겹치는 칸은 실제 서버처럼 409다. 일정(Dentist·Study group·Hackathon·Rent due·Laundry·Gym)도 같다(`FakeEventServer`): 격자에서 길게 눌러 넣고 고치고 지운 것이 격자·다가오는 목록에 바로 보이고, 슬롯 창 위에 넣으면 충돌 배지가 생기며, 종일 일정은 계정 시간대의 자정이 아니면 400이다. 수업·일정 편집기처럼 탭이 필요한 화면의 스크린샷은 3b처럼 임시 XCUITest의 첨부로 찍는다.

## 실기기(사용자가 Xcode에서)

`cp Config/Local.xcconfig.example Config/Local.xcconfig` 뒤 Apple ID 개인 팀의 id를 넣으면 무료 계정으로도 설치된다(7일마다 재서명, `docs/app-ios.md` §10). 푸시는 유료 계정이 생기는 6단계부터.

## 상태

- **past-slots(열린 슬롯 창의 지난 부분) — 로컬 완료(2026-10-09, 브랜치 `past-slots`).** 열린 슬롯 창은 이미 시작한 부분을 보여 주지 않는다(인트라와 같다): cut = 지금을 레이아웃 시간대로 15분 올림(`TimeRules.quarterHourCeiling`), 시작 = max(시작, cut), 끝 ≤ cut이면 창 제거, 청크는 남은 수, 끝 ≤ cut인 충돌 제거 — 순수 `SlotWindow.remaining(after:in:)`·`AgendaItem.remaining(_:after:in:)`. 주간은 `WeekLayout(…, now:)`(`TimelineView`의 now, 15분마다만 바뀜), 다가오는은 `UpcomingSections.make` 안에서, 상세 시트·VoiceOver는 잘린 항목을 그대로 받는다(`docs/app-ios.md` §4·§7, `design.md` §5.1; 평가·반복 일정·일정과 피드·서버는 그대로). 가짜 서버의 기준 시를 "지금 시 + 1"(8~19시)로 바꿔 켠 뒤 30분은 어느 창도 잘리지 않게 했고, 스모크의 슬롯 창 탭·`detail-slot-window`는 지난 요일의 창이 사라지므로 다음 주에서 한다(§9). 테스트: `SlotWindowTests`(올림 표·남은 창 표·충돌·Seoul/Kathmandu/Paris DST), `UpcomingSectionsTests`·`WeekLayoutTests`·`SampleAgendaTests` 조정. 검증: `make lint` 통과, `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 430건(앱 422: grid-24h의 411 + `SlotWindowTests` 7·`UpcomingSections` 1·`WeekLayout` 1·`Router` 2, 패키지 7, UI 스모크 1 — 슬롯 창 탭을 다음 주로, 끌어내리기 도우미는 블록이 탭 바를 피해 보이는 띠 안에 올 때까지). 스크린샷 `~/GS-Hackathon/screenshots/5b/week.png` 갱신. `design.md` §10에 "지난 영역 회색 배경(인트라식)" 후보. 알림 이력의 슬롯 리마인더는 `Router.slotWindow(begin:end:)`가 알림의 `[window_begin, window_end)`와 **겹치는** 캐시 창(둘이면 먼저 시작하는 것)을 찾아 남은 부분을 열고, 남은 부분이 없으면 보통 행이다(`NotificationItem.slotWindowEnd` 추가; 시작 일치 매칭은 창 시작이 옮겨지면 못 찾았다).
- **grid-24h(시간 축 00:00–24:00) — 로컬 완료(2026-10-08, 브랜치 `grid-24h`).** 주간 격자의 축을 항상 하루 전체로(`WeekLayout.axisStart`/`axisEnd` static 0·1440; 08:00–22:00 기본 축과 항목에 따른 확장 제거, `docs/app-ios.md` §7·`design.md` §5.6). 첫 스크롤은 이번 주면 지금 − 1시간(0시 미만이면 0시), 다른 주면 08:00(`WeekGridMetrics.firstScrollMinute`·`otherWeekFirstMinute`), "오늘"도 같은 규칙 — "축 밖이면 08:00" 분기는 사라졌다. 가짜 서버의 패턴(기준 시 8~15시)은 그대로여서 밤에는 첫 화면이 저녁이고 패턴이 화면 밖이다: 스모크가 평가 블록이 보일 때까지 격자를 끌어내리는 `scrollGrid`로 "첫 화면" 단정을 대체했다(§9). `SampleAgenda.Variant.extendedAxis`는 뜻이 사라져 `dayEdges`(06:40 수업·23:30 일정)로. 테스트: `WeekLayoutTests`의 축 확장 표를 고정 축 검증으로, `WeekGridMetricsTests`의 기본 축 픽스처를 0–1440으로 바꾸고 첫 스크롤 표 교체, `SampleAgendaTests`, `WeekTextTests`에 0시·24시 끝 라벨(en·ko `12`, fr·24시간 설정 `00` — ICU의 ko는 1–12 체계라 `0`이 아니다). 검증: `make lint` 통과, `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 419건(앱 411, 패키지 7, UI 스모크 1 — 함수 수는 그대로, 표의 케이스만 바뀜). 스크린샷 `~/GS-Hackathon/screenshots/5b/week.png`(패턴 보이게)·`week-top.png`(0시)·`week-bottom.png`(24시).
- **fix-grid-press(격자 길게 누르기·워딩·새로고침) — 로컬 완료(2026-10-08, 브랜치 `fix-grid-press`), 실기기·운영 서버 확인 대기(사용자).** ① 격자 빈 칸 길게 누르기를 SwiftUI `LongPressGesture ∥ DragGesture(0)`에서 `UILongPressGestureRecognizer`를 감싼 `WeekPressLayer`(0.5초·10pt·`cancelsTouchesInView false`, `docs/app-ios.md` §2 예외 ③)로 바꿨다 — SwiftUI 쪽은 `onChanged`의 `value.first`가 손가락이 닿는 순간부터 `true`라 실기기에서 스치기만 해도 열렸고, 4b CI에서 격자 스와이프가 길게 누르기로 잡힌 것도 같은 버그였다; 스모크가 격자 위 `swipeRight()`와 빈 칸 탭에 자리 표시·다이얼로그가 안 뜨는 것을 확인한다. ② 사용자에게 보이는 "수업/class/cours"를 **반복 일정**(en "weekly event", fr "événement hebdomadaire")으로 — String Catalog 키 13개 교체(`Add class to %@` → `Add to %@`, `Conflict with a class or event` → `Conflict with an event`/"일정과 겹침" 등, ko·fr 다시 채움), 코드·API 이름은 그대로(`docs/app-ios.md` §4). ③ 당겨서 새로고침: `requested:true`면 고정 1.5초 대신 `getSyncStatus`를 2초 간격 최대 10번(20초) 읽어 `last_success_at`이 요청 때 값보다 뒤가 되면 아젠다를 읽는다 — paused면 즉시 배너, 상태 읽기 실패면 바로 아젠다(§5.2; 로그 `sync finished (read N)`). ④ `make spec`(서버 e491527: `Evaluation.team` 설명 — 평가자 쪽 예정 평가는 `team.id` 0, §12-11), 위 "실제 로그인 확인" 11의 캘린더 이름. Xcode 27이 다시 쓴 String Catalog 형식(키 순서 `localizedStandardCompare`, 끝 줄바꿈 없음)을 그대로 받아들였다. 검증: `make lint` 통과, `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 419건(앱 411: 5단계의 406 + `AgendaStore` 동기화 기다리기 5, 패키지 7, UI 스모크 1 — 격자 스와이프·빈 칸 탭 검사 추가). 실기기의 길게 누르기(스크롤·탭·0.5초 누르기)와 운영 서버의 당겨서 새로고침 로그는 사용자 몫.
- **5단계(설정·피드·알림 이력) — 로컬 완료(2026-10-07, 브랜치 `step5-settings`), 운영 서버 확인 대기(사용자, 위 "실제 로그인 확인" 11).** `Model`의 `NotificationSettings`·`QuietHours`·`LeadMinutes`(서버 규칙: 리드 1~10080분·10개·중복 제거·내림차순, 조용한 시간 자정 넘김과 시작≠끝)·`NotificationItem`·`Feed`·`FeedLinks`(https→webcal)·`APIFailure.serviceUnavailable`(503), `SettingsStore`(0.5초 묶음 **PUT 전체 객체**, 서버 답을 화면 값으로, 실패·오프라인은 마지막 서버 값으로 되돌리고 그 절 아래 한 줄, 탭을 떠나거나 백그라운드로 가면 flush)·`FeedStore`·`NotificationHistoryStore`(30건씩 `next_offset`)·`Router`(알림의 평가: 캐시 → `listEvaluations` [예정 시각 −1일, +30일), 취소 포함), `LocaleSync` + `SessionStore.syncLocale`(로그인·포그라운드 때 기기 첫 언어 ko/en/fr/pt를 `updateMe(locale:)`, 데모 제외)·`SessionStore.deleteAccount`, 설정 탭 재작성(리마인더 피커 + 직접 입력 / 알림 종류 토글 / 일일 요약·조용한 시간 `QuarterHourPicker` / 알림 언어 / 시간대 두 줄 + 배너와 같은 전환(`TimeZoneSwitch`) / 피드 행 / 계정: 로그아웃·**계정 삭제** 확인 창(데모는 숨김) / 정보), 피드(목록·만들기 시트 → URL 1회 화면: 복사·`webcal` 구독·닫기 확인 / 상세·폐기 / 503 문구), 알림 이력(주간 툴바 `bell`, 날짜 섹션, 8종 아이콘, 상태 문구, 페이지네이션, 행 탭 → 상세 시트), 가짜 서버의 설정·피드·이력·`deleteMe`·`updateMe(locale)`·`listEvaluations`와 종일 일정 충돌 제외(서버 PR `fix-allday-conflicts`를 따라감), `design.md` §6의 Preview(설정 14·피드 15·이력 9), 문자열 ko·fr(새 79개 + 2단계의 미번역 25개), CI 로그에 시뮬레이터 런타임. 검증: `make lint` 통과, `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 414건(앱 406: 4b의 336 + `NotificationSettings` 10·`LocaleSync` 2·Feed 모델 5·Notification 모델 8·`SettingsStore` 9·`FeedStore` 8·`NotificationHistoryStore` 5·`Router` 5·`SessionStore` 계정·언어 7·가짜 서버 10·`SampleEvents` +1, 패키지 7, UI 스모크 1 — 설정 토글 → 피드 만들기 → URL 닫기 → bell → 이력 행 추가). 다듬을 것은 `docs/design.md` §10. 다음은 6단계(푸시; 유료 Apple Developer 계정과 APNs 키가 먼저).
- **4b(일정 편집기·격자 길게 누르기·상세 시트 편집·다가오는 행 탭) — PR #9로 머지(2026-10-07), 운영 서버 확인 대기(사용자, 위 "실제 로그인 확인" 10).** `Model`의 `PersonalEventInput`, `EventStore`(생성·수정(PATCH 전체)·삭제, 쓰기 뒤 `AgendaStore.reloadAfterScheduleChange` — 4a의 `.timetableChanged`를 `.scheduleChanged`로 일반화; 수정의 404는 아젠다를 다시 읽어 격자에서 빠지게, 삭제의 404는 성공), 순수 `EventDraft`(시각 일정은 기기 시간대의 인스턴트, 종일은 첫날·마지막 날을 **서버 시간대**의 자정으로; 전환 때 날짜 보존)·`EventFormErrors`(400 키 7개·404·네트워크 → 자리), `EventEditor`(시스템 `Form`: 제목·장소 / 종일·시작·끝 `DatePicker` / 메모 / 색 — `ColorChoiceGrid` 재사용, 기본 원 `BlockEvent` / 삭제), 격자 빈 칸 길게 누르기(`WeekGridMetrics.slot(at:)`·`GridSlot`·`LongPressMenu`: 자리 표시 블록(실선 2pt Accent + 20% 채움 + `plus`, `design.md` §5.10) + 햅틱 + 거기 붙은 다이얼로그 — 일정 추가 / 그날 적용 중인 시간표마다 수업 추가(첫 칸 = 그 자리부터 1시간 30분) / 없으면 시간표 만들기 → 수업 편집기로 이어감; 제스처는 SwiftUI `LongPressGesture ∥ DragGesture(0)`를 `simultaneousGesture`로 — 스치기만 해도 열려 `fix-grid-press`에서 UIKit 인식기로 바꿨다), 상세 시트의 "편집"(일정·수업, 저장·삭제하면 함께 닫힘), 다가오는 행 전체 탭 → 상세 시트, 가짜 서버의 일정 CRUD(`FakeEventServer`: 주 단위 시드, 서버와 같은 검증, 종일 자정은 계정 시간대)와 수업+일정 충돌 재계산, `design.md` §6의 Preview(`EventPreviews` 11종·주간 자리 표시·편집 버튼), 문자열 ko·fr 12개. 검증: `make lint` 통과, `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 344건(앱 336: 4a의 285 + `EventDraft` 19·`EventFormErrors` 8·`EventStore` 9·`SampleEvents` 9·`WeekLongPress` 4·`WeekGridMetrics` +2, 패키지 7, UI 스모크 1 — 길게 누르기 → 일정 추가 → 격자 → 다가오는 행 → 상세 시트 추가). 서버 쪽 열린 문제였던 바이트 길이 제한은 서버 PR #7로 해결(`docs/app-ios.md` §12-8); 기기≠서버 시간대일 때 종일 일정이 두 열로 보이는 것은 §12-9에 적고 고치지 않았다. 다듬을 것은 `docs/design.md` §10.
- **4a(시간표 탭) — PR #8로 머지(2026-10-07), 운영 서버 확인됨(2026-10-07): 세트·수업이 격자에 블록으로, 겹치는 칸은 409 문구.** `Model`의 `LocalDate`(연·월·일; 기기 시간대와 무관하게 왕복)와 시간표 타입, `APIFailure.overlap(CellTime?)`(409의 칸 값), `TimetableStore`(목록 로드·세트/수업 쓰기, 쓰기 뒤 `AgendaStore.reloadAfterTimetableChange`로 캐시를 버리고 로드된 주 전부 재로드, 404면 목록·아젠다 다시), 시간표 탭의 네 화면(세트 목록을 적용 중·예정·지난으로, 세트 시트, 세트 화면, 수업 편집기 — 두 줄 색 선택, 칸마다 요일 메뉴 + 15분 `UIDatePicker` 둘 + 장소, 스와이프 삭제, 저장 실패 시 첫 오류로 스크롤), 400·409 인라인 오류, 가짜 서버의 시간표 CRUD(서버와 같은 겹침 규칙)와 샘플 세트 셋, `design.md` §6의 Preview, 문자열 ko·fr 53개. 3b의 상태 줄 테스트가 자정~01시에 실패하던 것(달력 날짜로 세는 상대 시각)을 24·48시간으로 고쳤다. 검증: `make lint` 통과, `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 293건(앱 285: `SessionStore` 28·`AgendaStore` 24·`WeekGridMetrics` 21·`SampleAgenda` 18·`TimetableItemDraft` 18·`TimetableStore` 17·`WeekLayout` 16·`SampleTimetables` 15·`TimetableFormErrors` 14·`DesignTokens` 12·`WeekText` 11·`WeekSelection` 10·`TimetableText` 9·`DetailText` 8·`WeekStatus` 8·`LocalDate` 7·Model 변환 7+6·`TimeRules` 6·`APIFailure` 5·`AgendaCache` 5·`UpcomingSections` 5·`AppConfiguration` 4·`TimetableSections` 4·`IntraLinks` 3·`KeychainStore` 2·`LoginLink` 2, 패키지 7, UI 스모크 1 — 시간표 탭 → 수업 추가 → 격자 확인 추가). 서버 쪽 열린 문제: 길이 제한을 바이트로 센다(`docs/app-ios.md` §12-8). 다듬을 것은 `docs/design.md` §10.
- **3b(격자 그리기·상세 시트·상태 줄·배너) — PR #7로 머지(2026-10-06), 운영 서버 확인됨(2026-10-07): 슬롯 창 점선 블록, 당겨서 새로고침의 `requested`.** 디자인 토큰과 colorset(`design.md` §4.1)·`check-design.sh`, 주간 격자(`WeekGrid`·`DayColumn`: 42 항목 겹침과 충돌 배지, 점선 슬롯 창, 종일 띠, 현재 시각 선, 주 이동, 첫 스크롤 위치는 처음 보일 때와 그 주의 첫 로드 뒤 한 번 더), 상세 시트(`ItemDetailSheet`: 직접 그린 요약 + 평가·슬롯 창·수업·일정별 `List`, 인트라 링크는 `IntraLinks`), 상태 줄과 배너(`WeekStatus`·`WeekStatusBar`: "Updated …"/"Updating…"/"Offline · last updated …", 일시정지 배너의 재로그인, 시간대 배너의 `updateMe`와 "Keep", 한 번에 하나), 재로그인(`SessionStore.logInAgainWith42`: 같은 계정이면 토큰만 교체, 다른 계정이면 계정 전환), 시간대 판정(이름과 지금의 오프셋이 둘 다 다를 때만), 다가오는 탭의 Debug 줄 제거와 충돌 심볼 색, `design.md` §6의 Preview(주간 상태 13종·상세 시트 6종, 라이트·다크), 문자열 ko·fr. 검증: `make lint` 통과, `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 200건(앱 192: `SessionStore` 28·`AgendaStore` 23·`WeekGridMetrics` 21·`SampleAgenda` 18·`WeekLayout` 16·`DesignTokens` 12·`WeekText` 11·`WeekSelection` 10·`DetailText` 8·`WeekStatus` 8·Model 변환 7·`TimeRules` 6·`AgendaCache` 5·`UpcomingSections` 5·`AppConfiguration` 4·`APIFailure` 3·`IntraLinks` 3·`KeychainStore` 2·`LoginLink` 2, 패키지 7, UI 스모크 1 — 블록 탭 → 상세 시트 → 닫기 추가). 열린 문제: 재로그인으로 교체된 옛 세션은 서버 만료까지 남는다(`docs/app-ios.md` §12-7). 다듬을 것은 `docs/design.md` §10.
- **3a(아젠다 데이터·`WeekLayout`·다가오는 탭) — 로컬 완료(2026-10-06, 브랜치 `step3a-agenda`), 운영 서버 확인 대기(사용자, 위 "실제 로그인 확인" 2·3).** `Model`의 아젠다 타입(`AgendaItem` enum + 케이스 struct, `Agenda`, `SyncStatus`; 스펙의 nullable만 Optional, 서버가 생략한 키와 명시적 null 둘 다 nil), `TimeRules`(월요일 시작 주 경계, DST), `WeekLayout`(순수: 열·lane·오버레이·자정 분할·축 확장, `docs/app-ios.md` §7), `AgendaCache`(Application Support의 사용자별·주별 JSON), `AgendaStore`(현재 주 −1~+2주를 `getAgenda` 하나로, 캐시 먼저, `requestSync` → `requested`면 1.5초 → `getAgenda`(→ `fix-grid-press`에서 상태 폴링으로), 60초 안 재요청은 `getSyncStatus`, `SyncState`/`TimeZoneMismatch`/`RefreshOutcome`/`isLoading`), 다가오는 탭(시스템 `List`, 날짜 섹션, 평가·슬롯 창·일정만, 14일, 취소 제외, 당겨서 새로고침, 빈 상태 한 줄, Debug 상태 줄), 문자열 ko·fr(새 키와 탭 제목 4개). 주간 탭은 자리 표시 그대로; 격자 그리기·상세 시트·배너는 3b. 검증: `make lint` 통과, `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 88건(앱 82: `SessionStore` 18·`WeekLayout` 16·`AgendaStore` 14·Model 변환 7·`TimeRules` 6·`AgendaCache` 5·`UpcomingSections` 5·`AppConfiguration` 4·`APIFailure` 3·`KeychainStore` 2·`LoginLink` 2, 패키지 5, UI 스모크 1 — 다가오는 행 확인 추가).
- **2단계(세션·로그인) — 로컬 완료(2026-09-18), 운영 서버 실제 로그인 확인 대기(사용자).** `SessionStore` 상태 기계(§5.1: signedOut → authenticating → signedIn; 401·만료·로그아웃), `SessionVault`(Keychain의 세션 토큰·`install_id`, 401 신호), 로그인 화면(앱 이름·한 줄·"Log in with 42"·작은 심사용 로그인, 시스템 컴포넌트만), `WebAuthenticationSession`으로 `/auth/login?platform=ios` → `slotreminder://auth?code=` → `exchangeLoginCode`, 심사용(데모) 로그인 시트, 로그아웃, 설정 탭의 계정 절, 오류 매핑(`APIFailure`·`LoginError`, §5.5), 재시작 때 캐시된 프로필로 바로 복원한 뒤 `getMe` 갱신, 패키지의 관대한 RFC 3339 날짜 디코더(서버가 소수점 초를 붙이기도 안 붙이기도 해서 필요).
- 검증된 것: `make test` 초록 — iPhone 16과 iPhone SE (3rd generation) 둘 다 35건(앱 29: `SessionStore` 전이 18·`AppConfiguration` 4·`APIFailure` 3·`LoginLink` 2·`KeychainStore` 2, 패키지 5, UI 스모크 1: 로그인 화면 → 심사용 로그인(가짜 서버) → 탭 4개 → 로그아웃). `make lint` 통과. `xcodebuild`는 String Catalog를 갱신하지 않아 새 키는 스크립트로 넣었다(Xcode 빌드가 다시 동기화해도 같은 형식).
- 남은 것(사용자): 위 "실제 로그인 확인" 10(4b)과 11(5단계)대로 운영 서버에서 확인 — 2단계~4a는 확인됐다(2026-10-07). 그다음 6단계(푸시). `registerDevice`·`unregisterDevice`는 6단계에서 `install_id`와 함께 붙인다.
- 1단계(골격): PR #1로 `main`에 머지. 첫 빌드 로그의 `error: the following command failed with exit code 0 but produced no further output` 두 줄은 무해하다(재빌드에서 사라짐, 원인 미확인).
