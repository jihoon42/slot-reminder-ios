# 출시 런북 — Telecadeta 1.0 (iOS)

작성일: 2026-10-11 · 목표: 2026-10-14 App Store 공개 · **제출 마감: 2026-10-12(월) 낮(KST)**

Apple은 제출의 절반 이상을 24시간 안에, 90%를 48시간 안에 심사한다. 첫 제출은 한 번 반려되는 일이 흔하므로 월요일 낮 제출이 14일 공개의 조건이다. 같은 빌드를 외부 TestFlight에도 올려 두고, 13일까지 심사가 끝나지 않으면 행사(14일)를 이유로 긴급 심사를 요청한다. 해커톤 데모는 어느 경우든 개발 빌드로 할 수 있다.

## 0. 정한 것

| 항목 | 값 |
|---|---|
| 앱 이름 | Telecadeta (홈 화면, 스토어, 42 인트라 앱 이름) |
| 내부 식별자 | 번들 id `com.slotremind.app`, URL 스킴 `slotreminder://`, 저장소 이름은 그대로 |
| API 도메인 | `api.slotremind.com` 유지. 가비아 **자동 연장**. telecadeta.com은 이름만 확보하고 설정은 출시 뒤 |
| 개인정보 처리방침·지원 | `https://api.slotremind.com/privacy`, `/support` — 서버 앱이 직접 서빙한다(서버 `release-prep`; Caddy는 그대로 프록시만). 앱의 설정 → 정보 절에 같은 두 링크 |
| 아이콘 | 정면 입체 픽셀 T — `GS-Hackathon/design/icon/AppIcon-1024.png`(1024, RGB, 알파 없음), 생성 스크립트 `make_icon.py`(iOS 저장소 사본 `scripts/make_icon.py`, README "명령") |
| 판매 | 무료, 대한민국만(EU 거래자 신고 생략), 승인 즉시 자동 출시 |
| 버전 | 1.0.0, 빌드 1부터 |

## 1. 체크리스트

**10/11(일)**
- [ ] (직접) 가비아: slotremind.com 자동 연장 켜기. telecadeta.com 구매는 선택(이름 확보만)
- [ ] (직접) 42 인트라 앱 이름 "42 Slot Reminder (dev)" → "Telecadeta"
- [ ] (직접) 서버 저장소의 `privacy.html`·`support.html`(서버 `release-prep`이 서버 앱에 넣는 자리)의 `[운영자 이름]`·`[연락 이메일]` 채우기(한·영 모두)
- [ ] (CC) iOS `release-prep`, 서버 `release-prep` 두 세션 — §6의 변경 포함
- [ ] (직접) App Store Connect에서 앱 만들기(§2 값)

**10/12(월) 오전 — 낮까지 제출**
- [ ] (직접) 두 PR 머지 → VM에서 `docker compose pull && docker compose up -d` → `/privacy`·`/support`가 열리는지, 데모 로그인이 되는지 확인
- [ ] (직접, VM) `.env`에 `DEMO_ENABLED=true`, `DEMO_CODE=<8자 이상>` → `docker compose run --rm app seed-demo` → `docker compose up -d app`. 심사 기간에는 매일 재시드하는 cron(서버 `docs/deploy.md` §8)
- [ ] (직접) Xcode: Archive → Distribute App → App Store Connect 업로드 → 처리 대기(10~30분) → TestFlight 내부 테스트로 내 폰에 설치 → **실제 푸시 1건 확인**(TestFlight는 production APNs)
- [ ] (직접) 스크린숏(§4)
- [ ] (직접) §2 입력 마무리 → 심사 제출 + 같은 빌드를 외부 TestFlight 그룹에 추가(베타 심사)

**10/13(화)**
- [ ] 심사 메시지 확인·답변. 아직 대기 중이면 긴급 심사 요청(행사와 날짜, 앱과의 관계를 적는다)

**10/14(수)**
- [ ] 승인되면 자동 공개. 아니면 TestFlight 공개 링크로 대신한다

