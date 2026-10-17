# CLAUDE.md — slot-reminder-ios 작업 지침

42 평가 슬롯 리마인더의 iOS 앱(SwiftUI, iOS 17+). 서버는 형제 폴더 `../server`(`jihoon42/slot-reminder-server`, 운영 `https://api.slotremind.com/v1`). **처음이면 `docs/app-ios.md`를 먼저 읽는다** — 결정, 화면, 흐름, 구현 순서(§11)가 거기 있다.

## 문서 지도

| 파일 | 역할 |
|---|---|
| `docs/app-ios.md` | 앱 설계의 원천: 결정(§2), 구조(§3), 화면(§4), 흐름(§5), 격자(§7), 다국어(§8), 테스트(§9), 계정·키(§10), **구현 순서(§11)**, 열린 문제(§12) |
| `docs/release.md` | 출시 런북(2026-10-11): App Store Connect 입력값, 리뷰 노트, 제출 체크리스트, 출시 뒤로 미룬 것. 제출은 사용자가 한다 |
| `docs/design.md` | 디자인 규칙 v0.2: 토큰 값(§4), 격자 시각 규칙(§5), 상태별 Preview 목록(§6), 코드로 옮기는 규칙(§8). 3단계 격자 그리기는 이 문서가 진실이고 피그마는 쓰지 않는다 |
| `../server/api/openapi.yaml` | API 계약. `scripts/sync-spec.sh`로 `Packages/APIClient/Sources/APIClient/openapi.yaml`에 복사해 쓴다(복사한 서버 커밋은 `openapi.commit`) |
| `../server/docs/architecture.md` §5 | 로그인·동기화·알림·아젠다 흐름의 서버 쪽 |
| `../server/docs/data-model.md` §4·§6 | 시간 규칙, 알림 종류 |
| `README.md` | 세팅, 명령, 현재 상태 |

코드를 바꾸면 해당 문서 절도 같이 고친다(설계와 코드가 어긋나면 문서를 코드에 맞춘다).

## 작업 규칙 (사용자와 합의된 것)

- 답변은 **한국어**. 설명은 순서대로, 짧게. 명령은 그대로 복사해 실행할 수 있게 코드 블록으로.
- 브랜치·커밋: 작업은 `step<N>-<주제>` 브랜치에서 한다. `make test`가 초록이면 **Claude가 커밋하고 푸시한다**(논리 단위마다 하나). `main`에 직접 푸시하지 않는다. PR을 열고 CI를 보고 머지하는 것은 사용자가 하되, 부탁하면 Claude가 PR을 열거나 머지된 브랜치를 지운다. 커밋 메시지는 영어 한 줄, 명령형(`Add …`, `Fix …`). **`Co-Authored-By`·`Claude-Session` 등 AI 트레일러는 커밋에도 PR 본문에도 넣지 않는다.** AI 사용 공개는 README처럼 과제가 요구하는 자리에만.
- **절대 커밋하지 않는다**: `*.xcodeproj`(XcodeGen이 만든다), `DerivedData/`, `xcuserdata/`, APNs 키(`*.p8`), 프로비저닝 프로파일, 서명 관련 값, 세션 토큰·로그인 코드가 들어간 픽스처. 전부 `.gitignore`에 둔다. 픽스처는 본인 데이터에서 토큰·코드를 지운 것만.
- 토큰·세션·로그인 코드·다른 학생 로그인은 로그·문서·채팅에 절대 남기지 않는다. 사용자에게 출력 붙여넣기를 부탁할 때는 **어느 값을 지우고 보내야 하는지 매번 명시**한다.
- 실기기 서명·실행, Apple Developer 포털, App Store Connect는 사용자가 Xcode·브라우저에서 직접 한다. Claude는 시뮬레이터까지.
- 코드는 엄격하게: 순수 함수(격자 레이아웃, 시간 규칙, 검증)는 Swift Testing 테이블 테스트, 네트워크는 가짜 `ClientTransport`와 픽스처, UI는 스모크 1개. 오류 문구에 토큰이 들어가지 않게.
- 의존성은 Apple의 `swift-openapi-generator`·`swift-openapi-runtime`·`swift-openapi-urlsession` 세 개뿐. 다른 패키지를 넣고 싶으면 먼저 묻는다. 셋은 `Packages/APIClient/Package.swift`에 `exact:`로 고정돼 있다(`Package.resolved`는 커밋하지 않는다; 2026-10-17 1.13.1·1.12.1·1.3.1) — 올리는 것은 그 버전을 바꾸는 커밋이다.

