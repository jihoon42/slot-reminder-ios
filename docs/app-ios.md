# SlotRemind iOS — 앱 설계 v0.1

작성일: 2026-09-15 · 서버 API 기준: `slot-reminder-server` `api/openapi.yaml` 0.1.0(35개 operation) · 서버 설계는 `../server/docs/architecture.md`, 데이터 규칙은 `../server/docs/data-model.md`. 이 문서는 iOS 앱 저장소(`jihoon42/slot-reminder-ios`)의 설계 원천이고, 코드가 설계와 어긋나면 이 문서를 코드에 맞춘다. 작업 규칙은 `CLAUDE.md`.

## 1. 목표와 범위

42 인트라의 평가·슬롯을 개인 시간표 옆에 놓고 리마인더를 받는 앱. 서버(`https://api.slotremind.com/v1`)가 42를 미러링·알림 계획을 끝내 두므로, 앱은 **보여 주고, 시간표를 편집하고, 푸시를 받는** 얇은 클라이언트다. 42 쪽 쓰기(슬롯 열기·닫기)는 하지 않는다(서버 결정 §12).

| 버전 | 들어가는 것 | 안 들어가는 것 |
|---|---|---|
| **v1** | 42 로그인, 주간 격자(수업+평가+슬롯 창+일정), 다가오는 목록, 평가·슬롯 창 상세(충돌 표시), 시간표 세트·수업 편집, 개인 일정 편집, 알림 설정, 알림 이력, ICS 피드 URL, 푸시 수신·딥링크, 계정 삭제, 데모 로그인(심사용), 언어 en·ko·fr | 위젯, 라이브 액티비티, universal link, 42 쓰기, 오프라인 편집 |
| v1.1 | WidgetKit 위젯(다음 평가·오늘), universal link(`APP_RETURN_URL`), pt 및 캠퍼스 언어 추가, 3일 보기 | |
| 나중 | Android(Kotlin), 시간표 스크린샷 AI 입력, 42 쓰기 | |