**1.0.0 (2) — 알림 탭 크래시 수정(2026-10-16, 브랜치 `fix-notification-main-actor` → `release/1.0`)**
- 1.0.0 (1)은 백그라운드에서 알림을 탭하면 죽었다(`docs/app-ios.md` §5.3-9). 빌드 번호만 2(`project.yml` `CURRENT_PROJECT_VERSION`), 버전은 1.0.0 그대로
- [ ] (직접) PR 머지 → Archive → 업로드 → 내부 TestFlight에서 README "실제 로그인 확인" 13대로 확인 → 외부 TestFlight 그룹에 빌드 2 추가. 심사가 반려되면 빌드 2로 재제출

## 2. App Store Connect 입력값

**앱 정보**
- 이름: `Telecadeta`
- 부제: (ko) `평가 슬롯과 일정을 한눈에` · (en) `Peer-eval slots at a glance`
- 번들 id `com.slotremind.app` · SKU `telecadeta-ios` · 기본 언어 한국어(영어 현지화 추가)
- 카테고리: 생산성(주), 교육(부)
- 저작권: `© 2026 Jihoon Kim`
- 연령 등급: 설문 전부 "없음"
- 가격 무료 · 판매 국가 대한민국

**버전 1.0.0**
- 프로모션 텍스트(ko): `평가가 잡히면 바로 알려 드려요. 열어 둔 슬롯과 다가오는 평가, 내 시간표를 한 화면에서 봅니다.`
- 프로모션 텍스트(en): `Know the moment an evaluation is booked. Your open slots, upcoming evaluations and timetable on one screen.`
- 설명(ko):

```
Telecadeta는 42 교육 과정의 카뎃을 위한 일정 앱입니다. 인트라를 열지 않아도, 클러스터에 있지 않아도 내 평가 일정을 놓치지 않게 돕습니다.

• 주간 격자: 열어 둔 평가 슬롯, 잡힌 평가, 반복 일정과 개인 일정을 한 화면에
• 알림: 평가가 잡히거나 취소되면 바로, 평가가 시작되기 전에 미리, 아직 예약되지 않은 슬롯도 미리
• 겹침 표시: 평가나 슬롯이 내 일정과 겹치면 표시하고 알려 줍니다
• 다가오는 일정: 앞으로의 평가와 슬롯을 시간순으로
• 캘린더 구독: iPhone 캘린더나 Google 캘린더에 구독 주소로 연결

42 계정으로 로그인합니다. 슬롯을 열고 닫는 일은 인트라에서 하고, 앱은 그 상태를 보여 주고 알려 줍니다.

Telecadeta는 42와 공식적인 관계가 없는 개인 프로젝트입니다.
```

- 설명(en):

```
Telecadeta is a schedule app for cadets of the 42 coding schools. It keeps your evaluation schedule in view without opening the intranet, even when you are away from the cluster.

• Week grid: your open evaluation slots, booked evaluations, weekly events and personal events on one screen
• Reminders: the moment an evaluation is booked or cancelled, before it starts, and before an open slot nobody has booked yet
• Clashes: evaluations or slots that overlap your own schedule are marked and announced
• Upcoming: your next evaluations and slots in order
• Calendar feed: subscribe from the iPhone Calendar or Google Calendar

Sign in with your 42 account. You open and close slots on the intranet; the app shows their state and reminds you.

Telecadeta is a personal project and is not affiliated with or endorsed by 42.
```

- 키워드(ko): `평가,슬롯,피어평가,동료평가,시간표,일정,알림,카뎃,클러스터,캘린더,코딩`
- 키워드(en): `peer evaluation,evaluation slots,cadet,timetable,schedule,reminder,calendar,coding school`
- 이름·부제·키워드에는 '42'를 넣지 않는다(상표). 설명에서 대상과 무관 문구로만 쓴다.
- 지원 URL `https://api.slotremind.com/support` · 개인정보 처리방침 URL `https://api.slotremind.com/privacy` · 마케팅 URL 비움

**앱 심사 정보**
- 로그인 필요: 예. 사용자 이름 `reviewer`(필드가 필수라서 넣는 값), 암호 `<DEMO_CODE>`
- 연락처(이름·전화·이메일): 직접
- 노트: §3

