# slot-reminder-ios

42 평가 슬롯 리마인더의 iOS 앱(SwiftUI, iOS 17+, Swift 6). 서버는 형제 폴더 `../server`(`jihoon42/slot-reminder-server`, 운영 `https://api.slotremind.com/v1`). 설계 문서를 먼저 읽는다.

| 경로 | 내용 |
|---|---|
| `docs/app-ios.md` | 앱 설계 v0.1 — 결정, 구조, 화면, 흐름, 격자, 다국어, 테스트, 계정·키, 구현 순서, 열린 문제 |
| `CLAUDE.md` | Claude Code 세션용 작업 지침(규칙, 명령, 코드 관례) |
| `project.yml` | XcodeGen 정의. `make generate`가 `SlotRemind.xcodeproj`와 `SlotRemind/Info.plist`를 만든다(둘 다 생성물, 커밋하지 않음) |
| `Config/` | `Debug.xcconfig`·`Release.xcconfig`(`API_BASE_URL`), `Local.xcconfig.example`(실기기 서명 팀 → `Local.xcconfig`, 커밋하지 않음) |
| `SlotRemind/` | 앱 소스 — `App`(진입점, 루트 탭 4개), `Features`(화면별 폴더), `Services`(`AppConfiguration` 등), `Model`(도메인 타입, 3단계부터), `Resources`(String Catalog, 에셋) |
| `SlotRemindTests/` | Swift Testing 단위 테스트(순수 함수는 테이블 테스트) |
| `SlotRemindUITests/` | XCUITest 스모크 1개 — 앱이 뜨고 탭 4개가 보인다 |
| `Packages/APIClient/` | 서버 스펙 사본(`openapi.yaml`, 원본 서버 커밋은 `openapi.commit`)에서 swift-openapi-generator 플러그인이 **빌드 때** 클라이언트를 생성(생성물은 커밋하지 않음). `AuthMiddleware`(Bearer 헤더, 인증된 요청의 401 → `SessionExpiredError`), `APIClientFactory` |
| `scripts/sync-spec.sh` | `../server/api/openapi.yaml`을 패키지로 복사하고 서버 커밋 해시를 기록(`make spec`) |
| `.github/workflows/ci.yml` | **PR에서만** 도는 CI(macOS 분은 10배) — xcodegen → swift-format lint → iPhone 16 시뮬레이터 테스트 |
| `.swift-format` | 코드 스타일(들여쓰기 4, 120자, 강제 언래핑 금지) |

## 처음 한 번

1. **Xcode 16.4 이상**(App Store). Command Line Tools만으로는 `xcodebuild`도 시뮬레이터도 없다.
   ```sh
   sudo xcode-select -s /Applications/Xcode.app
   sudo xcodebuild -license accept
   xcodebuild -runFirstLaunch                 # 시뮬레이터 런타임 등 추가 컴포넌트
   xcrun simctl list devices available        # iPhone 16, iPhone SE (3rd generation)이 보여야 한다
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

## 실기기(사용자가 Xcode에서)

`cp Config/Local.xcconfig.example Config/Local.xcconfig` 뒤 Apple ID 개인 팀의 id를 넣으면 무료 계정으로도 설치된다(7일마다 재서명, `docs/app-ios.md` §10). 푸시는 유료 계정이 생기는 6단계부터.

## 상태

- **1단계(골격) — 코드 완료, 시뮬레이터 검증 대기.** `project.yml`(iOS 17, Swift 6, strict concurrency, iPhone 전용), 빈 탭 4개(주간·다가오는·시간표·설정; 설정에는 버전·서버 주소), `Packages/APIClient`(swift-openapi-generator 1.13 / runtime 1.12 / urlsession 1.3, `AuthMiddleware` 테이블 테스트), `scripts/sync-spec.sh`(서버 커밋 `c4463d9`의 스펙 0.1.0, 35 operation), `Makefile`, PR 전용 CI.
- 검증된 것: `xcodegen generate` 성공, `swift build`·`swift test`로 패키지(스펙 생성 + 미들웨어 9건) 통과, 앱 소스와 단위 테스트(18건)를 macOS용으로 컴파일·실행해 통과, `make lint` 통과.
- 남은 것: 이 맥에 Xcode가 없어 `make test`(시뮬레이터 단위·UI 스모크)와 PR CI는 아직 안 돌렸다. Xcode 설치 → `make test` 초록 → PR CI 초록이면 1단계 완료 기준(§11) 충족. 다음은 2단계(세션·로그인).