첫 실기기는 iPhone 12 mini(5.4", 375×812pt) — **가장 좁은 화면을 기준으로 설계**한다. 그 위에서 읽히면 큰 화면은 저절로 된다.

## 2. 결정

| 항목 | 결정 | 이유 |
|---|---|---|
| 최소 iOS | **17.0** | `@Observable`, `NavigationStack`, String Catalog, `ASWebAuthenticationSession` 커스텀 스킴 콜백이 전부 안정. 12 mini도 지원 |
| 언어·동시성 | Swift 6 언어 모드, strict concurrency complete | 작을 때 켜 두는 게 싸다. 생성 클라이언트는 `Sendable` |
| UI | SwiftUI 전용, UIKit은 `UIApplicationDelegateAdaptor`(APNs 토큰)와 공유 시트 정도. 예외 하나: 수업 편집기의 시간은 15분 단위인데 SwiftUI `DatePicker`에는 분 간격이 없어 `UIDatePicker(.time, .compact, minuteInterval 15)`를 그대로 감싼 `UIViewRepresentable` 하나(`QuarterHourPicker`)를 둔다 | 화면 수가 적고 격자도 SwiftUI `Canvas`/`GeometryReader`로 충분 |
| 상태 | `@Observable` 모델 + 환경 주입. 화면마다 얇은 뷰모델, 순수 계산은 구조체 함수 | 테스트는 뷰모델·순수 함수만 돌린다 |
| API 클라이언트 | Apple **swift-openapi-generator** + `swift-openapi-urlsession`. 로컬 패키지 `Packages/APIClient`에서 SwiftPM 빌드 플러그인으로 생성 | 스펙 한 벌에서 서버·앱이 같이 나온다(서버 §12). 생성물은 커밋하지 않고 빌드 때 만든다 |
| 스펙 동기화 | `scripts/sync-spec.sh`가 `../server/api/openapi.yaml`을 `Packages/APIClient/Sources/APIClient/openapi.yaml`로 복사하고 서버 커밋 해시를 `openapi.commit`에 적는다 | 폴더가 `GS-Hackathon/server`·`GS-Hackathon/ios` 형제라 상대 경로가 고정 |
| 프로젝트 파일 | **XcodeGen** `project.yml` → `make generate`. `*.xcodeproj`는 커밋하지 않는다 | Claude Code가 `xcodebuild`로 빌드·테스트까지 돌릴 수 있고, 프로젝트 파일 diff 소음이 없다 |
| 의존성 | Apple의 swift-openapi 3종 외 **서드파티 없음** | 서버와 같은 원칙. Keychain·URLSession·UserNotifications는 시스템 API로 |
| 로그인 | `ASWebAuthenticationSession(url: /auth/login?platform=ios, callbackURLScheme: "slotreminder")` → `slotreminder://auth?code=` → `exchangeLoginCode` | 서버가 그 흐름으로 만들어져 있다(서버 §5.1). universal link는 v1.1(Associated Domains는 유료 계정) |
| 세션 저장 | `session_token`·`install_id`는 Keychain(`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) | 재설치 후에도 같은 `install_id`를 쓰면 서버의 기기 upsert 규칙(§5.4)과 맞는다 |
| 로컬 저장 | SwiftData·CoreData 없음. 마지막 아젠다 JSON을 Application Support에 캐시 | 서버가 진실이고 아젠다는 호출 하나. 위젯이 생기면 App Group 컨테이너로 옮긴다(경로 한 줄) |
| 시간대 | API는 UTC. 표시는 **기기 현재 시간대**. 기기 시간대와 `user.timezone`이 이름도 다르고 지금 시각의 UTC 오프셋도 다르면(서울–도쿄는 아니고, 피닉스–덴버는 덴버가 서머타임인 동안만) 배너로 알리고 한 번에 서버 값을 바꾼다(`updateMe`) | 서버는 `user.timezone`으로 시간표를 펼치고 알림 시각을 정한다(data-model §4) — 둘이 다르면 격자와 알림이 어긋난다 |
| 주 시작 | 항상 **월요일**(ISO) | 시간표 칸이 `weekday 1=월`이고 42 평가 리듬도 주 단위. 로케일 첫 요일을 따르지 않는다 |
| 다국어 | String Catalog, 개발 언어 **en**, v1 출하 en·ko·fr | §8 |
| 테스트 | Swift Testing + 가짜 `ClientTransport` + 실서버 응답 픽스처, XCUITest는 스모크 1개 | §9 |
| 앱 이름·번들 | 표시 이름 `SlotRemind`, 번들 id `com.slotremind.app`, URL 스킴 `slotreminder` | 도메인과 같은 브랜드. "42"는 이름·아이콘에 넣지 않는다(상표) |

## 3. 저장소와 구조

```
ios/
  CLAUDE.md                     작업 규칙
  README.md                     세팅·명령
  docs/app-ios.md               이 문서
  project.yml                   XcodeGen
  Makefile                      generate / build / test / spec / lint
  Config/                       Debug.xcconfig·Release.xcconfig(API_BASE_URL), Local.xcconfig(서명 팀, 커밋하지 않음)
  .swift-format                 swift-format 스타일(make lint / make format)
  SlotRemind/
    App/                        SlotRemindApp, AppDependencies(조립: `Stores` = SessionStore + AgendaStore + TimetableStore + EventStore + BannerDismissals, 운영 서비스 또는 -uiTesting 대역과 그 옵션 §9), RootView(로그인 게이트 + 포그라운드·로그인·로그아웃·계정 전환 때 아젠다 로드/리셋과 시간표 목록 비우기, 사용자가 바뀌면 탭을 처음 상태로), MainTabView, AppDelegate(APNs), Router
    Features/
      Auth/                     LoginView, DemoLoginView(심사용 코드 시트) — 흐름은 SessionStore가 가진다
      Week/                     WeekView(주 이동·툴바·배너 동작·길게 누르기 뒤의 편집기 열기 + 값만 받는 WeekContent), WeekStatus(순수: 상태 줄·배너 판정과 문구), WeekStatusBar(상태 줄·배너 그리기), WeekGrid(머리글·종일 띠·시간 축·현재 시각 선·빈 칸 길게 누르기 층과 자리 표시 + 다이얼로그), DayColumn(블록 그리기, LongPressPlaceholder), WeekLayout(순수: 어디에 무엇이), WeekGridMetrics(순수: 치수와 배치 계산, 누른 점 → 칸), WeekLongPress(순수: GridSlot·LongPressMenu — 누른 칸의 시각·수업 칸, 그날 적용 중인 시간표), WeekText(순수: 제목·축·블록 글자·VoiceOver 문구), WeekSelection(순수: 보고 있는 주·스와이프 판정·첫 스크롤을 적용하는 때), WeekPreviews(Debug, design.md §6의 상태: 격자·상태 줄·배너·자리 표시)
      Upcoming/                 UpcomingView(행 전체가 버튼 → ItemDetailSheet, + UpcomingRow·UpcomingDayHeader), UpcomingSections(순수 선택: 14일·종류·취소 필터와 날짜 묶기)
      Detail/                   ItemDetailSheet(격자의 블록·종일 칩과 다가오는 행이 여는 시트: 직접 그린 요약 + 종류별 `List`, 수업·일정이면 "편집"으로 편집기를 위에 띄움), EvaluationDetailView, SlotWindowDetailView, DetailText(순수: 시각 범위·길이·청크 수·상태 문구), DetailPreviews(Debug, design.md §6의 상태)
      Timetable/                TimetableListView(탭: 세트 목록을 적용 중·예정·지난으로 + 값만 받는 TimetableListContent), TimetableSetView(세트 화면: 수업 목록 + TimetableSetContent·TimetableItemRow), TimetableSetEditor(세트 시트: 이름·첫날·마지막 날·삭제 + TimetableSetForm), TimetableItemEditor(수업 시트: 저장·취소·삭제 + TimetableItemForm·ColorChoiceGrid — 일정 편집기와 공유, `firstCell:`로 길게 누른 칸을 받음), CellEditor(칸 두 행: 요일 메뉴·시작–끝 / 장소·오류), QuarterHourPicker(UIKit 15분 피커), 순수: TimetableSections(섹션 판정·수업 정렬), TimetableText(기간·칸·요일·색 이름 문구), TimetableItemDraft(폼 상태·검증·입력 변환·QuarterHour)·TimetableSetDraft, ColorChoice(색 선택 값: 기본/팔레트/그 밖의 hex — 수업·일정 공용), TimetableFormErrors(`FormIssue` 공용 문구 + 400·409 → 폼 위치, 편집 뒤 남는 오류), TimetablePreviews(Debug, design.md §6)
      Events/                   EventEditor(일정 시트: 저장·취소·삭제 + EventForm·ColorChoiceGrid), 순수: EventDraft(폼 상태·시각↔종일 전환·검증·입력 변환), EventFormErrors(400·404 → 폼 위치, 편집 뒤 남는 오류), EventPreviews(Debug, design.md §6)
      Settings/                 SettingsView, LeadsPicker, QuietHoursPicker, FeedsView
      Notifications/            NotificationHistoryView
    Services/                   AppConfiguration(Info.plist의 API_BASE_URL·버전), SecretStore(KeychainStore·InMemorySecretStore), SessionVault(토큰·install_id, 401 신호), SessionStore(상태 기계), UserProfileCache(UserDefaults의 프로필), AgendaStore(주별 아젠다·동기화 요청·상태, §6), AgendaCache(Application Support의 주별 JSON, actor), TimetableStore(세트 목록과 쓰기, 쓰기 뒤 아젠다 재로드, §6), EventStore(일정 쓰기만, 쓰기 뒤 아젠다 재로드, §6), BannerDismissals(시간대 배너에서 "Keep"을 누른 (기기, 서버) 쌍, 프로세스 수명), UITestTransport(-uiTesting 가짜 서버와 `UITestOptions`: 계정 둘과 시나리오, 시간표·일정 CRUD는 메모리), SampleAgenda(Debug: 가짜 서버·Preview·테스트가 같이 쓰는 샘플 주, §9), SampleTimetables(Debug: 샘플 세트 셋과 칸 펼치기, `FakeTimetableServer`의 서버 규칙), FakeEventServer(Debug: 계정별 일정 메모리와 서버 규칙 — 종일 자정은 계정 시간대), PushRegistrar, LocaleSync
    Model/                      User·ServerLocale, SessionState, APIFailure(§5.5), LoginError, LoginLink(로그인 URL·콜백 파싱), AgendaItem(ClassOccurrence·PersonalEvent·Evaluation·SlotWindow·ConflictRef), AgendaItemText(항목의 이름·심볼·역할 문구: 격자·목록·시트가 같이 쓴다), IntraLinks(순수: 인트라 프로젝트·슬롯 페이지 URL, 슬러그는 경로 조각 하나로 인코딩), Agenda·SyncStatus, AgendaState(SyncState·TimeZoneMismatch·RefreshOutcome), TimeRules(주 경계·현지 분), LocalDate(연·월·일, 스펙의 `date`), Timetable·TimetableItem·TimetableCell·CellTime과 입력 타입(TimetableInput·TimetableItemInput·TimetableCellInput), PersonalEventInput(일정 입력: `all_day` 명시, 빈 텍스트·색은 nil)
    Resources/                  Localizable.xcstrings, Assets.xcassets(design.md §4.1의 colorset), DesignTokens(`enum Token`: 색 이름과 hex 해석은 여기에만)
  SlotRemindTests/              Swift Testing
  SlotRemindUITests/            스모크 1개
  Packages/APIClient/
    Package.swift               swift-openapi-generator 플러그인, urlsession 트랜스포트
    Sources/APIClient/
      openapi.yaml              서버 스펙 사본(sync-spec.sh)
      openapi.commit            복사한 서버 커밋
      openapi-generator-config.yaml   generate: [types, client]
      AuthMiddleware.swift      Bearer 헤더, 401 → SessionExpired; 스펙의 `security: []` operation에는 토큰을 붙이지 않는다
      DateTranscoder.swift      RFC 3339를 소수점 초 유무와 관계없이 디코드(서버 Go의 time.Time 출력)
      APIClient.swift           baseURL·미들웨어·트랜스코더를 묶은 팩토리
  scripts/sync-spec.sh
  scripts/check-design.sh       design.md §8.2의 금지 패턴 검사(make lint)
  .github/workflows/ci.yml
```

의존 방향: `Features` → `Services`·`Model` → `APIClient`. 뷰는 생성 타입(`Components.Schemas.*`)을 직접 들고 있지 않고 `Model`의 타입으로 변환해 받는다(스펙이 바뀌어도 화면 코드가 흔들리지 않게).

## 4. 화면과 흐름

탭 4개: **주간 · 다가오는 · 시간표 · 설정**. 알림 이력은 주간 탭 툴바의 종 아이콘으로 들어가는데, **종 아이콘은 알림 이력 화면과 함께 5단계에서 넣는다**(3b의 툴바에는 없다). 모든 화면은 375pt 폭에서 먼저 그린다.

| 화면 | 내용 | API |
|---|---|---|
| 로그인 | 앱 설명 한 줄, "42로 로그인" 버튼, 하단에 작은 "심사용 로그인"(코드 입력 시트). 오류 `access_denied`(거부)·`intra_denied`·`intra_unavailable`·`internal`은 문구로 매핑 | `startLogin`(브라우저), `exchangeLoginCode`, `demoLogin` |
| 주간 | 월~일 7열 × 시간 행 격자(§7). 툴바: 제목 = 그 주의 범위(월~일, `Date.IntervalFormatStyle`; 올해가 아니면 연도 포함) · 이전/다음 주 화살표 · "오늘". 주 이동은 화살표와 좌우 스와이프 둘 다. "오늘"은 늘 보이고, 다른 주에서는 이번 주로 돌아가며 이번 주에서는 현재 시각 − 1시간으로 스크롤한다(축 밖이면 08:00). 그 아래 상태 줄과 배너(아래 "상태 줄·배너" 행). 블록·종일 칩 탭 → 상세 시트. 격자도 당겨서 새로고침(§5.2). 이번 주에 아무것도 없으면 격자 위에 안심 문구 한 줄, 처음 읽는 중이면 진행 표시. **빈 칸 길게 누르기(4b)**: 누른 점을 `WeekGridMetrics.slot(at:)`이 요일·분(15분 내림)으로 바꾸고(`GridSlot`), 그 자리에 1시간짜리 자리 표시 블록(`design.md` §5.10)과 햅틱 하나(`sensoryFeedback(.impact)`), 블록에 붙은 `confirmationDialog`(제목 = 그 자리의 날짜·시각): "일정 추가" → 일정 편집기(그 시각부터 1시간) / 그날 적용 중인 시간표마다 "{이름}에 수업 추가" → 4a 수업 편집기(첫 칸 = 그 요일·시각부터 1시간 30분, 자정에서 자름) / 적용 중인 시간표가 없으면 "시간표 만들기" → 세트 시트 → 만들어지면 그 세트의 수업 편집기로 이어감. 판정은 순수 `LongPressMenu.timetables(applyingOn:in:)`(그날이 기간 안인 세트, 목록 순). 시간표 목록은 주간 탭이 뜰 때 `.idle`이면 한 번 읽어 두고, 누른 순간에도 `.loaded`가 아니면 읽은 뒤 다이얼로그를 띄운다. 제스처는 SwiftUI만: 블록 버튼 아래에 깔린 투명 층에 `LongPressGesture ∥ DragGesture(minimumDistance: 0)`를 `simultaneousGesture`로 붙여 드래그가 터치 위치를, 롱프레스가 때를 준다 — 스크롤은 그대로 되고(손가락이 움직이면 롱프레스는 실패), 블록 위를 누르면 블록 버튼이 터치를 가져가 아무 일도 없다. 자리 표시는 다이얼로그가 닫히면 사라진다 | `getAgenda(from,to)` — 현재 주 −1주 ~ +2주(4주 = 28일 ≤ 62일)를 호출 하나로 미리 받는다(다가오는 14일을 늘 채우기 위해 +2주). 그 4주 밖의 주로 가면 `AgendaStore.load(weekStarts:user:trigger: .navigation)`으로 그 주만 받는다 — 캐시 먼저, `getAgenda` 하나, 동기화 호출(`requestSync`·`getSyncStatus`)은 하지 않는다 |
| 상태 줄·배너(주간) | 툴바와 격자 사이. **상태 줄**은 늘 한 줄 높이를 차지한다: "Updated {상대 시각}"(`last_sync_at`; 1분 안은 "just now") / 읽는 중 "Updating…" / 서버에 닿지 않으면 "Offline · last updated {상대 시각}" / `last_sync_at`이 없으면(데모) 빈 줄. **배너**는 한 번에 하나(일시정지 > 시간대, 375pt에서 격자가 너무 줄지 않게)이고 데모 계정에는 띄우지 않는다. 일시정지 배너 = "Your 42 login expired. Sign in again to keep syncing." + "Sign in" → 재로그인(§5.1). 시간대 배너 = "This device is in {기기}, but your timetable and notifications use {서버}."(IANA 이름 그대로) + "Switch time zone"(확인 창 "Switch to {기기}?" → `updateMe(timezone)` → 성공하면 그 사용자의 캐시를 지우고 로드된 주 전부를 서버에서 다시 받는다; `updateMe`가 실패하면 아무것도 바꾸지 않는다) / "Keep"(그 (기기, 서버) 쌍을 프로세스가 사는 동안 숨긴다 — 로그아웃 뒤에도, `BannerDismissals`). 재로그인·시간대 변경의 실패는 배너 안 한 줄(취소는 표시 없음). 판정과 문구는 `WeekStatus`(순수), 그리기는 `WeekStatusBar`. 다가오는 탭에는 없다 | `updateMe`, `startLogin`(브라우저), `exchangeLoginCode`, `getSyncStatus` |
| 다가오는 | 오늘부터 14일의 **평가·슬롯 창·일정**(수업은 격자에만)을 날짜별 섹션으로. 끝난 항목과 취소된 평가(`status == cancelled`)는 빼고, 시작했지만 안 끝난 항목은 "오늘" 섹션에. 행 = 종류 아이콘(`design.md` §4.4) + 제목(`body`: 프로젝트명·"열린 슬롯"·일정 제목) + 부제(`subheadline`: 시각 범위 · 역할/길이/장소 · 남은 시간, 전부 `FormatStyle`) + 충돌 배지. **행 전체가 버튼**(4b): 탭 → 격자와 같은 상세 시트(일정은 편집까지). 빈 상태는 안심 문구 한 줄. 당겨서 새로고침 = §5.2 | 같은 아젠다 캐시(`AgendaStore.allItems` → `UpcomingSections.make`) |
| 상세 시트 | 격자의 블록·종일 칩이나 다가오는 행을 누르면 뜬다(`ItemDetailSheet`, 중간·전체 높이, "Done"으로 닫는다). 위는 직접 그린 요약 — 종류 아이콘·제목(`title2`)·시각 범위(`headline`)·길이·역할(전체 단어)·충돌 수 — 아래는 종류별 시스템 `List`. 수업·일정은 장소·메모를 보여 주고 툴바 왼쪽("Done"의 반대편)에 **"편집"**(4b): 일정 → 일정 편집기, 수업 → `TimetableStore.set(id: occurrence.timetableID)`에서 세트·수업을 찾아 수업 편집기(없으면 `load()` 뒤 다시 찾고, 그래도 없으면 "이미 지워졌어요"/읽기 실패 문구를 알림으로). 편집기가 저장·삭제하면(`onFinished`) 편집기와 시트를 함께 닫는다. 평가·슬롯 창은 읽기 전용 | 아젠다 항목 |
| 평가 상세 | 요약(프로젝트명, 역할 평가자/피평가자, 시각(현지)·길이) 아래에 팀 이름, 상대 로그인(내가 평가자면 팀원 로그인들, 피평가자면 평가자 로그인 — `corrector_login`이 null이면 "비공개"), 상태, 충돌 목록(수업·일정), "인트라 프로젝트 열기"(`https://projects.intra.42.fr/projects/<slug>`, `IntraLinks`). 로그인은 42가 이 사용자에게 준 값을 이 화면에 보여 주는 데만 쓴다: 로그(`os.Logger`)·오류 문구에 넣지 않고 따로 모으지 않는다 | 아젠다 항목 |
| 슬롯 창 상세 | 요약(시각·길이) 아래에 청크 수 × 15분, 충돌 목록, "인트라 슬롯 페이지 열기"(`https://profile.intra.42.fr/slots`) — 읽기 전용임을 한 줄로 | 아젠다 항목 |
| 시간표(4a) | **세트 목록**(`TimetableListView`): 섹션 "적용 중"(오늘 포함)/"예정"/"지난"(빈 섹션 숨김, 판정은 기기의 오늘 날짜, `TimetableSections`), 행 = 이름 + 기간(`Date.IntervalFormatStyle`, 연도 포함). 탭에 들어올 때와 당겨서 새로고침 때 `listTimetables`(디스크 캐시 없음). 첫 로드 중 진행 표시, 첫 로드 실패는 `ContentUnavailableView` + "다시 시도", 비어 있으면 한 줄 + "시간표 만들기", 목록이 있는데 새로고침이 실패하면 목록 위에 한 줄. 툴바 "+" → **세트 시트**(`TimetableSetEditor`: 이름 1–100자, 첫날·마지막 날 `DatePicker`(마지막 날 ≥ 첫날, 첫날을 넘기면 마지막 날이 따라온다), 새 세트 기본 기간 = 오늘 ~ 4개월 뒤) → 만들면 바로 그 세트 화면으로. **세트 화면**(`TimetableSetView`): 섹션 머리글 = 기간, 행 = 색 점 + 제목 + 칸 요약("Mon, 9:00 – 10:30 AM · Fri, …", 로케일 포맷 그대로) + 장소(하나면 그것, 칸마다 다르면 목록), 첫 칸 순. 툴바 `info.circle`(세트 시트: 이름·기간·"시간표 삭제" — 확인 창에 "수업 N개도 함께 지워집니다") · "+"(수업 추가). 당겨서 새로고침. **수업 편집기**(`TimetableItemEditor`, 만들기·고치기 둘 다 시트): 제목(1–200자)·메모(여러 줄, 2000자), 색(두 줄: 기본 + 팔레트 4 / 팔레트 4, 원 28pt·탭 44pt, 선택은 체크, VoiceOver는 색 이름; 새 수업 = 이 세트에서 안 쓴 팔레트 색 중 첫 번째; 팔레트 밖 hex는 바꾸지 않으면 그대로), 칸 1~14개(칸 = 폼의 두 행: [요일 메뉴(월요일부터, `Calendar`의 요일 이름; 닫힌 상태는 약자) | 시작 – 끝(15분, 끝 00:00 = 24:00)] + 장소; 어느 행이든 스와이프로 삭제, 하나 남으면 불가; "시간 추가" = 마지막 칸을 다음 요일로, 14개면 비활성; VoiceOver는 칸 행을 "월요일 9:00–10:30"으로 읽는다), 고치기면 맨 아래 "수업 삭제"(확인 창). 저장 = 전체 객체(`POST`/`PUT`), 장소는 모든 칸이 같으면 `item.location`으로 올리고 다르면 칸에; 불러올 때 칸 장소 = `cell.location ?? item.location`. 저장 중 진행 표시, 실패해도 폼 유지, 바뀐 게 있으면 취소에 "변경 사항 버리기" 확인 + `interactiveDismissDisabled`. 글자 수는 유니코드 스칼라로 세고 앞뒤 공백은 서버처럼 자른다. **오류**(§5.5, `TimetableFormErrors`): 409는 (요일, 시작, 끝)이 같은 칸 아래(없으면 맨 위), 400은 키의 필드 아래(모르는 키는 맨 위), 404는 "이미 지워졌어요" + 목록 새로고침, 네트워크·5xx는 맨 위 한 줄; 저장이 실패하면 폼이 첫 오류로 스크롤하고, 그 필드를 고치면 그 문구가 사라진다. 겹침은 클라이언트에서 계산하지 않는다(서버 EXCLUDE가 진실) | `listTimetables`, `createTimetable`, `updateTimetable`(PATCH지만 전체 교체), `deleteTimetable`, `createTimetableItem`, `replaceTimetableItem`, `deleteTimetableItem` |
| 일정 편집(4b) | `EventEditor`, 만들기·고치기 둘 다 시트, 규칙은 수업 편집기와 같다(취소/저장, 바뀐 게 있으면 "변경 사항 버리기" 확인 + `interactiveDismissDisabled`, 저장 중 진행 표시, 실패해도 폼 유지, 저장 실패 시 첫 오류로 스크롤). 섹션: 제목(1–200자)·장소(200자) / 종일 토글·시작·끝(시스템 `DatePicker`; 종일이면 날짜만, 아니면 날짜+시각(분 단위 자유); 시작을 옮기면 끝이 길이를 지키며 따라오고 끝은 시작+1분 이상만 고를 수 있다; 종일의 마지막 날 ≥ 첫날, 첫날을 넘기면 따라온다) / 메모(2000자) / 색(`ColorChoiceGrid` 재사용, 기본 원 = `BlockEvent`, 새 일정 = 기본) / 고치기면 "일정 삭제"(확인 창). 초안은 순수 `EventDraft`: 시각 일정은 기기 시간대의 두 인스턴트(끝 > 시작, 자정 넘김 허용, 초는 버림), 종일 일정은 첫날·마지막 날(`LocalDate`, 포함)이고 **서버 시간대(`User.timeZoneIdentifier`)의 [첫날 00:00, 마지막 날+1 00:00)**으로 보낸다(§5.4; 기기가 모르는 시간대면 기기 시간대). 시각↔종일 전환은 날짜를 보존한다: 켜면 시작일과 끝 직전 순간의 날짜(자정에 끝나면 전날), 끄면 그 날짜들에 이전 시각을 얹고 끝 ≤ 시작이면 시작+1시간; 기존 종일 일정을 시각으로 바꾸면 첫날 09:00 ~ 마지막 날 10:00. 길이는 유니코드 스칼라, 앞뒤 공백은 자르고 빈 장소·메모·색은 nil. 저장은 항상 전체 객체(`POST`/`PATCH`, `all_day` 명시). **오류**(`EventFormErrors`, §5.5): 400 키 `title`·`location`·`memo`·`color`는 그 필드 아래, `starts_at`·`ends_at`·`all_day`는 시각 섹션 아래(여러 개면 전부), 모르는 키는 맨 위 한 줄; 404는 "이미 지워졌어요"(아젠다는 다시 읽어 격자에서 빠진다); 네트워크·5xx는 맨 위. 그 필드를 고치면(시각·종일은 어느 것이든) 문구가 사라진다 | `createEvent`, `updateEvent`(PATCH지만 전체 교체: 빠진 `all_day`는 false, 빠진 텍스트·색은 null), `deleteEvent` |
| 설정 | 평가 리마인더 리드(다중 선택: 1일·2시간·1시간·30분·15분 + 직접 입력), 슬롯 리드, 토글 3개(생성·취소·충돌), 일일 요약 시각, 조용한 시간, 알림 언어(§8), 시간대(기기 vs 서버), 피드, 계정(로그인 정보·로그아웃·**계정 삭제**), 정보(버전) | `getNotificationSettings`, `updateNotificationSettings`(**PUT 전체 객체**), `updateMe`, `logout`, `deleteMe` |
| 피드 | 목록, 만들기(포함 항목 4개 토글) → URL은 **한 번만** 보여 준다: "복사", "캘린더에 구독"(`https`→`webcal` 스킴으로 열면 iOS가 구독을 묻는다), 폐기 | `listFeeds`, `createFeed`, `revokeFeed` |
| 알림 이력 | 종류 아이콘·제목·본문·예정 시각·상태, `next_offset` 페이지네이션, 탭 → 딥링크 | `listNotifications` |

딥링크(`Router`): 푸시 `data.evaluation_id` → 평가 상세, `slotreminder://auth?code=…` → 로그인 완료. 평가 상세는 캐시에서 찾고, 없으면 `listEvaluations(from: begin-1일, to: begin+1일)`로 받는다(§12-1).

## 5. 핵심 흐름

### 5.1 세션 상태 기계(`SessionStore`)

```
signedOut ──(로그인 시작)──▶ authenticating ──(exchange 200)──▶ signedIn(user)
   ▲                             │ 실패/취소                        │ 401, expires_at 경과, logout, deleteMe
   └─────────────────────────────┴───────────────────────────────────┘
```

- `signedIn`에 들어갈 때: Keychain에 토큰 저장 → `getMe` → `registerDevice`(6단계에서 붙인다) → `LocaleSync`(§8) → 아젠다 로드.
- 401은 `AuthMiddleware`가 한 곳에서 잡아 `signedOut(reason: expired)`로 보낸다. 화면마다 401을 다루지 않는다. 구현: 미들웨어의 401 핸들러가 `SessionVault`(actor, Keychain의 토큰·`install_id` 보관)의 `markExpired`를 부르고, 스토어는 금고의 `expirations` 스트림을 듣는다 — 스토어와 클라이언트가 생성 시점에 서로를 참조하지 않는다.
- 앱 시작: Keychain에 만료 전 토큰이 있으면 `UserProfileCache`(UserDefaults, 비밀 아님)의 프로필로 바로 `signedIn`을 그리고 `getMe`로 갱신한다. 프로필 캐시가 없으면(재설치) `authenticating`으로 `getMe`를 기다리고, 실패하면 로그인 화면으로. `expires_at`이 지났으면 지우고 `signedOut(expired)`. 포그라운드마다 같은 `refresh()`.
- 브라우저: `logInWith42`가 `/auth/login?platform=ios`를 `WebAuthenticationSession`으로 열고 `slotreminder://auth?code=`를 받아 `exchangeLoginCode`. 사용자가 브라우저를 닫으면 `signedOut(nil)`(문구 없음), `?error=`면 `LoginError`로 매핑. 같은 링크가 `onOpenURL`로 와도 같은 경로.
- 로그아웃: `logout`은 최선 노력(401·오프라인이어도) → Keychain·프로필 캐시 삭제 → `signedOut(nil)`.
- `getSyncStatus.paused_reason == token_invalid`(또는 `requestSync` 409 `sync_paused`)면 주간 화면에 일시정지 배너(§4). "Sign in" = **재로그인**(`SessionStore.logInAgainWith42`): 로그인된 채로 42 왕복을 다시 한다. 같은 계정이 돌아오면 토큰만 교체하고(탭·캐시 유지) `AgendaStore.refresh(trigger: .relogin)`으로 `getSyncStatus`와 `getAgenda`를 읽는다 — `requestSync`는 부르지 않는다. 서버가 재로그인 때 `EnsureSyncState`로 일시정지를 풀고 `next_sync_at = now()`로 만들어 두므로 `requestSync`는 `requested:false`만 돌려주고, 새 42 데이터는 스케줄러 틱(기본 10초) 뒤의 당겨서 새로고침에 보인다. 브라우저를 닫거나 실패하면 아무것도 바뀌지 않는다(쓰던 세션 그대로).
- 재로그인 때 **다른 계정**이 돌아오면 계정 전환이고 "A 로그아웃 → B 로그인"으로 취급한다: `RootView`가 사용자 변경을 `AgendaStore.sessionUserChanged(from:to:)`에 넘기고, 스토어는 `reset()`(A의 메모리와 캐시 파일 삭제) 뒤 B의 아젠다를 읽는다. 탭은 사용자 id로 정체성을 바꿔(`MainTabView().id(user.id)`) 보던 주·첫 스크롤까지 처음 상태로 돌아간다. A의 세션 폐기와 `unregisterDevice`는 아직 하지 않는다(§12-7, 6단계).
- `exchangeLoginCode`·`demoLogin` 같은 스펙의 `security: []` operation은 로그인돼 있어도 토큰 없이 보낸다(`AuthMiddleware.publicOperations`): 재로그인에서 코드가 거부(401)돼도 쓰던 세션이 만료로 처리되지 않는다.
- 데모 세션(`user.is_demo`)은 동기화 상태를 묻지 않는다(서버가 404를 준다).

### 5.2 포그라운드 동기화(`SyncCoordinator`)

`scenePhase == .active`마다(`RootView` → `AgendaStore.refresh(user:trigger:)`): 캐시를 먼저 보여 준 뒤 `requestSync`(서버가 60초 안에 돌았으면 `requested:false`) → `requested:true`면 1.5초 뒤, 아니면 바로 `getAgenda`(현재 주 −1 ~ +2주, 호출 하나) → 주 단위로 쪼개 메모리·디스크 캐시 갱신 → `registerDevice`(현재 권한 상태·시간대; 6단계에서 붙인다). 당겨서 새로고침도 같은 경로이되 `requestSync`를 **항상** 보낸다; 포그라운드·시작은 이 앱이 60초 안에 이미 요청했으면 `getSyncStatus`로 대체한다(서버도 60초 안은 무시하므로 결과는 같고, 일시정지는 여기서도 잡힌다). 데모 계정은 동기화 호출을 하지 않는다(서버가 404). 응답 실패 시 캐시를 그대로 보여 주고 `syncState = .offline(lastSyncAt:)` → 상태 줄에 "오프라인 · 마지막 갱신 …"(3b). 401은 미들웨어가 처리하고 스토어는 그 호출을 그냥 버린다. 동기화를 요청하지 않는 로드가 셋 있다: 주 이동(`.navigation`, 아젠다만), 재로그인 뒤(`.relogin`, `getSyncStatus` + 아젠다), 서버 시간대 변경 뒤(`.serverZoneChanged`, 캐시를 지우고 아젠다만).

### 5.3 기기 등록과 푸시(`PushRegistrar`)

1. 권한은 **첫 아젠다가 보인 뒤** 한 번 설명 화면과 함께 묻는다(첫 실행 즉시 묻지 않는다).
2. `UIApplication.registerForRemoteNotifications()` → 토큰(hex) → `registerDevice(installId, {platform: ios, push_token, push_env, push_enabled, app_version, os_version, timezone})`.
3. `push_env`: `#if DEBUG` → `sandbox`, 아니면 `production`(TestFlight·App Store는 production 게이트웨이).
4. 권한이 없거나 거부돼도 `push_enabled:false`로 등록한다 — 서버가 앱 내 이력만 남긴다.
5. 로그아웃·계정 삭제 전에 `unregisterDevice`.
6. 푸시 탭 → `Router`가 `data`로 이동. 포그라운드 수신은 배너로 보여 주고(`.banner`) 이력을 갱신한다.

### 5.4 시간 규칙(`TimeRules`)

- 서버 시각은 전부 UTC `Date`. 표시·날짜 묶기·주 경계는 `TimeZone.current`.
- 주 범위: 월요일 00:00(현지) ≤ t < 다음 월요일 00:00(현지)를 UTC로 바꿔 `from`·`to`에 넣는다.
- 종일 일정은 **서버 시간대(`users.timezone`, 앱의 `User.timeZoneIdentifier`)의 자정~자정**으로 보낸다 — 기기 시간대가 아니다: 서버 `events.go`는 그 시간대의 00:00이 아니면 400(`details` 키 `all_day`)이다. 날짜는 `LocalDate`로 들고 보낼 때만 인스턴트로 바꾼다(`EventDraft.input(allDayZone:)`); 기존 종일 일정의 날짜도 서버 시간대로 읽는다. 자정을 넘는 일정·평가는 격자에서 날짜별로 잘라 그린다. 기기와 서버 시간대가 다를 때 종일 일정이 격자에 어떻게 보이는지는 §12-9.
- 시간표 `valid_from/valid_to`는 스펙상 `date`라 생성 타입이 `String`("YYYY-MM-DD") — `Model`의 `LocalDate`(연·월·일, 인스턴트가 아님)로 바꾼다. 어느 시간대의 자정으로 들고 있으면 UTC−10이나 +14 기기에서 날짜가 밀리므로, 문자열은 `ISO8601FormatStyle`(날짜만, GMT)로 읽고 쓰며 `DatePicker`에는 기기 시간대의 그날 첫 순간을 준다. 섹션 판정("적용 중"은 양끝 포함)도 `LocalDate` 비교다.
- 상대 표현("2시간 뒤")은 `Date.RelativeFormatStyle`, 절대 표현은 `Date.FormatStyle` — 손으로 포맷하지 않는다.

### 5.5 오류 매핑

`Error.code` → 사용자 문구: `validation`(`details`의 **키**로 어느 필드인지만 알고 문구는 앱의 필드별 문구 — 서버 키는 `timetables.go`의 `name`·`valid_from`·`valid_to`·`title`·`color`·`location`·`memo`·`times`·`times[i]`·`times[i].weekday`·`times[i].location`(`times[i]`의 i는 보낸 순서)과 `events.go`의 `title`·`starts_at`·`ends_at`·`all_day`·`location`·`memo`·`color`), `unauthorized`(세션 만료 → 로그인), `not_found`("이미 지워졌어요" + 목록 새로고침), `overlap`(`details`의 `weekday`·`start_minute`·`end_minute`를 `APIFailure.overlap(CellTime?)`에 실어 그 칸 아래에; 서버는 칸을 요일·시작 순으로 넣다가 처음 막힌 칸의 값을 준다), `sync_paused`(재로그인 배너), `demo_disabled`, `rate_limited`·`internal`("잠시 뒤 다시"). 네트워크 오류는 캐시 유지 + 상태 줄. 오류 문구에 토큰·코드가 들어가지 않게 한다. 구현: `Model/APIFailure`가 서버 `Error`·전송 오류·미문서화 상태를 한 enum으로 바꾸고 문구를 가진다(서버 `message`는 쓰지 않는다). 로그인 전용 오류(콜백 `?error=`, 코드 거부, 브라우저 실패)는 `LoginError`. 폼에서 어디에 띄울지는 `Features/Timetable/TimetableFormErrors`(순수; `FormIssue` 문구는 일정 폼과 공용)와 `Features/Events/EventFormErrors`(순수).

## 6. 데이터 계층

- `APIClient` 패키지: `Client(serverURL: https://api.slotremind.com/v1, transport: URLSessionTransport(), middlewares: [AuthMiddleware])`. 서버 URL은 `Info.plist`의 `API_BASE_URL`(xcconfig로 Debug/Release 분리; 로컬 서버는 `http://localhost:8080/v1` + ATS 예외는 Debug 전용).
- 스토어는 넷이고 `AppDependencies.Stores`로 함께 조립해 환경에 넣는다(`.environment(stores:)`): `SessionStore`(§5.1; `updateTimeZone(to:)`는 `updateMe` 성공 때만 프로필을 바꾼다), `AgendaStore`, `TimetableStore`, `EventStore`. 같이 들어가는 `BannerDismissals`는 시간대 배너의 "Keep"을 프로세스가 사는 동안 기억한다(스토어의 `reset()`과 무관). 화면은 여기서 읽고, 쓰기는 `Services`를 통해 한다. 설정(`settings`)은 5단계에서 같은 자리에 붙인다.
- `AgendaStore`(`@Observable`, `@MainActor`, 3a 완료):
  - `weeks: [Date: Agenda]` — 키는 표시 시간대(`timeZone`, 새로고침마다 `TimeZone.current`를 다시 읽음)의 **월요일 00:00 인스턴트**. 주 경계를 넘는 항목은 두 주에 다 들어 있고 `allItems`가 `id`로 한 번씩만 돌려준다. 시간대나 사용자가 바뀌면 메모리를 비우고 다시 시작한다.
  - `syncState: SyncState` — `.unknown` / `.synced(lastSyncAt:)` / `.offline(lastSyncAt:)` / `.paused(lastSyncAt:)`(`paused_reason == token_invalid` 또는 `requestSync` 409). 한 번에 하나. `lastSyncAt`은 아젠다의 `last_sync_at`(데모는 nil).
  - `timeZoneMismatch: TimeZoneMismatch?` — 기기와 서버의 identifier가 다르고 **지금 시각의 UTC 오프셋도 다를 때만** `(device, server)`(`mismatch(device:serverIdentifier:now:)`: 서울–도쿄 없음, 서울–파리 있음, 피닉스–덴버는 여름에만; 기기가 모르는 서버 zone은 건드리지 않는다). 주간 탭의 배너가 `updateMe`를 제안한다.
  - `lastRefresh: RefreshOutcome?` — `.requested(Bool)`(`requestSync`의 `requested`) / `.notRequested`(데모, 또는 60초 안의 재요청 생략) / `.failed(APIFailure)`(409는 `.syncPaused`).
  - `isLoading: Bool`.
  - `refresh(user:trigger:)` — `.launch` / `.foreground` / `.pullToRefresh`. 기본 4주(`defaultWeekStarts(now:timeZone:)`). `load(weekStarts:user:trigger:)` — 임의의 월요일 묶음: 연속 구간마다 `getAgenda` 하나. 격자의 주 이동은 네 번째 트리거 `.navigation`으로 부른다 — 동기화 호출 없이 아젠다만 읽고 `lastRefresh`는 건드리지 않는다(실패하면 `syncState`는 `.offline`). 나머지 두 트리거도 동기화를 요청하지 않는다: `.relogin`(재로그인 뒤: `getSyncStatus`로 일시정지가 풀렸는지 읽고 아젠다, `lastRefresh = .notRequested`)과 `.serverZoneChanged`(`reloadAfterServerZoneChange(user:)`: 그 사용자의 캐시 파일을 지우고 로드된 주 전부 + 기본 4주를 서버에서 다시 — 수업 발생 시각이 옛 시간대 기준이라 캐시를 쓰지 않는다; 실패하면 주는 그대로 두고 `.offline`)와 같은 길을 가는 `.scheduleChanged`(`reloadAfterScheduleChange(user:)`: 세트·수업·일정이 쓰인 뒤 — 수업은 기간 안의 모든 주, 일정은 걸친 주와 서버의 충돌 계산에 들어가므로 캐시를 버리고 다시 받는다; `requestSync`는 부르지 않는다, 42에는 바뀐 게 없다. 4a의 `.timetableChanged`를 4b에서 이 이름으로 일반화했다). `Trigger.discardsCache`가 이 둘이다. 새로고침은 직렬로 돈다. `reset()` — 로그아웃: 메모리와 그 사용자의 캐시 파일 삭제. `sessionUserChanged(from:to:)` — `RootView`가 세션 사용자가 바뀔 때 부른다: 로그인은 로드, 로그아웃은 `reset()`, 다른 계정으로 바뀌면 `reset()` 뒤 로드, 같은 사용자의 프로필 갱신은 아무것도 하지 않는다.
- `TimetableStore`(`@Observable`, `@MainActor`, 4a): `sets: [Timetable]`(서버 순서: 첫날, id)과 `loadState`(`.idle`/`.loading`/`.loaded`/`.failed(APIFailure)` — 실패해도 이전 목록은 남는다). 디스크 캐시 없음: `load()`는 탭에 들어올 때와 당겨서 새로고침 때. 쓰기 — `createSet`·`updateSet`·`deleteSet`·`saveItem`(id가 nil이면 `POST`, 있으면 `PUT` 전체 교체)·`deleteItem` — 는 서버가 답하면 그 답으로 목록을 고치고 `Result`(삭제는 `APIFailure?`)를 돌려준다. 성공한 쓰기 뒤에는(빈 세트를 만든 때만 빼고) `AgendaStore.reloadAfterScheduleChange`를 **뒤에서** 돌린다(`agendaReload` Task — 시트는 기다리지 않고, 테스트는 기다린다). 404는 목록이 낡았다는 뜻이라 `load()`와 아젠다 재로드를 하고 `.notFound`를 돌려주되, 삭제의 404는 이미 지워진 것이므로 성공으로 친다. 401은 미들웨어가 처리하고 스토어는 `.idle`로 돌아간다. `reset()`(로그아웃)과 `sessionUserChanged(from:to:)`(다른 계정이면 `reset()`, 로그인은 아무것도 — 탭이 들어올 때 읽는다; `generation`으로 늦게 온 답을 버린다).
- `EventStore`(`@Observable`, `@MainActor`, 4b): 일정은 아젠다에만 있으므로 목록을 들지 않는다. `create(_:user:)`·`update(id:_:user:)`(PATCH 전체 객체)·`delete(id:user:)`는 서버의 답을 `Result`(삭제는 `APIFailure?`)로 돌려주고, 성공하면 `TimetableStore`와 같이 `AgendaStore.reloadAfterScheduleChange`를 뒤에서 돌린다(`agendaReload`). 수정의 404는 `.notFound`를 돌려주되 아젠다도 다시 읽어 사라진 일정이 격자에서 빠지게 하고, 삭제의 404는 성공으로 친다. `reset()`·`sessionUserChanged(from:to:)`는 `generation`으로 늦게 온 답을 버리기만 한다(잊을 목록이 없다).
- `AgendaCache`(actor): `Application Support/agenda-v1/u<user id>/<주 월요일 yyyy-MM-dd>.json`, 내용은 `Components.Schemas.Agenda`를 `Codable` 그대로(`secondsSince1970`), 주 단위로 잘라 `from`/`to`를 그 주 경계로 둔다. 로드 때 `from`/`to`가 요청한 주와 다르면(시간대가 바뀜) 미스, 깨진 파일은 삭제, 현재 주 ±8주 밖 파일은 정리, iCloud 백업 제외. 앱 시작 시 캐시를 먼저 그리고 네트워크로 갱신. 위젯이 생기면 App Group으로 옮긴다(§12-4).
- 생성 타입 `Components.Schemas.AgendaItem`은 `oneOf` + discriminator라 `._class(…)`, `.event(…)`, `.evaluation(…)`, `.slot_window(…)` enum으로 나온다 → `Model.AgendaItem`(`.classOccurrence` / `.event` / `.evaluation` / `.slotWindow`; `class`는 예약어)으로 변환. 스펙의 nullable(`corrector_login`·`project`·`team.name`·`color`·`location`·`memo`·`final_mark`·`flag_name`·`filled_at`·`cancelled_at`·`ConflictRef.id`)만 Optional이고, 서버(Go `omitempty`)는 null인 키를 **생략**하므로 픽스처도 그 모양을 따른다. `conflicts`는 서버 값만 쓰고 클라이언트가 다시 계산하지 않는다. 공통 접근자: `id`(안정 키: `evaluation:<id>`, `event:<id>`, `class:<item_id>:<start epoch>`, `slot_window:<begin epoch>`), `startsAt`·`endsAt`·`kind`·`isAllDay`·`isIntraItem`·`conflicts`·`hasConflict`·`color`.

## 7. 주간 격자 레이아웃(`WeekLayout`, 순수 함수)

- 입력: 아젠다 항목 배열(주 밖 항목은 무시하므로 캐시를 통째로 넘겨도 된다), 주 시작(`TimeRules.weekStart`, 월요일 00:00), 시간대. 출력(3a 완료, `Features/Week/WeekLayout.swift`):
  - `days[0...6]`(월→일): `start`·`end`(현지 자정, DST가 끝나는 일요일은 25시간), `blocks`, `allDay`(그 날에 걸치는 종일 일정).
  - `Block(id, item, dayIndex, yStart, yEnd, lane, laneCount, isOverlay, hasConflict, continues, isContinuation)` — `id`는 `<item.id>#<dayIndex>`; `yStart`/`yEnd`는 **현지 자정 기준 벽시계 분**(1분 = 1pt, 시작은 내림·끝은 올림, 자정을 넘으면 1440). 뷰는 `y − axisStart`로 놓는다. `kind`·`height`는 계산 속성.
  - `axisStart`/`axisEnd`(분): 기본 480–1320. `hasAllDayItems`, `axisHeight`.
  - DST: 전환일(예: Europe/Paris 2026-10-25, 25시간)은 벽시계 분을 쓰므로 02:00–03:00이 두 번 지나는 그 한 시간 안의 항목만 같은 자리에 겹쳐 보일 수 있고 그 외 시각은 정확하다(Apple 캘린더와 같은 선택).
- 시간 축: 기본 08:00–22:00, 항목이 벗어나면 그 시각을 포함하는 정시까지만 늘리고(23:30 → 24:00, 06:40 → 06:00) 줄이지는 않는다. 자정 넘김은 당일 조각(`continues`) + 다음 열 조각(`isContinuation`, 00:00부터); 일→월은 다음 주 레이아웃이 그린다. 종일이 아닌 다중일 항목은 날마다 0–1440. 1분 = 1pt(60pt/시간), 15분 눈금.
- 열 폭: `(폭 − 시간 거터 34pt) / 7` ≈ 48pt(375pt 기준). 블록 텍스트는 11pt 2줄 말줄임(자세한 규칙은 `design.md` §4.2).
- 겹침: 같은 열에서 시간이 겹치는 블록 중 42 항목(평가·슬롯 창)은 lane을 나누지 않고(`isOverlay`, `lane 0 / laneCount 1`) 다른 블록 위에 2pt 안쪽으로 겹쳐 그리고 `hasConflict`(서버 `conflicts`가 비어 있지 않음)면 충돌 배지(⚠)를 우상단에 붙인다(`design.md` §5.3). lane 배정(구간 분할 그리디: 시작순으로 마지막 끝 ≤ 시작인 가장 낮은 lane, 반개구간이라 10–11과 11–12는 같은 lane)은 42 항목이 아닌 것끼리(일정 vs 수업) 겹칠 때만 쓰고, `laneCount`는 서로 이어진 겹침 묶음의 lane 수(홀로 있는 블록은 1 = 전체 폭). lane이 3개 이상이면 48pt 열에서 16pt가 되는데, 레이아웃은 `laneCount`만 정확히 주고 그리는 쪽(`WeekGridMetrics.frame(for:)`)이 한 lane이 20pt 미만이면 lane을 무시하고 lane 번호 × 2pt씩 안쪽으로 겹쳐 그린다(`design.md` §5.3). 수업(시간표)은 서로 겹칠 수 없으니(서버 EXCLUDE) 겹침은 "수업 vs 평가/슬롯/일정"과 "일정 vs 수업" 조합에서만 생긴다.
- 종류별 모양: 수업 = 항목 색(없으면 회색) 채움, 평가 = 강조색 채움 + 역할 글자(평가/피평가), 슬롯 창 = 점선 테두리 + 8% 틴트(예약되지 않은 "열린 시간", `design.md` §5.1), 일정 = 항목 색 테두리. 취소된 평가는 아젠다에 오지 않는다(이력에서 본다).
- 종일 일정은 격자 위 "종일" 띠.
- 그리기(3b): `WeekGrid`가 머리글(요일 약자 + 날짜, 오늘은 강조색 원)·종일 띠·세로 스크롤 시간 축을 그리고 `DayColumn`이 블록을 놓는다. 블록은 SwiftUI 버튼(탭 영역 세로 44pt 이상, `accessibilityLabel` = 종류·제목·시각·충돌), 눈금선과 시 숫자만 `Canvas`. **치수와 배치는 전부 `WeekGridMetrics`(순수), 문구는 `WeekText`(순수)** — 뷰에는 계산이 없다. `y = 8pt 여백 + (분 − axisStart)`; 열 사이 1pt 간격; 42 항목은 좌우 2pt 안쪽(세로는 시각 그대로); 현재 시각 선은 오늘 열에, 지금이 축 위에 있을 때만(`TimelineView(.everyMinute)`가 `now`를 준다); 첫 스크롤 위치(08:00 또는 지금 − 1시간)는 격자가 처음 보일 때 한 번과 보고 있는 주의 첫 로드(캐시든 네트워크든)가 끝났을 때 한 번(`WeekFirstScroll`, 순수: 주가 도착해 종일 띠가 생기면 스크롤 영역이 줄어 축 끝의 첫 위치가 탭 바 뒤로 밀린다), 그리고 "오늘"을 이번 주에서 눌렀을 때와 축 시작이 바뀌었을 때. 격자 안의 글자는 Dynamic Type을 따르지 않고 기본 크기로 고정한다(§8). 주가 바뀌면 그 주의 머리글·종일 띠·블록만 들어온 쪽에서 미끄러져 들어오고 시간 축과 눈금선은 그대로 있다 — 전환되는 뷰를 고정된 컨테이너(`ZStack`) 안에 둬야 거터에서 잘린다(전환은 가장 가까운 컨테이너가 수행하므로, 컨테이너 없이 `.clipped()`만 붙이면 클립이 같이 움직인다). 툴바 제목은 `.principal` 자리에 직접 그려 70%까지 줄어들 수 있게 했다(fr의 "28 sept. – 4 oct."가 "Aujourd'hui" 옆 375pt에 들어가지 않아 잘리던 것).
- 테스트(`WeekLayoutTests`, 테이블): 수업 vs 평가, 수업 vs 일정, 셋이 겹침, lane 그리디(9–11·10–12·11–13 → 0·1·0), 겹치는 오버레이 둘, 서버 충돌만 반영, 자정 넘김(수→목, 일→월, 주 전 시작, 다중일), 종일, 빈 주, 축 확장(06:40·23:30·07:59·22:01, 정각은 안 늘림), 초 단위 올림, Asia/Seoul 열 배치, Europe/Paris DST 주(2026-10-25 포함). 그리기 규칙은 `WeekGridMetricsTests`(분→pt, 줄 수 14·15·29·30pt, lane 분할과 20pt 미만 겹치기, 오버레이 2pt, 탭 영역 44pt, 종일 `+n`, 현재 시각 선, 첫 스크롤 위치), 문구는 `WeekTextTests`(주 제목, 축·머리글, 블록 두 줄, VoiceOver 라벨), 주 이동과 첫 스크롤을 적용하는 때는 `WeekSelectionTests`.

## 8. 다국어

- **String Catalog(`Localizable.xcstrings`) 하나, 개발 언어 en.** 코드는 영어 문장을 키로 쓴다(`Text("Week", comment: "Tab title")`, `String(localized:)`) — 번역의 원문이 늘 영어라 어떤 언어를 붙여도 출발점이 같다. 한국어 UI는 en과 함께 v1의 1급 언어다(사용자가 직접 검수).
- v1 출하: **en, ko, fr**(셋 다 사용자가 검수 가능). pt는 서버 알림이 이미 지원하므로 캠퍼스 검수자가 생기는 대로 v1.1에. 그다음 es·de·ja 등 42 캠퍼스 언어는 같은 절차로 늘린다.
- 언어 추가 절차(짝으로 한다): ① 앱 — 카탈로그에 언어 열 추가 → AI 초벌 → 그 캠퍼스 42 학생 검수(42 Slack) → 12 mini 스크린샷 점검 ② 서버 — `Locale` enum + `internal/i18n` 카탈로그 + placeholder parity 테스트(스펙 범프) ③ App Store 메타데이터. 앱에만 있고 서버에 없는 언어는 알림이 서버 `locale`로 나간다(허용, 임시).
- 앱 언어는 iOS 앱별 언어 설정을 따른다(설정 → SlotRemind → 언어). 앱 안에 언어 선택기를 두지 않는다.
- `LocaleSync`: 로그인·포그라운드 때 `Locale.preferredLanguages`의 첫 언어를 서버 enum(`ko,en,fr,pt`)에 맞춰 보고 `user.locale`과 다르면 `updateMe(locale:)`. 설정 화면의 "알림 언어"는 그 결과를 보여 주기만 한다.
- 규칙: 문자열 연결 금지(인자는 보간·`comment`로), 복수는 카탈로그 plural, 날짜·숫자는 FormatStyle, 텍스트 +40%(독일어) 여유 — 격자 밖 화면은 Dynamic Type 접근성 크기까지, 격자 안(머리글·종일 띠·블록·시간 축)은 기본 크기로 고정(`.dynamicTypeSize(.large)`: caption2 11pt 두 줄이 30분 = 30pt에 들어가야 하므로 사용자 설정을 따르지 않는다; 격자 위의 안심 문구·진행 표시·툴바는 따른다). Xcode 스킴의 "Double-Length Pseudolanguage"로 점검.

## 9. 테스트 전략과 CI

- 단위(Swift Testing): `WeekLayout`, `WeekGridMetrics`·`WeekText`·`WeekSelection`(§7), `DesignTokens`(colorset 값 = `design.md` §4.1 표, 팔레트 매핑, 대비), `SampleAgenda`(아래), `TimeRules`(주 경계·DST 주 길이·현지 분), Model 변환(픽스처 전체: 키 생략·명시적 null), `AgendaCache`(왕복·범위 불일치·깨진 파일·정리·삭제), `AgendaStore`(가짜 트랜스포트: 4주 분할·쿼리 경계·60초 대체·409·오프라인·캐시 콜드 스타트·시간대 판정 표·401·reset·추가 주·`.navigation`은 아젠다만·`.relogin`은 상태와 아젠다만·시간대 변경 뒤 재로드(성공·실패)·계정 전환이 `reset()`을 거치는지), `WeekStatus`(`SyncState`·`isLoading` → 상태 줄, 배너 우선순위, 데모 계정 배너 없음, 숨긴 쌍, 문구와 "just now"), `UpcomingSections`(14일·종류·취소·진행 중·중복), `IntraLinks`(슬러그 인코딩: 공백·`/`·`?`·`#`·`%`·한글, 빈 값), `DetailText`(시각 범위·자정 넘김·종일·길이·청크·상태), `SessionStore`(가짜 Keychain, 상태 전이, 재로그인: 같은 계정·다른 계정·취소·브라우저/콜백/교환 오류, 시간대 변경: 성공·400·오프라인), `AuthMiddleware`(헤더·401, 공개 operation은 토큰 없이 — 목록이 스펙의 `security: []`와 같은지), 시간표(4a): `LocalDate`(와이어 형식 왕복·느슨한 입력 거부·UTC−10~+14 아홉 시간대 왕복·월 더하기 클램프), Timetable 모델 변환(픽스처: 키 생략·명시적 null, 입력 인코딩에 null 없음), `APIFailure`(409 `details`의 숫자 셋 → `CellTime`, 하나 모자라거나 문자열이면 nil), `TimetableItemDraft`(분 ↔ 피커 시각과 24:00·15분 스냅, 새 수업의 기본 색, 다음 칸, 장소 올리기/내리기, 트림, 변경 판정, 제목·메모·장소 길이(스칼라)와 끝>시작 검증, 세트 초안), `TimetableFormErrors`(409 → 같은 값의 칸(둘이면 둘 다)/맨 위, 400 키 → 필드·칸(`times[i]` 파싱), 모르는 키 → 맨 위, 편집 뒤 남는 오류, 첫 오류 위치), `TimetableSections`(경계일 포함 판정·섹션 순서·수업 정렬), `TimetableText`(기간·칸 요약·VoiceOver 문구·24:00 끝·역순 칸·요일 이름·색 이름, en은 정확히·ko/fr는 포함 여부), `TimetableStore`(가짜 트랜스포트: 로드·실패해도 목록 유지·401·세트 생성(아젠다 재로드 없음)·수정·삭제·수업 생성·교체·삭제와 각각의 아젠다 재로드·409·400·404(목록·아젠다 다시)·삭제의 404는 성공·오프라인·5xx·reset·늦은 답 버리기·계정 전환), `AgendaStore.reloadAfterScheduleChange`, `SampleTimetables`·`FakeTimetableServer`(세트 셋과 기간, 칸 펼치기와 24:00, 서버 규칙: 검증 키·반열림 겹침·같은 수업의 칸끼리·교체는 자기 칸 제외, 트랜스포트로 CRUD·409·400·404, 계정별 세트, 충돌이 수업을 따라감), 일정(4b): `EventDraft`(새 일정·기존 시각/종일 일정 읽기(서버 시간대 Asia/Seoul·Europe/Paris, 기기 Seoul)·종일 경계(Seoul, Paris의 DST 주 25시간, 여러 날, 기기≠서버 시간대)·전환 때 날짜 보존(자정 넘김, 자정에 끝남, 날짜를 모은 뒤, 종일→시각 기본 시각)·첫날/시작 이동·변경 판정·제목/메모/장소 길이(스칼라)·끝>시작(분 단위)·마지막 날≥첫날·트림·초 버림·팔레트 밖 색), `EventFormErrors`(400 키 7개 → 자리, 시각 키 여러 개, 모르는 키·빈 details → 맨 위, 404·네트워크·5xx, 첫 오류 위치, 편집 뒤 남는 오류), `EventStore`(가짜 트랜스포트: 생성(`all_day` false 명시, nil 생략)·수정(종일 자정)·삭제와 각각의 아젠다 재로드, 400(필드·`all_day`), 수정 404 → 재로드, 삭제 404 → 성공, 오프라인·5xx, 계정 전환 뒤 늦은 답 버리기), `WeekGridMetrics.slot(at:)`·`placeholderFrame`(점 → 요일·15분 내림, 여백 밖은 nil, 끝은 축 끝에서 자름), `WeekLongPress`(칸의 시각(Seoul·Paris 25시간 날)·수업 칸(자정에서 자름)·그날 적용 중인 시간표(양끝 포함·목록 순·없음)), `FakeEventServer`·충돌(주 단위 시드와 id, 계정 시간대의 종일 자정 시드, CRUD·404·id 증가, 서버 검증 키와 트림, `isMidnight`, 슬롯 창의 일정 충돌과 같이 시작하는 수업·일정의 순서, HTTP로 CRUD·400·404와 아젠다 반영·슬롯 창 위 일정의 충돌 배지·종일 자정 검증, 계정별 분리와 timezone 시나리오의 다른 시간대), 설정 매핑(리드 중복 제거·정렬, 조용한 시간 자정 넘김), `LocaleSync` 매핑.
- 통합: 가짜 `ClientTransport`가 픽스처 JSON(운영 서버에서 받은 본인 데이터, 토큰 제거)을 돌려준다. 뷰모델은 이걸로 돈다.
- UI 스모크(XCUITest 1개): `-uiTesting`으로 실행(Debug 전용 `UITestTransport`가 서버 역할, Keychain·UserDefaults는 메모리 대역, 아젠다 캐시는 임시 폴더) → 로그인 화면 → 심사용 로그인 → 탭 4개 → 주간 격자에 가짜 서버의 평가 블록이 첫 화면에 보이고(VoiceOver 라벨까지) 평가 블록과 슬롯 창 블록을 누르면 상세 시트가 뜨고(요약에 제목·역할·충돌 수) "Done"으로 닫히며, 화살표·스와이프로 주가 바뀌고 "Today"로 돌아온다 → 다가오는 탭에 열린 슬롯·평가 행이 보인다 → 시간표 탭에 샘플 세트가 보이고, 그 세트에 수업을 추가해(제목 입력, 요일 메뉴에서 토요일 — 샘플 수업이 없는 요일 — 저장) 목록에 뜨고, 주간 탭 격자에 그 블록이 VoiceOver 라벨("Class, …, Saturday, …")로 있다 → 다음 주로 옮겨 일요일 빈 칸(평가 블록과 같은 높이; 이번 주 일요일은 시각에 따라 이미 지났을 수 있어 다음 주를 쓴다 — 다가오는 14일 안이다)을 0.8초 눌러 "Add event" → 제목 → 저장 → 격자에 "Event, Board games, Sunday…" 블록 → "Today" → 다가오는 탭에서 그 행(`upcoming.row.event:…`)을 찾아(스크롤) 탭 → 상세 시트에 제목과 "Edit" → Done → 설정에 로그인이 보인다 → 로그아웃. 상세 시트 두 장은 테스트 첨부(`detail-evaluation`, `detail-slot-window`)로 결과 번들에 남는다 — 명령줄에는 탭할 방법이 없어서 시트 스크린샷은 여기서 꺼낸다: `xcrun xcresulttool export attachments --path TestResults.xcresult --output-path <폴더>`.
- `-uiTesting`의 데이터와 옵션(전부 Debug 전용, 뷰 코드에는 훅이 없다): 가짜 서버는 `SampleAgenda` — 요청한 범위의 **주마다 같은 패턴**(수업 위의 평가 충돌, 일정 위의 슬롯 창 충돌, 색 없는 수업, 수업‖일정 lane, 피평가, 종일 3개인 날, 15분 슬롯)을 스펙의 생성 타입으로 만들어 돌려준다. 수업만은 패턴이 아니라 **시간표 세트**에서 펼친다(`SampleTimetables`: 지난 학기·이번 학기·다음 세션 세트 셋, 이번 학기의 수업 셋이 샘플 주의 수업이고 "Operating systems"는 월·금 두 칸). 가짜 서버는 계정마다 그 세트를 메모리에 들고 시간표 CRUD를 서버 규칙대로 처리하며(`FakeTimetableServer`: 검증 키, 같은 세트·같은 요일·반열림 구간 겹침 → 409 + `details`), `getAgenda`의 수업 발생과 평가·슬롯 창의 충돌을 그때의 세트에서 다시 계산한다 — 시간표 탭의 편집이 격자에 보인다. **일정도 마찬가지(4b)**: 패턴의 일정(Dentist·Study group·Hackathon·Rent due·Laundry·Gym)은 `getAgenda`가 처음 보는 주마다 계정별 메모리(`FakeEventServer`)에 시드되고, `/me/events`의 POST·PATCH·DELETE가 거기에 쓴다(서버와 같은 검증: 제목·끝>시작·길이·색, 종일이면 **계정 시간대**의 자정 — 시드된 종일 일정도 계정 시간대의 자정이라 `timezone` 시나리오에서는 서버 시간대의 자정이다). 평가·슬롯 창의 충돌은 수업과 일정 둘 다에서 `schedule.Conflicts`처럼(시작 순, 같이 시작하면 수업 먼저) 다시 계산하므로 슬롯 창 위에 일정을 넣으면 충돌 배지가 생긴다. 패턴에 박혀 있던 화요일 슬롯 창의 Dentist 충돌도 이제 계산값이다. 패턴은 고정 시각이 아니라 **기준 시**(앱을 켠 시각의 시, 8~15시로 제한; 축 밖이면 8시)에 매달려 있어, 언제 켜도 격자의 첫 화면 안에 전부 들어온다(스크린샷과 스모크가 시각에 흔들리지 않는다). 로그인은 `demo`·`student1`·`student2` 같은 지어낸 이름만. Preview와 단위 테스트도 같은 `SampleAgenda`를 쓴다(`design.md` §6의 상태별 변형 포함). 가짜 서버는 계정 둘을 세션 토큰으로 구분한다: 심사용 로그인은 **데모 계정**(`demo`: 동기화 없음 404, `last_sync_at` 없음 → 상태 줄이 비고 배너가 없다), 42 로그인(코드 교환)은 **일반 학생**(`student1`: 동기화가 2분 전에 돌았고 `requestSync`는 `requested:false`). 실행 인자 `-uiTestSignedIn`은 일반 학생의 세션과 프로필을 미리 넣어 로그인 화면 없이 탭에서 시작한다 — `simctl`에는 탭할 방법이 없어서 스크린샷용이다: `xcrun simctl launch booted com.slotremind.app -uiTesting -uiTestSignedIn`. 그 계정에 `-uiTestScenario <이름>`으로 서버 상태를 준다: `paused`(`requestSync` 409, 상태는 `token_invalid`, 마지막 동기화 이틀 전 → 일시정지 배너), `timezone`(서버 zone이 기기와 다른 오프셋 → 시간대 배너; `updateMe`를 받으면 그 zone으로 바뀐다), `offline`(첫 아젠다만 답하고 그 뒤로는 연결 실패 → 다른 앱에 갔다 오거나 당겨서 새로고침하면 오프라인 상태 줄).
- 테스트는 스킴에서 언어 en·지역 US로 돈다(`project.yml`의 test `language`·`region`): 현지화 문자열과 `FormatStyle` 출력을 영어로 비교한다. ICU가 OS 버전마다 줄표 앞뒤와 AM/PM 앞에 넣는 공백(얇은 공백, 좁은 줄바꿈 없는 공백)이 달라 비교 전에 공백을 정규화한다. 테스트가 실패하면 Xcode 27의 `xcodebuild`가 시뮬레이터 진단을 모으느라 10분쯤 더 걸린다(멈춘 것이 아니다; 급하면 `-collect-test-diagnostics never`).
- 수동: 시뮬레이터에서 운영 서버 실제 로그인(`ASWebAuthenticationSession`은 시뮬레이터에서 동작), 실기기에서 푸시.
- CI(`.github/workflows/ci.yml`, macOS 러너): `brew install xcodegen` → `make generate` → `make lint`(swift-format + `scripts/check-design.sh`) → `make test` = `xcodebuild test -scheme SlotRemind -destination 'platform=iOS Simulator,name=iPhone 16'`. macOS 분은 10배로 차감되므로 **PR에서만** 돌리고 푸시마다는 돌리지 않는다. 문서(`*.md`, `docs/`)만 바뀐 PR도 건너뛴다(`paths-ignore`; 브랜치 보호로 `test` 체크를 필수로 걸면 그런 PR은 오지 않는 체크를 기다리게 되니 그때는 필터를 빼거나 항상 초록인 대체 잡을 둔다). 테스트는 2분 안에. CI는 macos-15 이미지 기본 Xcode(16.4, iOS 18.5 시뮬레이터)로 돌고 로컬은 최신 iOS라, 날짜·시간 포맷은 로컬 통과 ≠ CI 통과다. 구형 iOS 검증이라 일부러 둔다.

## 10. Apple 계정·키 — 무엇이 언제 필요한가

| 필요한 것 | 무료 Apple ID(개인 팀) | Apple Developer Program($99/년) |
|---|---|---|
| 시뮬레이터 빌드·테스트, 운영 서버 실제 로그인 | 됨 | 됨 |
| 실기기 설치 | 됨(7일마다 재서명, 앱 3개 한도) | 됨 |
| 푸시(APNs) 실기기 수신, `.p8` 키 | **안 됨** | 됨 → 서버 `.env`의 `APNS_KEY_P8`·`APNS_KEY_ID`·`APNS_TEAM_ID`·`APNS_BUNDLE_ID` |
| TestFlight, App Store, Associated Domains(universal link), App Groups(위젯) | 안 됨 | 됨 |

즉 §11의 1~5단계는 무료 계정으로 끝까지 가고, 6단계(푸시)부터 유료 계정이 필요하다. 푸시 처리 코드는 그 전에 `xcrun simctl push <udid> com.slotremind.app payload.json`으로 시뮬레이터에 페이로드를 넣어 검증한다.

## 11. 구현 순서

서버 §13처럼 단계마다 브랜치 `step<N>-<주제>`, 끝나면 이 절의 체크와 `README.md` 상태를 갱신한다.

1. **골격** — `project.yml`, 앱 타깃(iOS 17, Swift 6), `Packages/APIClient`(생성 플러그인, `sync-spec.sh`, `AuthMiddleware`), 빈 탭 4개, `Makefile`, CI. 완료 기준: `make test` 초록, CI 초록, 시뮬레이터에서 실행.
2. **세션·로그인** — `SessionStore`, 로그인 화면, `ASWebAuthenticationSession` → `exchangeLoginCode` → `getMe`, 로그아웃, 데모 로그인, 401 처리. 완료 기준: 시뮬레이터에서 운영 서버로 실제 42 로그인 → 내 로그인·캠퍼스가 보인다. 테스트: 상태 전이·미들웨어.
3. **주간·다가오는** — 두 세션으로 나눈다.
   - **3a(데이터·레이아웃·다가오는) — 완료(2026-10-06, 브랜치 `step3a-agenda`)**: `Model`의 아젠다 타입과 변환, `TimeRules`, `WeekLayout`(순수, §7), `AgendaCache`·`AgendaStore`(§6: 4주 로드, 디스크 캐시, 포그라운드·당겨서 새로고침, `SyncState`·`TimeZoneMismatch`·`RefreshOutcome`), 다가오는 탭(시스템 `List`, ko·fr 문자열), 스모크에 다가오는 행 확인. 주간 탭은 자리 표시 그대로. `requested`와 상태는 `os.Logger`(`com.slotremind.app` / `agenda`)로 확인한다(3a의 Debug 하단 줄은 3b에서 상태 줄이 생기며 없앴다).
   - **3b(격자 그리기) — 완료(2026-10-06, 브랜치 `step3b-grid`)**: `DesignTokens`·colorset(`design.md` §4.1·§8.1), `check-design.sh`(§8.2), `WeekGrid`·`DayColumn`·`WeekView`(주 이동, `AgendaStore.load(weekStarts:)`, 첫 스크롤 위치 §7), 상세 시트(`ItemDetailSheet`·`IntraLinks`, §4), 상태 줄과 일시정지·시간대 배너(`WeekStatus`·`WeekStatusBar`·`BannerDismissals`, §4), 재로그인과 계정 전환(§5.1), 시간대 판정과 `updateMe`(§2·§6), 다가오는 탭의 Debug 줄 제거와 충돌 심볼의 `Token.conflictBadge`, `-uiTesting`의 계정 둘과 시나리오(§9), §6의 Preview 목록(`WeekPreviews`·`DetailPreviews`). 완료 기준: 본인 계정의 열린 슬롯 창이 격자에 점선 블록으로 보이고(`design.md` §5.1), 당겨서 새로고침이 `requested:true/false`를 반영한다 — 화면의 Debug 줄을 없앴으므로 로그(`com.slotremind.app` / `agenda`의 `sync requested=…`)로 확인한다(README "실제 로그인 확인" 4). 375pt 폭(iPhone SE 시뮬레이터)에서 읽힌다. 운영 서버에서의 확인은 사용자 몫.
4. **시간표·일정 편집** — 두 세션으로 나눈다.
   - **4a(시간표 탭) — 완료(2026-10-07, 브랜치 `step4a-timetable`)**: `Model`의 `LocalDate`·시간표 타입, `APIFailure.overlap(CellTime?)`, `TimetableStore`(§6)와 `AgendaStore`의 `.timetableChanged`, 시간표 탭의 네 화면(세트 목록·세트 시트·세트 화면·수업 편집기, §4)과 `QuarterHourPicker`(§2), 400·409의 인라인 오류(§5.5), 가짜 서버의 시간표 CRUD와 샘플 세트(§9), 스모크 단계, `design.md` §6의 Preview(`TimetablePreviews`), 문자열 ko·fr. 완료 기준: 가짜 서버에서 수업을 저장하면 목록과 주간 격자에 바로 보이고, 겹치는 칸은 409 문구가 그 칸 아래에 뜬다(스모크·단위 테스트). 운영 서버 확인은 사용자 몫(README "실제 로그인 확인" 9).
   - **4b(일정·격자 편집 진입) — 완료(2026-10-07, 브랜치 `step4b-events`)**: `Model`의 `PersonalEventInput`, `EventStore`(§6)와 `AgendaStore`의 `.scheduleChanged`(4a의 `.timetableChanged`를 일반화), `EventDraft`(§4·§5.4: 시각↔종일 전환, 종일은 서버 시간대 자정)·`EventFormErrors`(§5.5)·`EventEditor`, 격자 빈 칸 길게 누르기(`WeekGridMetrics.slot(at:)`·`GridSlot`·`LongPressMenu`, 자리 표시 `design.md` §5.10, 다이얼로그: 일정 / 그날의 시간표마다 수업 / 시간표 만들기 → 수업), 상세 시트의 "편집"(수업·일정, 저장·삭제 뒤 함께 닫힘), 다가오는 행 탭 → 상세 시트, `ColorChoice` 공용화와 `ColorChoiceGrid`의 기본 원 색, 가짜 서버의 일정 CRUD(`FakeEventServer`)와 수업+일정 충돌 재계산(§9), 스모크 단계, Preview(`EventPreviews`·자리 표시·편집 버튼), 문자열 ko·fr 12개. 완료 기준(§11 4b): 가짜 서버에서 시각 일정과 종일 일정을 넣으면 격자(블록·종일 띠)와 다가오는 목록에 나오고, 격자에서 수업 블록 → 편집 → 수업 편집기까지 간다(스모크·스크린샷). 운영 서버 확인은 사용자 몫(README "실제 로그인 확인" 10). 4단계 닫음.
5. **설정·이력·피드** — 설정 왕복(PUT 전체), 알림 이력 페이지네이션, 피드 생성 → URL 1회 표시 → `webcal` 구독, 폐기, 계정 삭제. 완료 기준: 아이폰 캘린더에 피드가 구독되고 슬롯 창이 보인다(실기기 권장).
6. **푸시** — (유료 계정·APNs 키·서버 `.env` 반영 뒤) 권한 설명 화면, `PushRegistrar`(§5.3): `registerDevice`(로그인 뒤·포그라운드마다·토큰 변경 때; `install_id`는 2단계의 `SessionVault`가 이미 만들어 둔다; 권한이 없어도 `push_enabled:false`로 등록)와 `unregisterDevice`(로그아웃·계정 삭제 전), 재로그인으로 계정이 바뀔 때 이전 계정의 `unregisterDevice`와 세션 폐기(§12-7), 딥링크, 포그라운드 배너. 완료 기준: 슬롯 창 하나 열고 30분 전 리마인더가 실기기에 도착, 탭하면 상세로 간다. 그 전에 `simctl push`로 페이로드 처리 테스트.
7. **마무리** — ko·en·fr 검수(Pseudolanguage 포함), 다크 모드, Dynamic Type, VoiceOver 라벨, 12 mini 실기기 점검, 개인정보 처리방침 페이지(§12-3), 데모 계정 시드·`DEMO_ENABLED`(서버 런북 §8), 스크린샷, TestFlight.
8. **심사·출시** — App Store Connect, 리뷰 노트에 데모 코드, 계정 삭제 경로 명시. universal link와 위젯은 v1.1.

## 12. 열린 문제

1. **평가 단건 조회 API 없음** — 푸시 딥링크가 `evaluation_id`만 들고 오는데 `GET /me/evaluations/{id}`가 없다. v1은 범위 조회로 우회(§4)하고, 6단계 전에 서버에 단건 엔드포인트를 추가할지 결정(스펙 범프, 작은 PR).
2. **universal link** — `APP_RETURN_URL`을 `https://api.slotremind.com/app/auth`로 바꾸려면 Caddy가 `/.well-known/apple-app-site-association`을 서빙해야 한다(서버 `deploy/Caddyfile` 한 블록). Associated Domains는 유료 계정. v1.1.
3. **개인정보 처리방침 URL** — App Store 필수. `https://slotremind.com/privacy` 정적 페이지를 VM의 Caddy로 서빙(apex A 레코드 추가 + Caddyfile 블록) 또는 GitHub Pages. 7단계 전에 결정.
4. **위젯의 데이터 공유** — App Group이 유료 계정 항목이라 v1.1에서 캐시 경로를 App Group으로 옮긴다.
5. **iPhone 12 mini 상태** — 방전된 채 오래 둔 기기라 부팅·iOS 업데이트 확인이 먼저. 안 되면 최신 공기계(예정)로.
6. **취소된 평가 표시** — 아젠다는 취소를 뺀다. 다가오는 목록에서 "최근 취소됨"을 알림 이력에서 끌어와 보여 줄지(v1.1).
7. **재로그인으로 교체된 옛 세션** — 일시정지 배너의 재로그인은 새 세션 토큰으로 바꾸기만 하고 옛 세션은 서버에서 만료될 때까지 남는다. `logout`은 부르지 않는다: 옛 토큰으로 보내야 하는데, 그 호출이 401이면 미들웨어가 앱을 로그아웃시킨다. 다른 계정으로 바뀌는 경우(§5.1)도 지금은 데이터 리셋까지만 한다 — A 세션 폐기와 A 기기의 `unregisterDevice`는 6단계에서(서버에 "이 토큰의 세션을 폐기"를 인증 없이 받는 길이 필요한지 그때 정한다).
8. ~~**서버가 길이를 바이트로 센다**~~ — **해결(서버 PR #7, 커밋 4e04837 "Count string limits in characters, not bytes")**: `timetables.go`·`events.go`가 `utf8.RuneCountInString`(코드 포인트)으로 세어 스펙 `maxLength`·앱의 유니코드 스칼라 수와 같다. 앱 쪽은 바뀐 것이 없다.
9. **기기와 서버 시간대가 다르면 종일 일정이 격자에 두 열로 보인다** — 종일 일정의 경계는 서버 시간대(`users.timezone`)의 자정이고(§5.4) 격자는 기기 시간대로 날짜를 자른다(§7). 서버 Asia/Seoul·기기 Europe/Paris(10월)면 10월 7일 하루짜리가 [10월 6일 17:00, 10월 7일 17:00)이 되어 `WeekLayout`이 종일 칩을 6일과 7일 두 열에 놓고, 상세 시트·다가오는 행도 기기 시간대로 "10월 6일 – 7일"/6일로 묶는다(서버가 기기보다 서쪽이면 7일·8일). 편집기는 서버 시간대로 날짜를 읽으므로 "10월 7일"로 바르게 보인다. 4b에서는 고치지 않았다(코드 읽기로 확인, `WeekLayout.init`의 종일 분기). 둘이 다를 때는 어차피 시간대 배너가 떠서 서버 값을 기기로 바꾸길 권하므로 실제로 오래 가는 상태는 아니다. 고친다면 `isAllDay` 항목만 서버 시간대로 날짜를 잘라 넣는 것(`WeekLayout`·`UpcomingSections`·`DetailText`·`WeekText`에 서버 시간대를 전달)인데, 시간대를 "Keep"으로 둔 사용자만 겪는 일이라 폴리시 패스 뒤로 미룬다.