**앱 개인정보(App Privacy)** — 데이터 수집 "예", 추적 "아니요". 아래 항목은 모두 "사용자와 연결됨", 목적은 "앱 기능"만.
- 연락처 정보 → 이름(42 표시 이름)
- 사용자 콘텐츠 → 기타 사용자 콘텐츠(시간표, 일정, 메모)
- 식별자 → 사용자 ID(42 사용자 ID·로그인), 기기 ID(설치 식별자·푸시 토큰 — 보수적으로 신고)
- 기타 데이터 → 42 평가·슬롯 일정과 결과
- 진단·사용 데이터·위치·연락처 목록 등은 없음. 서버 접속 IP는 장애 대응 기록에만 남는다(보수적으로 가려면 진단 → 기타 진단 데이터로 신고)

**수출 규정**: Info.plist에 `ITSAppUsesNonExemptEncryption = NO`가 있어 업로드 때 묻지 않는다.

## 3. 리뷰 노트(그대로 붙여 넣기, `<DEMO_CODE>`만 바꾼다)

```
Telecadeta is a schedule app for students of the 42 coding schools ("cadets"). It shows the peer-evaluation slots a student opened on the school's intranet and the evaluations booked on them next to the student's own weekly timetable, and it sends reminders before evaluations and when a booking is made or cancelled.

Sign-in: users sign in with their existing 42 school account on the school's OAuth page (an education account, Guideline 4.8). Reviewers cannot get a 42 account, so we provide a demo account:
1. On the sign-in screen, tap "Reviewer login" below "Log in with 42".
2. Enter the access code: <DEMO_CODE>
The demo account opens with sample evaluations, open slots and a timetable placed around today's date. It does not connect to 42, and its data is reset every day.

Account deletion: Settings > Delete account. For real users this deletes the account and its data at once. On the shared demo account it resets the demo data instead, so later reviews still work.

Push notifications are optional; the app works without them. Slots are opened and closed on the school's intranet; the app only reads them.

Privacy policy: https://api.slotremind.com/privacy
The app is a personal project and is not affiliated with or endorsed by 42.
```

## 4. 스크린숏

- 크기: 1179×2556 또는 1206×2622(세로, Dynamic Island 중간 크기) — iPhone 16 또는 17 시뮬레이터 그대로. 최소 1장, 4~5장 권장. 알파 없는 PNG.
- 계정: `seed-demo` 직후의 데모 계정. 상태 표시줄 고정: `xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100`
- 촬영: `xcrun simctl io booted screenshot 01-week.png`
- 장면: ① 평가·슬롯·시간표가 같이 보이는 주간 격자 ② 다가오는 탭 ③ 평가 상세 시트 ④ 시간표 편집 ⑤ 설정(알림 시점, 캘린더 구독)

## 5. 출시 뒤로 미룬 것

- telecadeta.com: 페이지를 옮기고 `/privacy`·`/support`는 서버에서 리디렉트(앱 업데이트 불필요)
- 평가 원문(`evaluations.raw`) 최소화 — 코멘트·피드백 필드는 저장하지 않기
- Caddy 접속 기록에서 캘린더 피드 경로(토큰) 가리기
- 아이콘: Icon Composer 레이어(다크·틴트), Android 세트와 알림 실루엣, 실행 화면·로그인 워드마크(Neo둥근모 검토)
- 42 API: 앱당 시간당 1,200회 한도 상향 문의(사용자 50~100명부터 닿는다), 이용 약관 확인
- 7단계 나머지(문구 검수, Dynamic Type, VoiceOver), Android 출시, universal link(소형 위젯은 1.1에 들어갔다 — §7)

## 6. 이 문서와 페이지의 문장이 기대는 변경 — 두 PR이 운영에 배포된 뒤에 페이지를 열고 제출한다

| 문장 | 필요한 변경 |
|---|---|
| privacy 3항 "백업 … 최근 8주분" | 서버: `deploy/fetch-backup.sh`가 맥 쪽 사본을 최근 8개만 남김 |
| privacy 4항 "참여자가 없는 평가 기록과 쓰이지 않는 42 프로필 정보는 하루 안에 지워진다" | 서버: 매일 정리 작업에 고아 평가·`intra_users` 삭제 |
| 리뷰 노트 "On the shared demo account it resets the demo data" | 서버: 데모의 `deleteMe`를 재시드로. iOS: 데모에서도 삭제 버튼 표시(`app-ios.md` §12-10) |
| support "앱의 설정 → 계정 삭제", 리뷰 노트의 "Reviewer login"·"Log in with 42" | 현재 앱 문구 그대로(바꾸면 여기도 고친다) |