## 명령

```sh
brew install xcodegen                # 한 번
make spec        # ../server/api/openapi.yaml → Packages/APIClient (서버 커밋 기록)
make generate    # xcodegen generate → SlotRemind.xcodeproj
make build       # xcodebuild build, iPhone 16 시뮬레이터
make test        # xcodebuild test  (단위 + UI 스모크)
make lint        # swift format lint(앱·위젯·테스트·패키지) + check-design.sh(SlotRemind와 SlotRemindWidget) + check-isolation.sh
open SlotRemind.xcodeproj            # 실기기·서명은 여기서(사용자)
xcrun simctl list devices available  # 시뮬레이터 목록
xcrun simctl push booted com.slotremind.app scripts/push-samples/eval_reminder.apns   # 푸시 페이로드 시험(11종, 가짜 id)
xcrun simctl launch --terminate-running-process booted com.slotremind.app -uiTesting -uiTestSignedIn   # 가짜 서버로 탭에서 시작(스크린샷용; -uiTestScenario paused|timezone|offline, -uiTestPushPrompt, -uiTestOpenPush <kind>, README)
```

- 시뮬레이터 대상은 `iPhone 16`(일반)과 `iPhone SE (3rd generation)`(375pt 폭 확인용) 둘을 쓴다.
- 운영 서버 주소는 `Info.plist`의 `API_BASE_URL`(xcconfig: Debug·Release). 로컬 서버(`../server`, `make db-up && ./bin/slotreminder serve`)에 붙일 때만 `http://localhost:8080/v1` + Debug 전용 ATS 예외.
- CI(`.github/workflows/ci.yml`)는 PR에서만 돈다(macOS 분 10배). 문서(`*.md`, `docs/`)만 바뀐 PR은 건너뛴다. 푸시 뒤 PR을 열어 Actions를 확인한다.

## 코드 규칙

- 의존 방향: `Features` → `Services`·`Model` → `APIClient`. 뷰는 생성 타입(`Components.Schemas.*`)을 직접 쓰지 않고 `Model` 타입으로 변환해 받는다.
- `@Observable` + `@MainActor` 모델, Swift 6 strict concurrency. 네트워크·파일은 `Services`의 actor/async 함수에서만.
- 세션 토큰·`install_id`는 Keychain(`SessionStore`)에만. `UserDefaults`에 비밀을 넣지 않는다.
- 401은 `AuthMiddleware` 한 곳에서 잡아 `signedOut`으로 보낸다. 화면마다 처리하지 않는다.
- 시각: API는 UTC `Date`, 표시·날짜 묶기는 `TimeZone.current`, 주는 항상 월요일 시작. 포맷은 `FormatStyle`만(손 포맷 금지). 규칙은 `docs/app-ios.md` §5.4.
- 문자열: 영어 문장을 키로 `Text("…", comment:)` / `String(localized:)`, 연결 금지, 복수는 String Catalog. 새 언어는 카탈로그 열 추가 + 서버 `Locale` 짝(§8).
- 설정 저장은 `updateNotificationSettings`에 **전체 객체**를 보낸다(서버는 빠진 불리언을 false로 본다).
- `registerDevice`는 `PushRegistrar`만 부른다(로그인 뒤·포그라운드마다·토큰·권한 변경 때, 같은 보고는 1시간 안 생략; `unregisterDevice`는 로그아웃·계정 삭제 전과 계정 전환 때 옛 토큰으로), `push_env`는 `#if DEBUG ? sandbox : production`. 푸시 탭·이력 행은 순수 `PushRoute` → `Router.resolve` 한 길. 토큰은 로그·문구에 끝 4자만.
- 새 API 사용: `make spec`으로 스펙을 맞추고 → 생성 타입을 `Model`로 변환 → 뷰모델 + 테스트.
- 위젯(`SlotRemindWidget`, `docs/app-ios.md` §4.1): 네트워크·토큰 없이 앱 그룹 `group.com.slotremind.app`의 스냅샷(`WidgetSnapshotStore`)만 읽는다. 스냅샷은 **`AgendaStore`만 쓰고 `reset()`만 지운다**(다른 곳에서 쓰지 않는다). 앱·위젯 양쪽에 컴파일되는 `SlotRemind/Widget/`·`TimeRules`·`DesignTokens`에는 `APIClient` import와 카탈로그 키(`String(localized:)`·`Text("…")`)를 두지 않는다 — 위젯 문구는 `SlotRemindWidget/Localizable.xcstrings`(en·ko·fr, 스크립트로 넣는다). 위젯 뷰도 토큰·텍스트 스타일만(`check-design.sh SlotRemindWidget`). colorset은 `Colors.xcassets`(두 타깃 공유), `Assets.xcassets`에는 AppIcon만. 위젯 탭은 `slotreminder://week?day=` → `AppLink` → `PushCoordinator.open` → 주간 탭 한 길.