## 7. 1.1.0 — 홈 탭·소형 위젯 (2026-10-17 작성, 제출은 사용자)

`main`의 1.1 줄. 버전 **1.1.0 (3)**(`project.yml`의 `MARKETING_VERSION`·`CURRENT_PROJECT_VERSION`; 빌드 2는 1.0.0 (2)가 썼으므로 2026-10-18에 3으로 올렸다). 들어간 것: **홈 탭**(첫 탭 — 이번 달 로그타임을 하루 상한·기준치 40/80에 견줘, 신청한 시험과 겹치는 일정·시험 중 열린 슬롯, `app-ios.md` §4 "홈"), **홈 화면 소형 위젯**(다음 평가 / 열린 슬롯 요약 / 로그인 필요, §4.1), 시험 알림 셋(리마인더·충돌·시험 중 열린 슬롯)과 알림 이력의 모르는 종류 행, 1.0.0 (2)의 알림 탭 크래시 수정(빌드 2를 따로 올리지 않았다면 이 버전이 그 수정의 첫 배포), `design.md` §10의 1.1 손질(브랜치 `polish-1.1`: 위젯 안심 상태 "All clear", 위젯 부제 두 줄, 홈 기준치 행 구분선, 기준치를 다 넘긴 뒤의 남은 날 줄).

**제출 전에(직접)**
- [ ] 서버: `origin/main`(527211e 이후 — `GET /me/logtime`·`GET /me/exams`·시험 알림)이 운영에 배포돼 있고, 데모 계정에 로그타임·시험 시드와 `.env`의 데모 캠퍼스 기준치·상한(`docs/app-ios.md` §12-15)이 있는지 — 심사자는 홈 탭에서 두 절을 봐야 한다(비면 "Nothing here yet" 한 줄만 보인다)
- [ ] Xcode: 두 타깃(SlotRemind·SlotRemindWidget)의 App Groups(README "실기기") → Archive → 업로드 → 내부 TestFlight에서 README "실제 로그인 확인" 14(홈 탭)와 위젯(홈 화면에 추가 → 세 상태 → 탭하면 주간 탭)을 확인
- [ ] App Store Connect: 버전 1.1.0 만들기 → "이 버전의 새로운 기능"에 아래 문구(ko·en) → 리뷰 노트(§3)에 아래 한 단락을 "Push notifications are optional" 문단 앞에 덧붙이기 → 스크린숏은 1.0의 다섯 장면에 ⑥ 홈 탭, ⑦ 홈 화면의 위젯을 더할지(선택; 크기·상태 표시줄은 §4) → App Privacy는 종류 그대로(로그타임·시험은 "기타 데이터"에 든다 — 설명을 "42 평가·슬롯·로그타임·시험 일정과 결과"로 고친다)

**이 버전의 새로운 기능(ko)**

```
홈 탭이 새로 생겼어요. 이번 달 로그타임을 하루 상한과 기준치에 견주어 보여 주고, 신청한 시험과 그 시간에 겹치는 일정, 열어 둔 슬롯을 알려 줍니다.
홈 화면 위젯을 더했어요. 다음 평가, 또는 열어 둔 슬롯을 앱을 열지 않고도 봅니다.
시험 알림: 시험 전에 미리, 시험과 겹치는 일정이 있을 때, 시험 시간에 슬롯이 열려 있을 때 알려 줍니다.
알림을 탭하면 앱이 꺼지던 문제를 고쳤어요.
```

**What's New in This Version (en)**

```
New Home tab: this month's logtime against the daily cap and the campus marks, and the exams you are registered for, with the events that overlap them and the slots you left open during them.
New home-screen widget: your next evaluation, or the slots you left open, without opening the app.
Exam reminders: before an exam, when an event overlaps it, and when a slot is open during it.
Fixed a crash when tapping a notification.
```

**리뷰 노트에 덧붙일 단락(§3의 노트에서 "Push notifications are optional" 문단 앞; 그대로 붙여 넣기)**

```
New in 1.1: the Home tab (the first tab) shows the demo account's monthly logtime and the exams it is registered for (sample data, reset daily), and a small home-screen widget shows the next evaluation or the open slots. To see the widget, sign in first, then add "Telecadeta" from the home screen's widget gallery; it only reads what the app saved on the device and makes no network requests of its own.
```