## 현재 상태 (자세한 건 README.md)

**1.1 줄(`main`)**: 1.0.0 (1)은 `release/1.0`(태그 `v1.0.0-build1`)에서 심사 중이고 `main`은 1.1 개발 줄이다. **judge-build-check는 브랜치 `judge-build-check`에서 로컬 완료(2026-10-17)**: 심사위원 입장의 새 클론 빌드 확인(README "처음 한 번" — 서버 저장소·환경 변수 없이 `make generate`·`make test`·서명 없는 Release 컴파일이 통과하고, 발견 사항은 거기에; 코드 변경 없음)과 `campus_id` 없는 `/me`의 테스트(서버 `pre-submission` 054ef9f가 데모 계정에서 뺀다; 스펙상 선택 필드라 앱은 그대로, `docs/app-ios.md` §6). PR은 사용자. **1.1 손질은 브랜치 `polish-1.1`에서 로컬 완료(2026-10-17)**: `design.md` §10의 1.1 항목 넷 — 위젯 안심 상태 "All clear"(머리 "No evaluation"과의 이중 부정 해소), 위젯 부제가 한 줄에 안 들어가면 날짜 줄 + 시각 줄(`ViewThatFits`, `WidgetText.day`·`clock`), 홈 기준치 행의 구분선 정렬, 기준치를 다 넘긴 뒤의 "{n} days left this month." — 과 `docs/release.md` §7(1.1.0 App Store "새로운 기능" ko·en, 리뷰 노트 덧붙임 한 줄); 빌드 번호 그대로. PR은 사용자. **소형 위젯(1.1)은 브랜치 `widget-small`에서 로컬 완료(2026-10-17)**: 버전 1.1.0 (2), 위젯 익스텐션 타깃 `SlotRemindWidget`(세 상태 — 다음 평가 / 열린 슬롯 요약 / 로그인 필요 —, 앱 그룹의 스냅샷만 읽음, 탭 → 주간 탭; `docs/app-ios.md` §4.1이 결정과 근거), 공유 조각 `SlotRemind/Widget/`, `AgendaStore`의 스냅샷 쓰기·지우기, `AppLink`, colorset은 `Colors.xcassets`, `make lint`가 위젯 폴더도 검사. 실기기 빌드 전에 Xcode에서 **두 타깃의 App Groups를 켠다**(README "실기기"); 시뮬레이터 홈 화면에 올려 보는 것과 PR은 사용자 몫. **홈 탭(1.1)은 브랜치 `home-tab`에서 로컬 완료(2026-10-16)**: 버전 1.1.0 (1), `make spec`(서버 527211e: `getLogtime`·`listExams`·알림 종류 11종), 첫 탭 "홈"(이번 달 로그타임 — 인정 시간·상한·기준치 진행 — 과 신청한 시험 — 충돌·열린 슬롯 배지, 시험 상세 시트; `docs/app-ios.md` §4 "홈"이 결정과 근거), 순수 `LogtimeSummary`·`ExamSelection`·`HomeText`, `HomeStore`, 알림 이력 11종 + 모르는 종류 행(패키지 `UnknownKindMiddleware`), `PushRoute.exam` → 홈 탭, 가짜 서버의 로그타임·시험, 스모크 단계. `AppDelegate`와 알림 델리게이트 메서드는 다른 브랜치(`fix-notification-main-actor`, worktree `../ios-release`)가 고치는 중이라 손대지 않는다. 1.1 심사용 데모 시드 요구는 §12-15.

`docs/app-ios.md` §11의 1단계(골격)는 PR #1, 2단계(세션·로그인)는 PR #2~#4, 3a(아젠다 데이터·`WeekLayout`·다가오는 탭)는 PR #6, 3b(격자 그리기·상세 시트·상태 줄·배너)는 PR #7, 4a(시간표 탭)는 PR #8, 4b(일정 편집기·격자 길게 누르기·상세 시트 편집·다가오는 행 탭)는 PR #9로 머지됨 — 3b·4a는 **운영 서버 확인됨(2026-10-07)**, 4b의 운영 서버 확인(README "실제 로그인 확인" 10)은 사용자 몫. **5단계(설정·피드·알림 이력)는 브랜치 `step5-settings`에서 로컬 완료(2026-10-07)**: `SettingsStore`(0.5초 묶음 `updateNotificationSettings` PUT 전체 객체, 실패·오프라인은 서버 값으로 되돌림)·`FeedStore`·`NotificationHistoryStore`(`next_offset`)·`Router`(알림의 평가: 캐시 → `listEvaluations` [예정 시각 −1일, +30일) 취소 포함, 6단계 푸시가 재사용)·`LocaleSync`(`SessionStore.syncLocale`, 데모 제외)·`SessionStore.deleteAccount`, 설정 탭 재작성(리드 피커 + 직접 입력, 토글, `QuarterHourPicker`, 알림 언어, 시간대 전환은 배너와 `TimeZoneSwitch` 공용, 계정 삭제 — 데모 계정은 숨김), 피드 세 화면(URL은 만들 때 한 번: 복사·`webcal` 구독·닫기 확인; 503은 "이 서버는 피드를 지원하지 않아요"), 알림 이력(주간 툴바 `bell`, 8종 아이콘은 `design.md` §4.4). `make lint` 통과, `make test`가 iPhone 16·SE에서 초록. PR을 열고 운영 서버에서 설정 왕복·피드 → 아이폰 캘린더 구독을 확인하는 것(README "실제 로그인 확인" 11)은 사용자 몫이고 **계정 삭제는 운영 계정으로 확인하지 않는다**. **6단계(푸시)는 브랜치 `step6-push`에서 로컬 완료(2026-10-09)**: entitlement `aps-environment`(project.yml → 생성 파일, 커밋 안 함), `PushRegistrar`(actor)·`NotificationPermissions`·`AppDelegate`·`PushCoordinator`, 권한 시트(첫 아젠다 뒤 한 번)와 설정의 권한 줄, `PushRoute`·`Router.resolve`(푸시 탭·이력 행·콜드 스타트 한 길), 포그라운드 배너 + 이력·아젠다(`.push`) 새로고침, 재로그인의 옛 세션 폐기(§12-7 해결; `AuthMiddleware`가 401에 토큰을 넘기고 금고는 현재 토큰만 만료 처리), 가짜 서버의 기기 등록·가짜 권한·토큰·`-uiTestPushPrompt`·`-uiTestOpenPush <kind>`, `scripts/push-samples/*.apns`. PR을 열고 **실기기에서 리마인더 도착 → 탭 → 상세**를 확인하는 것(README "실제 로그인 확인" 12)은 사용자 몫. **release-prep(출시 준비)은 브랜치 `release-prep`에서 로컬 완료(2026-10-11)**: 홈 화면 이름 **Telecadeta**(`CFBundleDisplayName`·`CFBundleName`; 번들 id·URL 스킴·제품 이름은 그대로), `MARKETING_VERSION` 1.0.0, 앱 아이콘 1024 한 장(`scripts/make_icon.py`), `PrivacyInfo.xcprivacy`(UserDefaults `CA92.1`만), 설정 정보 절의 개인정보 처리방침·지원 링크(`SupportLinks`), 데모 계정에도 계정 삭제 버튼(서버 `release-prep`의 데모 `deleteMe` 재시드와 **함께 머지**), `docs/release.md`. PR·App Store 제출(release.md §1)은 사용자 몫. 다음은 **7단계(마무리)의 나머지**(문구 검수·Dynamic Type·VoiceOver — 출시 뒤, release.md §5). 화면을 만들 때는 `docs/design.md` §4(토큰)·§8(코드로 옮기는 규칙)을 따르고, 거슬리는 것은 고치지 말고 §10에 적는다. 프롬프트가 `design.md`와 어긋나면(터치 44pt 등) `design.md`가 진실이다 — 계획에서 묻는다. 종일 일정의 자정은 서버 시간대 기준이다(`docs/app-ios.md` §5.4; 기기 시간대와 다를 때의 표시 문제는 §12-9). 서버는 종일 일정을 충돌에서 뺀다(서버 PR `fix-allday-conflicts`; 가짜 서버도 같다). 서버는 길이를 글자(코드 포인트)로 세어 앱의 유니코드 스칼라 검증과 같다(§12-8 해결). 서버는 운영 중이고 실제 42 로그인·동기화가 확인돼 있다. Apple Developer Program 유료 팀(2026-10-07; 팀 id는 추적하지 않는 `Config/Local.xcconfig`)과 운영 서버의 APNs 키(2026-10-09, Topic Specific, Sandbox & Production)가 있다(§10).
