# Changelog

This changelog starts with v0.8.0, the first release of this fork.

## v1.1.6

### New Features

- **Accounts**의 Codex 계정 상세에서 만료 5분 전 초기화권 자동 사용 설정 가능.
  계정별 기본값은 꺼짐.
  사용 직전에 계정과 초기화권을 다시 확인하고, 사용 결과가 불분명하면 해당 계정의 자동 사용 일시 중지.
  [#370](https://github.com/kimchanhyung98/egasu/pull/370) · [#371](https://github.com/kimchanhyung98/egasu/pull/371) by @kimchanhyung98

### Chores

- 오프라인 가격표에 모델 2개를 추가하고 기존 모델 10개의 요율 갱신.
  [#369](https://github.com/kimchanhyung98/egasu/pull/369) by @kimchanhyung98

### Changelog

**Full Changelog**: [v1.1.5...v1.1.6](https://github.com/kimchanhyung98/egasu/compare/695b91ea2abbec2dac81c477fde99964c321b22e...e17247851363009a86aede287fd1ff32c064f57d)

## v1.1.5

### New Features

- 웹사이트 앱 미리보기에서 Claude의 초기화권 수량과 만료 시각을 종류별로 표시.
  만료일을 알 수 없는 초기화권은 수량과 함께 **만료일 미확인**으로 표시.
  [#363](https://github.com/kimchanhyung98/egasu/pull/363) by @kimchanhyung98

### Bug Fixes

- 앱과 가격표 게시 단계에서 음수 단가와 0 이하의 Fast 배율 등 잘못된 가격 정보 거부.
  [#362](https://github.com/kimchanhyung98/egasu/pull/362) by @kimchanhyung98
- 웹사이트의 Codex 초기화권 예시에서 남은 시간과 일본어 수량 표기를 수정.
  Antigravity의 보관 수량은 사용 가능 수량과 구분.
  미리보기의 자동 업데이트 확인은 기본으로 끄고 브라우저에 저장된 선택은 유지.
  [#363](https://github.com/kimchanhyung98/egasu/pull/363) by @kimchanhyung98
- 다른 폴더에서 개발 스크립트를 실행해도 스크립트가 있는 저장소의 Swift 패키지 빌드.
  [#364](https://github.com/kimchanhyung98/egasu/pull/364) by @kimchanhyung98

### Chores

- 익명 사용량 공유를 켜면 PostHog 이벤트 전송에도 앱의 프록시 설정이 적용됨을 문서에 명시.
  [#365](https://github.com/kimchanhyung98/egasu/pull/365) by @kimchanhyung98

### Changelog

**Full Changelog**: [v1.1.4...v1.1.5](https://github.com/kimchanhyung98/egasu/compare/7c7c878c9a3b2d85af5526a5ec6934ee83e35add...924e7bb7c7dfce9f3f33867682ed1aa8ddbdc5d1)

## v1.1.4

### Bug Fixes

- Devin에서 같은 요청에 미래 시각의 기록이 있어도 현재까지 확인된 사용량은 집계에 반영.
  로컬 사용 내역 파일이 조회 기간보다 오래된 파일로 바뀌면 교체 전 기록은 집계에서 제외.
  대소문자만 다른 모델 이름은 같은 날의 사용량으로 합산.
  [#359](https://github.com/kimchanhyung98/egasu/pull/359) by @kimchanhyung98
- 다른 Mac에만 등록한 계정의 기기별 지출도 합산하고 계정 전체 사용액의 중복 합산 방지.
  차트와 상세 화면에 앱 언어로 데이터 출처와 합산 여부 표시.
  [#359](https://github.com/kimchanhyung98/egasu/pull/359) by @kimchanhyung98
- 시스템 시계를 되돌리면 현재보다 늦은 시각에 저장된 사용량을 다시 조회.
  새로 고침을 시작할 때 확인 시각이 미래이거나 15분 이상 지난 장애 표시 제거.
  서버가 지정한 재시도 대기 시간은 유지.
  [#361](https://github.com/kimchanhyung98/egasu/pull/361) by @kimchanhyung98
- 로컬 API에서 한도가 0이거나 비율을 유한한 숫자로 계산할 수 없는 경우 사용률만 생략.
  [#361](https://github.com/kimchanhyung98/egasu/pull/361) by @kimchanhyung98
- 데스크톱 위젯에서 값과 상세 정보가 모두 없는 지표는 건너뛰고 실제 사용량이 0인 지표는 표시.
  [#360](https://github.com/kimchanhyung98/egasu/pull/360) by @kimchanhyung98

### Changelog

**Full Changelog**: [v1.1.3...v1.1.4](https://github.com/kimchanhyung98/egasu/compare/6b1547515e1a4b727452502dfdba5deae1209b53...e24ed424e168c9c3f63a8e821d28a412f0767ed2)

## v1.1.3

### New Features

- OpenRouter 키 한도에 다음 초기화 시각 표시.
  키 자체의 초기화 시각이 없으면 일간·주간·월간 주기를 기준으로 계산.
  잔액 조회만 인증 오류로 실패한 경우에도 확인된 사용액 유지.
  [#357](https://github.com/kimchanhyung98/egasu/pull/357) by @kimchanhyung98

### Bug Fixes

- Copilot의 크레딧·채팅·코드 완성 한도에 각 지표의 초기화 시각을 우선 적용.
  Cursor 추가 사용량은 상한과 월간 주기를 확인한 경우에만 초기화 알림 예약.
  [#357](https://github.com/kimchanhyung98/egasu/pull/357) by @kimchanhyung98
- 구독 타이머의 메시지 전송 상한에 도달한 계정은 앱을 다시 열어도 경고 표시.
  Claude에서 미래 초기화 시각을 확인하면 최근 5시간의 전송 기록은 유지하고 경고 해제.
  [#358](https://github.com/kimchanhyung98/egasu/pull/358) by @kimchanhyung98

### Changelog

**Full Changelog**: [v1.1.2...v1.1.3](https://github.com/kimchanhyung98/egasu/compare/28f2760094946b0ce71103cdc62844df0868c67c...73fa8c5ce20413ea244a02cdbd540cad6ab5fc20)

## v1.1.2

### New Features

- Claude Code·Codex·Grok·Kimi에서 직접 다시 로그인해야 하는 계정은 토큰 만료 48시간 전과 12시간 전부터 **확인 필요**와 계정 상세에 표시.
  외부 로그인이 필요한 경우 계정 상세에서 다시 로그인할 CLI 안내.
  닫은 안내는 앱을 다시 열어도 같은 계정의 같은 만료 시각과 단계에서 다시 표시되지 않음.
  [#354](https://github.com/kimchanhyung98/egasu/pull/354) by @kimchanhyung98
- 계정 상세 상단에서 사용량 조회 실패 사유 확인 가능.
  Claude·Codex 등록 계정에는 필요한 경우 다시 로그인하거나 Keychain 접근을 승인할 수 있는 버튼 표시.
  상태 행을 펼쳐 로그인·전환·삭제 실패 사유 확인 가능.
  [#356](https://github.com/kimchanhyung98/egasu/pull/356) by @kimchanhyung98

### Bug Fixes

- Claude·Codex에서 갱신 응답의 액세스 토큰이 비어 있으면 기존 로그인 유지.
  새 갱신 토큰이나 Codex ID 토큰이 비어 있으면 해당 토큰의 기존 값 유지.
  [#355](https://github.com/kimchanhyung98/egasu/pull/355) by @kimchanhyung98
- Codex 계정 전환 시 같은 워크스페이스의 다른 사용자 인증을 덮어쓰지 않도록 보호.
  전환이나 선택 저장이 실패하면 이전 상태로 복원을 시도하고 CLI가 그사이 저장한 로그인은 유지.
  소프트 한도 검사는 현재 로그인으로 한도를 다시 조회.
  [#355](https://github.com/kimchanhyung98/egasu/pull/355) by @kimchanhyung98

### Changelog

**Full Changelog**: [v1.1.1...v1.1.2](https://github.com/kimchanhyung98/egasu/compare/76824f6a809d377a94a5bcdae1e44bf927c6cf88...ef17e7848e0f4e35e2991e76985ae6fdf9e97895)

## v1.1.1

### New Features

- Claude가 제공하는 초기화권의 종류·수량·만료 시각을 읽기 전용으로 표시.
  초기화권 사용은 Claude에서 진행.
  로그아웃 또는 계정 변경이 확인되면 해당 카드의 이전 알림 예약 해제.
  [#351](https://github.com/kimchanhyung98/egasu/pull/351) by @kimchanhyung98
- Claude와 Antigravity의 초기화권 만료 알림 추가.
  **설정 → 알림**에서 각 프로바이더의 알림을 켜면 만료 시각 24시간 전과 12시간 전 중 아직 지나지 않은 시각에 알림 예약.
  같은 시각에 만료되는 초기화권은 하나의 알림으로 묶어 안내.
  Claude는 계정·조직별로 예약하고 Antigravity는 현재 카드만 대상.
  웹사이트 앱 미리보기에서도 세 프로바이더의 만료 알림을 개별 설정 가능.
  [#353](https://github.com/kimchanhyung98/egasu/pull/353) by @kimchanhyung98
- 사이트의 앱 미리보기에 Antigravity 초기화 예측과 보관 초기화권 추가.
  미리보기의 앱 버전은 업데이트 피드에서 확인.
  [#346](https://github.com/kimchanhyung98/egasu/pull/346) by @kimchanhyung98 · [#347](https://github.com/kimchanhyung98/egasu/pull/347) by @kimchanhyung98

### Bug Fixes

- Antigravity 초기화권 사용 직전에 로그인·조회 출처·수량을 다시 확인하고, 사용이 확인되면 남은 수량을 화면에 반영.
  응답을 확인하지 못하면 같은 앱 실행 중에는 원래 출처와 요청 ID로만 재시도.
  [#349](https://github.com/kimchanhyung98/egasu/pull/349) by @kimchanhyung98
- Codex 초기화권의 유효 목록이 서버 보유 수량보다 길면 사용 보류.
  상태 형식이 잘못됐거나 선택한 ID가 비어 있거나 중복되면 요청 중단.
  새 요청을 보내기 직전에 만료 여부를 다시 확인.
  응답을 받지 못해 같은 팝오버에서 같은 만료 시각으로 재시도하면 기존 초기화권과 요청 ID 사용.
  [#352](https://github.com/kimchanhyung98/egasu/pull/352) by @kimchanhyung98
- Claude·Codex·Antigravity 초기화권이 만료되면 다음 조회 전에도 대시보드·메뉴 막대·CLI·로컬 API의 보유 수량에서 제외.
  [#352](https://github.com/kimchanhyung98/egasu/pull/352) by @kimchanhyung98
- Codex 계정 전환 시 파일 기반 인증 사용.
  [#348](https://github.com/kimchanhyung98/egasu/pull/348) by @kimchanhyung98
- GPT-6.3 Astra와 Healthcare의 장문 요청 비용, Astra의 Fast 비용과 GLM-5.4의 캐시 읽기 비용 추정 수정.
  [#350](https://github.com/kimchanhyung98/egasu/pull/350) by @kimchanhyung98

### Chores

- 기존 모델을 유지하고 번들 가격표에 LiteLLM 모델 114개와 models.dev 모델 111개 추가.
  [#350](https://github.com/kimchanhyung98/egasu/pull/350) by @kimchanhyung98
- 사이트 배포 시 별도 체크포인트 브랜치를 사용하지 않도록 Pages 게시 절차 변경.
  [656674c](https://github.com/kimchanhyung98/egasu/commit/656674c4161dcde9231a88e12fa2821e8c9e5d30) by @kimchanhyung98

### Changelog

**Full Changelog**: [v1.1.0...v1.1.1](https://github.com/kimchanhyung98/egasu/compare/5caa42b9ce6798fe88538a7cb72247f61e4569c9...1270340f557bb8d85337a6e4258db3163a10dcd7)

## v1.1.0

v1.0.0 이후의 Antigravity 기능 추가, 버그 수정, 성능 개선, 사이트 개편 포함.

### New Features

- Antigravity에 [agyresets.com](https://agyresets.com/) 공개 API 기반 **Reset Watch** 지표 추가.
  API가 확률을 제공하지 않아 활성 watch 단계와 리셋 예정 정보를 고정 확률로 변환해 표시.
  **Antigravity Reset Watch** 알림 추가, 기본 꺼짐.
  [#339](https://github.com/kimchanhyung98/egasu/pull/339) by @kimchanhyung98
- Antigravity의 보관된 초기화권을 **Banked Resets** 지표로 표시하고 팝오버에서 확인 후 사용 지원.
  표시한 응답의 출처에서만 사용 요청하고, 요청 직전 사용 가능 여부를 다시 확인.
  공식 문서에 없는 기능이며 실제 초기화권 보유 계정으로 검증하지 않음.
  [#340](https://github.com/kimchanhyung98/egasu/pull/340) by @kimchanhyung98
- 사이트 랜딩 페이지를 실제 앱 미리보기 중심으로 개편.
  섹션 단위 이동 대신 일반 스크롤 사용.
  DMG 다운로드와 최신 릴리스 버튼 제공, Inter·Roboto Mono 글꼴 자체 호스팅.
  [#334](https://github.com/kimchanhyung98/egasu/pull/334) by @kimchanhyung98

### Bug Fixes

- 계정 전환 중 Claude·Codex의 새 자동·수동 사용량 조회 보류.
  선택 계정을 확인하는 후속 조회는 진행하고, 전환 중 시작된 타이머 후속 조회는 재시도 없이 생략.
  [#325](https://github.com/kimchanhyung98/egasu/pull/325) by @kimchanhyung98
- Grok·Antigravity·OpenCode 로컬 사용 내역에서 조회 시각 이후의 기록 제외.
  [#326](https://github.com/kimchanhyung98/egasu/pull/326) by @kimchanhyung98
- 공개 가격 카탈로그의 같은 모델은 번들·캐시 중 최근에 취득·재검증한 단가 사용.
  [#327](https://github.com/kimchanhyung98/egasu/pull/327) by @kimchanhyung98
- Codex 초기화권 상세를 클릭이나 Space로 열면 키보드로 **Use**와 확인 버튼 선택 가능.
  [#328](https://github.com/kimchanhyung98/egasu/pull/328) by @kimchanhyung98
- 앱이 종료돼도 데스크톱 위젯의 Reset Watch 예측이 유효 기한에 만료.
  리셋 예정 정보는 예정 시각 이후 2시간 유예 적용.
  [#329](https://github.com/kimchanhyung98/egasu/pull/329) by @kimchanhyung98
- 사이트 기능 투어의 선택되지 않은 탭과 설명 문구 대비를 WCAG AA 기준(4.5:1) 이상으로 조정.
  [#343](https://github.com/kimchanhyung98/egasu/pull/343) by @kimchanhyung98
- 예전 켜진 지표 목록 형식에서 업데이트한 레이아웃에도 Codex Reset Watch 표시.
  이전 후 직접 숨긴 설정은 유지.
  [#345](https://github.com/kimchanhyung98/egasu/pull/345) by @kimchanhyung98

### Chores

- 사용 기록의 진단 집계, 중복 제거 입력, Hermes 세션 행, Cursor 모델 표시 이름 처리 성능 개선.
  [#330](https://github.com/kimchanhyung98/egasu/pull/330) · [#331](https://github.com/kimchanhyung98/egasu/pull/331) · [#332](https://github.com/kimchanhyung98/egasu/pull/332) · [#333](https://github.com/kimchanhyung98/egasu/pull/333) by @kimchanhyung98
- 첫 실행·오프라인 비용 추정용 LiteLLM·models.dev 번들 가격표 갱신.
  Z.ai GLM-5.4 공식 단가 반영, 과거 모델 항목 보존.
  [#338](https://github.com/kimchanhyung98/egasu/pull/338) · [#344](https://github.com/kimchanhyung98/egasu/pull/344) by @kimchanhyung98
- 사이트 CI 검증 시간 제한 조정.
  PR 제목·라벨 검사를 `pull_request` 이벤트로 실행.
  [#324](https://github.com/kimchanhyung98/egasu/pull/324) · [a9d9cf3](https://github.com/kimchanhyung98/egasu/commit/a9d9cf3566b41960ecd5becd96aa9b9605ac0733) by @kimchanhyung98
- README의 Antigravity 소개에 Reset Watch·Banked Resets 추가.
  [#341](https://github.com/kimchanhyung98/egasu/pull/341) by @kimchanhyung98
- Codex 문서의 Reset Watch 기본 표시 설명 수정.
  [#342](https://github.com/kimchanhyung98/egasu/pull/342) by @kimchanhyung98
- PostHog·Astro·Playwright 의존성 갱신.
  [#335](https://github.com/kimchanhyung98/egasu/pull/335) · [#336](https://github.com/kimchanhyung98/egasu/pull/336) · [#337](https://github.com/kimchanhyung98/egasu/pull/337) by @dependabot

---

### Changelog

**Full Changelog**: [v1.0.0...v1.1.0](https://github.com/kimchanhyung98/egasu/compare/9f6ef25a32bf47c72ef37b1785046c01f8aa5327...7632f0ac6daf3c00e12c59eddedfd11d05d6d2cd)

## v1.0.0

OpenUsage 이후 첫 정식 egasu 릴리스.
마지막 정식 v0.14.3 이후의 변경 포함.

### New Features

- 표시 설정에 패널과 내용을 125%로 확대하는 옵션 추가.
  대시보드·계정·설정에 즉시 적용하고 앱 재실행 후에도 선택 유지.
  사이트 미리보기에서도 동일한 확대 지원.
  [#319](https://github.com/kimchanhyung98/egasu/pull/319) by @kimchanhyung98
- macOS 데스크톱에 Priority·All Usage 위젯 추가.
  위젯별 계정·지표 선택과 소형·중형·대형 표시 지원.
  [#263](https://github.com/kimchanhyung98/egasu/pull/263) by @kimchanhyung98
- DeepSeek의 통화별 잔액, OpenAI API의 조직·프로젝트별 비용, QwenCloud 개인 구독의 크레딧 사용률 조회 추가.
  [#274](https://github.com/kimchanhyung98/egasu/pull/274) · [#276](https://github.com/kimchanhyung98/egasu/pull/276) · [#277](https://github.com/kimchanhyung98/egasu/pull/277) by @kimchanhyung98
- All Usage에 Minimal·Cards 화면과 지출 상세 추가.
  대시보드 공유 지원.
  [#188](https://github.com/kimchanhyung98/egasu/pull/188) · [#190](https://github.com/kimchanhyung98/egasu/pull/190) by @kimchanhyung98
- Priority의 고정·한도 조건으로 메뉴 막대 지표 선택.
  지표명·계정명·초기화 카운트다운 표시 설정 추가.
  [#185](https://github.com/kimchanhyung98/egasu/pull/185) · [#189](https://github.com/kimchanhyung98/egasu/pull/189) · [#272](https://github.com/kimchanhyung98/egasu/pull/272) · [#273](https://github.com/kimchanhyung98/egasu/pull/273) by @kimchanhyung98
- 대시보드 패널 안에서 계정 목록·상세·추가·전환 관리.
  설정을 기능별 탭으로 정리.
  [#186](https://github.com/kimchanhyung98/egasu/pull/186) · [#192](https://github.com/kimchanhyung98/egasu/pull/192) by @kimchanhyung98
- 격리된 CLI로 구독 세션을 시작하는 타이머와 전역 자동 시작 설정 추가.
  [#183](https://github.com/kimchanhyung98/egasu/pull/183) · [#262](https://github.com/kimchanhyung98/egasu/pull/262) by @kimchanhyung98
- Claude·Codex·Cursor 한도 회복 및 주간·월간 초기화 알림 추가.
  Codex 초기화권 만료 알림과 계정명 표시 지원.
  [#224](https://github.com/kimchanhyung98/egasu/pull/224) · [#278](https://github.com/kimchanhyung98/egasu/pull/278) · [#279](https://github.com/kimchanhyung98/egasu/pull/279) · [#133](https://github.com/kimchanhyung98/egasu/pull/133) by @kimchanhyung98
- Codex Business 개인 크레딧 한도와 사용률 표시.
  초기화권의 만료 시각별 수량과 Flex 잔액 처리 보완.
  [#221](https://github.com/kimchanhyung98/egasu/pull/221) · [#232](https://github.com/kimchanhyung98/egasu/pull/232) · [#243](https://github.com/kimchanhyung98/egasu/pull/243) · [#255](https://github.com/kimchanhyung98/egasu/pull/255) by @kimchanhyung98
- Cursor 서버의 사용 이벤트와 통합 계정 한도·선불 잔액·추가 지출 표시.
  개인·팀의 지출과 한도를 같은 범위로 계산.
  [#180](https://github.com/kimchanhyung98/egasu/pull/180) · [#220](https://github.com/kimchanhyung98/egasu/pull/220) · [#250](https://github.com/kimchanhyung98/egasu/pull/250) by @kimchanhyung98
- Kimi CLI의 공식 서버·OAuth·API 키 인증과 Total Usage·Extra Usage·Extra Balance 지원.
  서버가 제공한 세션 초기화 시각 표시.
  [#178](https://github.com/kimchanhyung98/egasu/pull/178) · [#214](https://github.com/kimchanhyung98/egasu/pull/214) by @kimchanhyung98
- OpenCode Go의 세션·주간·월간 사용률과 초기화 시각 조회.
  인증 출처와 키 변경을 반영해 이전 한도 응답 제외.
  [#223](https://github.com/kimchanhyung98/egasu/pull/223) by @kimchanhyung98
- Z.ai·Kimi·Devin의 로컬 토큰·추정 비용 통계와 Kiro의 크레딧 환산 비용·토큰 추정 통계 추가.
  [#140](https://github.com/kimchanhyung98/egasu/pull/140) · [#141](https://github.com/kimchanhyung98/egasu/pull/141) · [#142](https://github.com/kimchanhyung98/egasu/pull/142) · [#143](https://github.com/kimchanhyung98/egasu/pull/143) by @kimchanhyung98
- Gemini CLI·Qwen CLI·OpenClaw·Hermes Agent·DeepSeek Harness·Kilo Code·Kilo CLI·Junie 등 로컬 사용 기록 수집 확대.
  [#155](https://github.com/kimchanhyung98/egasu/pull/155) · [#158](https://github.com/kimchanhyung98/egasu/pull/158) · [#159](https://github.com/kimchanhyung98/egasu/pull/159) · [#160](https://github.com/kimchanhyung98/egasu/pull/160) by @kimchanhyung98
- Beta Updates를 켰을 때 실험실에서 Soft Limit과 Terminal Helper 관리.
  한도 확인 후 CLI 시작 명령과 Claude·Codex 계정 전환 추천 제공.
  [#208](https://github.com/kimchanhyung98/egasu/pull/208) · [#210](https://github.com/kimchanhyung98/egasu/pull/210) · [#241](https://github.com/kimchanhyung98/egasu/pull/241) · [#245](https://github.com/kimchanhyung98/egasu/pull/245) · [#247](https://github.com/kimchanhyung98/egasu/pull/247) by @kimchanhyung98
- 사이트의 대시보드·계정·설정 미리보기 확대.
  Spotlight 색인 후 openusage·usage 이름으로 egasu 검색 지원.
  [#193](https://github.com/kimchanhyung98/egasu/pull/193) · [#194](https://github.com/kimchanhyung98/egasu/pull/194) · [#216](https://github.com/kimchanhyung98/egasu/pull/216) by @kimchanhyung98
- 사이트 로고의 egasu→usage 애니메이션 추가.
  [90a9bea](https://github.com/kimchanhyung98/egasu/commit/90a9bea377b75120a90cb3ee6f9e55db091e5a6b) by @kimchanhyung98
- 사이트에서 AI 코딩 도구용 기여 프롬프트 복사 지원.
  모바일·키보드 접근과 직접 PR 제출 안내 제공.
  [#317](https://github.com/kimchanhyung98/egasu/pull/317) by @kimchanhyung98

### Bug Fixes

- Claude 토큰 갱신·사용량·프로필 요청의 리디렉션을 차단해 인증정보 재전송 방지.
  [#320](https://github.com/kimchanhyung98/egasu/pull/320) by @kimchanhyung98
- Kimi의 지원 범위를 벗어난 한도 기간 응답을 조회 오류로 처리해 앱 종료 방지.
  [#321](https://github.com/kimchanhyung98/egasu/pull/321) by @kimchanhyung98
- 기기를 식별할 수 없는 iCloud 이력 사본의 읽기 실패 시 새 파일 저장 보류.
  첫 로컬 수집 전에도 기존 이력 보존.
  [#322](https://github.com/kimchanhyung98/egasu/pull/322) by @kimchanhyung98
- 외부 가격표의 Fast 배율 제공 여부와 무관하게 Claude Opus 4.8의 과거 Fast 비용 추정 보존.
  [#323](https://github.com/kimchanhyung98/egasu/pull/323) by @kimchanhyung98
- Claude 기본 CLI·Desktop 로그인과 기존 권한을 보존하고 계정·조직을 확인해 사용량 조회.
  사용자 지정 OAuth와 Desktop 인증을 분리하고 토큰 회전 중 종료·취소 보호.
  [#174](https://github.com/kimchanhyung98/egasu/pull/174) · [#206](https://github.com/kimchanhyung98/egasu/pull/206) · [#219](https://github.com/kimchanhyung98/egasu/pull/219) · [#228](https://github.com/kimchanhyung98/egasu/pull/228) · [#235](https://github.com/kimchanhyung98/egasu/pull/235) · [#239](https://github.com/kimchanhyung98/egasu/pull/239) · [#302](https://github.com/kimchanhyung98/egasu/pull/302) by @kimchanhyung98
- Codex 재로그인·계정 전환·조회 재시도에서 현재 사용자와 워크스페이스 재확인.
  이후 CLI 로그인을 보존하고 토큰 저장이 끝날 때까지 정상 종료 대기.
  [#139](https://github.com/kimchanhyung98/egasu/pull/139) · [#240](https://github.com/kimchanhyung98/egasu/pull/240) · [#244](https://github.com/kimchanhyung98/egasu/pull/244) · [#256](https://github.com/kimchanhyung98/egasu/pull/256) · [#265](https://github.com/kimchanhyung98/egasu/pull/265) · [#285](https://github.com/kimchanhyung98/egasu/pull/285) · [#291](https://github.com/kimchanhyung98/egasu/pull/291) · [#293](https://github.com/kimchanhyung98/egasu/pull/293) by @kimchanhyung98
- Kimi 조회 중 로그인 변경 시 이전 사용량 게시 차단.
  Kimi·Grok 토큰 회전 결과를 저장한 뒤 종료.
  [#249](https://github.com/kimchanhyung98/egasu/pull/249) · [#259](https://github.com/kimchanhyung98/egasu/pull/259) · [#295](https://github.com/kimchanhyung98/egasu/pull/295) by @kimchanhyung98
- OpenRouter·Z.ai API 키 접근 오류 표시와 기존 설정 보존.
  QwenCloud 조회 중 로그인·저장 모드 변경 확인.
  [#207](https://github.com/kimchanhyung98/egasu/pull/207) · [#212](https://github.com/kimchanhyung98/egasu/pull/212) · [#287](https://github.com/kimchanhyung98/egasu/pull/287) by @kimchanhyung98
- 계정별 인증·할당량·잔액 처리 보완.
  Antigravity 한도와 종료된 대화 이력, Copilot Free 감지, Cursor 시간 초과 후 정상 이력 보존 개선.
  [#151](https://github.com/kimchanhyung98/egasu/pull/151) · [#163](https://github.com/kimchanhyung98/egasu/pull/163) · [#179](https://github.com/kimchanhyung98/egasu/pull/179) · [#201](https://github.com/kimchanhyung98/egasu/pull/201) · [#211](https://github.com/kimchanhyung98/egasu/pull/211) by @kimchanhyung98
- 구독 타이머와 실험실 명령 실행 직전 로그인·한도 재검증.
  취소되거나 무효화된 예약의 새 CLI 실행 차단.
  [#202](https://github.com/kimchanhyung98/egasu/pull/202) · [#213](https://github.com/kimchanhyung98/egasu/pull/213) · [#294](https://github.com/kimchanhyung98/egasu/pull/294) by @kimchanhyung98
- 계정 추가·재로그인·조회 자식 프로세스 정리 후 앱 종료.
  이미 끝난 프로세스와 실제 신호 전달 실패 구분.
  [#258](https://github.com/kimchanhyung98/egasu/pull/258) · [#299](https://github.com/kimchanhyung98/egasu/pull/299) · [#300](https://github.com/kimchanhyung98/egasu/pull/300) · [#303](https://github.com/kimchanhyung98/egasu/pull/303) by @kimchanhyung98
- 인증 변경과 초기화권 소비·재지급에 맞춰 알림 예약 갱신.
  Cursor 한도 회복을 같은 사용량 범위에서 비교.
  [#284](https://github.com/kimchanhyung98/egasu/pull/284) · [#286](https://github.com/kimchanhyung98/egasu/pull/286) · [#292](https://github.com/kimchanhyung98/egasu/pull/292) · [#229](https://github.com/kimchanhyung98/egasu/pull/229) by @kimchanhyung98
- 기존 OpenUsage의 저장소·Keychain·설정·레이아웃 이전과 중단 복구 보완.
  숨김·순서·신규 지표와 계정별 사용자 선택 보존.
  [#172](https://github.com/kimchanhyung98/egasu/pull/172) · [#195](https://github.com/kimchanhyung98/egasu/pull/195) · [#253](https://github.com/kimchanhyung98/egasu/pull/253) · [#289](https://github.com/kimchanhyung98/egasu/pull/289) · [#313](https://github.com/kimchanhyung98/egasu/pull/313) by @kimchanhyung98
- iCloud 첫 수집 전 정상 이력과 기기 식별을 보존하고 같은 기기의 이력 사본 삭제 범위 통일.
  읽기 실패·충돌 시 기존 파일 교체와 삭제 보류.
  [#176](https://github.com/kimchanhyung98/egasu/pull/176) · [#251](https://github.com/kimchanhyung98/egasu/pull/251) · [#297](https://github.com/kimchanhyung98/egasu/pull/297) · [#311](https://github.com/kimchanhyung98/egasu/pull/311) by @kimchanhyung98
- Codex 압축·중단 응답, OpenCode fork, Grok 세션과 Pi 압축 호출의 사용량 누락·중복·모델 오귀속 수정.
  기존 CLI 원장과 특수 기록 보존.
  [#144](https://github.com/kimchanhyung98/egasu/pull/144) · [#145](https://github.com/kimchanhyung98/egasu/pull/145) · [#146](https://github.com/kimchanhyung98/egasu/pull/146) · [#147](https://github.com/kimchanhyung98/egasu/pull/147) · [#157](https://github.com/kimchanhyung98/egasu/pull/157) by @kimchanhyung98
- 가격 미확정 기록의 토큰과 마지막 정상 이력 보존.
  조회 시각 이후 기록과 합산 범위를 넘는 이력을 제외하고 비용 완전성 표시.
  [#153](https://github.com/kimchanhyung98/egasu/pull/153) · [#161](https://github.com/kimchanhyung98/egasu/pull/161) · [#248](https://github.com/kimchanhyung98/egasu/pull/248) · [#257](https://github.com/kimchanhyung98/egasu/pull/257) by @kimchanhyung98
- 앱·CLI의 교차 캐시 저장에서 최신 결과 보존.
  사용 중인 계정의 캐시가 정리되지 않도록 삭제 직전 활동 재확인.
  [#254](https://github.com/kimchanhyung98/egasu/pull/254) · [#315](https://github.com/kimchanhyung98/egasu/pull/315) by @kimchanhyung98
- CLI 사용 후에도 앱 첫 실행 감지 수행.
  자동 프로바이더 감지 중 사용자가 바꾼 켜기·끄기 선택 보존.
  [#199](https://github.com/kimchanhyung98/egasu/pull/199) · [#288](https://github.com/kimchanhyung98/egasu/pull/288) · [#314](https://github.com/kimchanhyung98/egasu/pull/314) by @kimchanhyung98
- 업데이트 안내와 계정 패널 높이·탐색 상태 동기화.
  긴 지표명·조회 기간의 넘침, 한도선·상태 링크와 키보드 배열별 단축키 처리 수정.
  빈 Priority와 조회 전용 계정의 안내 보완.
  [#134](https://github.com/kimchanhyung98/egasu/pull/134) · [#191](https://github.com/kimchanhyung98/egasu/pull/191) · [#225](https://github.com/kimchanhyung98/egasu/pull/225) · [#261](https://github.com/kimchanhyung98/egasu/pull/261) · [#268](https://github.com/kimchanhyung98/egasu/pull/268) · [#269](https://github.com/kimchanhyung98/egasu/pull/269) · [#270](https://github.com/kimchanhyung98/egasu/pull/270) · [#271](https://github.com/kimchanhyung98/egasu/pull/271) · [#296](https://github.com/kimchanhyung98/egasu/pull/296) · [#312](https://github.com/kimchanhyung98/egasu/pull/312) by @kimchanhyung98
- All Usage 위젯 설정 충돌 방지와 현재 로그인 지표의 이름 표시 개선.
  [#305](https://github.com/kimchanhyung98/egasu/pull/305) · [#306](https://github.com/kimchanhyung98/egasu/pull/306) by @kimchanhyung98
- 새 설정의 개인정보 보호 모드·자동 업데이트 확인 기본값을 꺼짐으로 설정.
  기존 선택을 유지하고 자동 실행 상태 중복 조회 제거.
  [#252](https://github.com/kimchanhyung98/egasu/pull/252) · [#267](https://github.com/kimchanhyung98/egasu/pull/267) by @kimchanhyung98
- 공식 정가·공급 경로에 맞춰 모델 별칭과 가격 갱신.
  Codex 요청별 전문 모델·장문·Fast 계산, Neon 별칭, 손상 가격표 재조회와 과거 모델 보존 보완.
  [#150](https://github.com/kimchanhyung98/egasu/pull/150) · [#162](https://github.com/kimchanhyung98/egasu/pull/162) · [#177](https://github.com/kimchanhyung98/egasu/pull/177) · [#230](https://github.com/kimchanhyung98/egasu/pull/230) · [#231](https://github.com/kimchanhyung98/egasu/pull/231) · [#264](https://github.com/kimchanhyung98/egasu/pull/264) · [#280](https://github.com/kimchanhyung98/egasu/pull/280) · [#304](https://github.com/kimchanhyung98/egasu/pull/304) · [#310](https://github.com/kimchanhyung98/egasu/pull/310) by @kimchanhyung98
- 진단 로그에서 HTTP 본문·Keychain 서비스명 등 민감 정보 제외.
  인증·조회 실패를 구분하고 프록시 포트 검증.
  [#173](https://github.com/kimchanhyung98/egasu/pull/173) · [#205](https://github.com/kimchanhyung98/egasu/pull/205) · [#266](https://github.com/kimchanhyung98/egasu/pull/266) · [#217](https://github.com/kimchanhyung98/egasu/pull/217) by @kimchanhyung98
- 셸 시작 파일이 배너를 출력해도 PATH를 보존해 Codex 실행 파일 탐색 오류 수정.
  [#204](https://github.com/kimchanhyung98/egasu/pull/204) by @shlifedev
- 사이트 미리보기의 계정 이름·지표 단위와 숨긴 지표 안내 정합성 수정.
  [#198](https://github.com/kimchanhyung98/egasu/pull/198) · [#283](https://github.com/kimchanhyung98/egasu/pull/283) by @kimchanhyung98
- 익명 사용량 공유 동의를 철회하면 대기 중인 분석 이벤트를 폐기하고 재전송 차단.
  [#308](https://github.com/kimchanhyung98/egasu/pull/308) by @dependabot

### Refactor

- 앱·CLI·사이트 이름을 egasu로 변경.
  기존 계정·설정·이력·CLI 명령을 이어 사용하고 앱 이름 이전 및 중단 복구 지원.
  iCloud 이력 동기화를 계속 사용할 모든 Mac에 새 버전 설치 필요.
  [#148](https://github.com/kimchanhyung98/egasu/pull/148) by @kimchanhyung98
- 프로바이더 갱신 조정·스냅샷 처리를 분리하고 백그라운드·내부 분석 요청을 순차 실행.
  대기 상태와 계정별 부분 실패 처리 정리.
  [#175](https://github.com/kimchanhyung98/egasu/pull/175) · [#152](https://github.com/kimchanhyung98/egasu/pull/152) · [#154](https://github.com/kimchanhyung98/egasu/pull/154) by @kimchanhyung98
- Codex 타이머 엔진을 한도별로 공유하고 지표 표시·숨김·순서를 계정 및 사용 이력에 맞춰 관리.
  기존 전송 기록과 레이아웃 설정 유지.
  [#182](https://github.com/kimchanhyung98/egasu/pull/182) · [#184](https://github.com/kimchanhyung98/egasu/pull/184) by @kimchanhyung98

### Chores

- 앱·사이트·가격표 게시를 버전 태그에 연결하고 개발 빌드·리소스 패키징 정리.
  Sparkle 빌드 순서, 공개 DMG 재사용과 Pages 재시도 검증 보강.
  [#170](https://github.com/kimchanhyung98/egasu/pull/170) · [#171](https://github.com/kimchanhyung98/egasu/pull/171) · [#226](https://github.com/kimchanhyung98/egasu/pull/226) · [#234](https://github.com/kimchanhyung98/egasu/pull/234) · [#149](https://github.com/kimchanhyung98/egasu/pull/149) by @kimchanhyung98
- 첫 실행·오프라인 비용 추정용 LiteLLM·models.dev 번들 가격표 갱신.
  과거 모델 항목 보존.
  [#227](https://github.com/kimchanhyung98/egasu/pull/227) · [#233](https://github.com/kimchanhyung98/egasu/pull/233) · [#316](https://github.com/kimchanhyung98/egasu/pull/316) · [#323](https://github.com/kimchanhyung98/egasu/pull/323) by @kimchanhyung98
- 한국어 설치·사용·인증·동기화 문서와 대표 화면 갱신.
  이미지 색상 정보를 보존하면서 용량 최적화.
  [#156](https://github.com/kimchanhyung98/egasu/pull/156) · [#196](https://github.com/kimchanhyung98/egasu/pull/196) · [#197](https://github.com/kimchanhyung98/egasu/pull/197) · [#200](https://github.com/kimchanhyung98/egasu/pull/200) · [#209](https://github.com/kimchanhyung98/egasu/pull/209) · [#218](https://github.com/kimchanhyung98/egasu/pull/218) · [#222](https://github.com/kimchanhyung98/egasu/pull/222) · [#260](https://github.com/kimchanhyung98/egasu/pull/260) · [#281](https://github.com/kimchanhyung98/egasu/pull/281) · [#282](https://github.com/kimchanhyung98/egasu/pull/282) · [#290](https://github.com/kimchanhyung98/egasu/pull/290) · [#298](https://github.com/kimchanhyung98/egasu/pull/298) · [#215](https://github.com/kimchanhyung98/egasu/pull/215) · [#246](https://github.com/kimchanhyung98/egasu/pull/246) · [#301](https://github.com/kimchanhyung98/egasu/pull/301) by @kimchanhyung98, @imgbot
- 터미널 도우미 확인창과 대시보드 헤더 드래그 회귀 테스트 안정화.
  [#242](https://github.com/kimchanhyung98/egasu/pull/242) · [#275](https://github.com/kimchanhyung98/egasu/pull/275) by @kimchanhyung98
- Sparkle·PostHog·Astro·Playwright·zstd 및 Node.js 타입 의존성 갱신.
  손상된 스트리밍 압축 데이터 처리의 보안 수정 반영.
  [#135](https://github.com/kimchanhyung98/egasu/pull/135) · [#136](https://github.com/kimchanhyung98/egasu/pull/136) · [#137](https://github.com/kimchanhyung98/egasu/pull/137) · [#138](https://github.com/kimchanhyung98/egasu/pull/138) · [#164](https://github.com/kimchanhyung98/egasu/pull/164) · [#165](https://github.com/kimchanhyung98/egasu/pull/165) · [#167](https://github.com/kimchanhyung98/egasu/pull/167) · [#168](https://github.com/kimchanhyung98/egasu/pull/168) · [#169](https://github.com/kimchanhyung98/egasu/pull/169) · [#236](https://github.com/kimchanhyung98/egasu/pull/236) · [#237](https://github.com/kimchanhyung98/egasu/pull/237) · [#238](https://github.com/kimchanhyung98/egasu/pull/238) · [#307](https://github.com/kimchanhyung98/egasu/pull/307) · [#308](https://github.com/kimchanhyung98/egasu/pull/308) · [#309](https://github.com/kimchanhyung98/egasu/pull/309) by @dependabot
- Swift 코드 포맷과 주요 함수·복구 조건의 한국어 주석 정리.
  [#318](https://github.com/kimchanhyung98/egasu/pull/318) by @kimchanhyung98
- 개발 에이전트 설정·공유 스킬과 베타 변경 이력 정리.
  [52f12de](https://github.com/kimchanhyung98/egasu/commit/52f12def1bb5ba11b447b29094a5fb306aae1bde) by @kimchanhyung98

---

### Changelog

**Full Changelog**: [v0.14.3...v1.0.0](https://github.com/kimchanhyung98/egasu/compare/aad6ff61e2a07ed58499c9843059aff7d1ccf103...42f1d33899c234bc369481239c1d4293623f80d6)

## v1.0.0-beta.7

### New Features

- DeepSeek의 통화별 계정 잔액 조회 추가. 총액·지급액·충전액 구분. [#274](https://github.com/kimchanhyung98/egasu/pull/274) by @kimchanhyung98
- OpenAI API의 조직·프로젝트별 비용 조회 추가. 조회 기간과 응답 통화에 맞춰 합산. [#276](https://github.com/kimchanhyung98/egasu/pull/276) by @kimchanhyung98
- QwenCloud 개인 Token Plan의 기본·추가 크레딧 사용률 조회 추가. [#277](https://github.com/kimchanhyung98/egasu/pull/277) by @kimchanhyung98
- 메뉴 막대의 지표명·계정명 표시와 한도 초기화 카운트다운 설정 추가. [#272](https://github.com/kimchanhyung98/egasu/pull/272) · [#273](https://github.com/kimchanhyung98/egasu/pull/273) by @kimchanhyung98
- Codex 초기화권 만료 알림과 Claude·Codex·Cursor의 주간·월간 한도 초기화 알림 추가. [#278](https://github.com/kimchanhyung98/egasu/pull/278) · [#279](https://github.com/kimchanhyung98/egasu/pull/279) by @kimchanhyung98

### Bug Fixes

- All Usage 데스크톱 위젯의 설정 크래시 수정. 현재 로그인 계정의 지표 이름 표시 개선. [#305](https://github.com/kimchanhyung98/egasu/pull/305) · [#306](https://github.com/kimchanhyung98/egasu/pull/306) by @kimchanhyung98
- Codex 토큰 갱신·저장이 끝날 때까지 정상 종료 대기. 선제 갱신·조회 재시도·응답 처리에서 현재 사용자와 워크스페이스 재확인. [#265](https://github.com/kimchanhyung98/egasu/pull/265) · [#285](https://github.com/kimchanhyung98/egasu/pull/285) · [#291](https://github.com/kimchanhyung98/egasu/pull/291) · [#293](https://github.com/kimchanhyung98/egasu/pull/293) by @kimchanhyung98
- Claude의 사용자 지정 OAuth와 Desktop 인증 분리. 조회 전용 계정에서 구독 타이머의 메시지 전송 생략. [#302](https://github.com/kimchanhyung98/egasu/pull/302) · [#268](https://github.com/kimchanhyung98/egasu/pull/268) by @kimchanhyung98
- Grok의 토큰 회전 결과를 저장한 뒤 종료하고, QwenCloud 조회 중 로그인·저장 모드 변경 확인. [#295](https://github.com/kimchanhyung98/egasu/pull/295) · [#287](https://github.com/kimchanhyung98/egasu/pull/287) by @kimchanhyung98
- 계정 추가·재로그인·조회 자식 프로세스 정리 후 앱 종료. 이미 끝난 프로세스와 실제 신호 전달 실패 구분. [#299](https://github.com/kimchanhyung98/egasu/pull/299) · [#300](https://github.com/kimchanhyung98/egasu/pull/300) · [#303](https://github.com/kimchanhyung98/egasu/pull/303) by @kimchanhyung98
- 취소되거나 무효화된 구독 타이머 예약의 새 CLI 실행 차단. [#294](https://github.com/kimchanhyung98/egasu/pull/294) by @kimchanhyung98
- 인증 변경과 초기화권 소비·재지급에 맞춰 Codex 알림 예약 갱신. 이전 계정의 알림을 취소하고 새 초기화권의 만료 알림 보존. [#284](https://github.com/kimchanhyung98/egasu/pull/284) · [#286](https://github.com/kimchanhyung98/egasu/pull/286) · [#292](https://github.com/kimchanhyung98/egasu/pull/292) by @kimchanhyung98
- 구형 레이아웃 이전에서 새 지표 표시를 보존하고, 계정 전환 중 비정상 종료된 레이아웃 이동 복구. [#289](https://github.com/kimchanhyung98/egasu/pull/289) · [#313](https://github.com/kimchanhyung98/egasu/pull/313) by @kimchanhyung98
- 첫 실행·새 프로바이더 자동 감지 중 사용자가 바꾼 켜기·끄기 선택 보존. 사용 중인 계정의 캐시가 삭제되지 않도록 정리 직전 활동 재확인. [#288](https://github.com/kimchanhyung98/egasu/pull/288) · [#314](https://github.com/kimchanhyung98/egasu/pull/314) · [#315](https://github.com/kimchanhyung98/egasu/pull/315) by @kimchanhyung98
- iCloud에서 같은 기기의 이력 사본을 함께 삭제하고 기기 식별·중복 제거·합계 처리 통일. 손상되거나 기기를 확인할 수 없는 파일 보존. [#297](https://github.com/kimchanhyung98/egasu/pull/297) · [#311](https://github.com/kimchanhyung98/egasu/pull/311) by @kimchanhyung98
- 서비스 장애 아이콘의 설명·상태 링크, 소프트 한도선, 긴 지표명과 조회 기간의 화면 배치 개선. [#269](https://github.com/kimchanhyung98/egasu/pull/269) · [#270](https://github.com/kimchanhyung98/egasu/pull/270) · [#271](https://github.com/kimchanhyung98/egasu/pull/271) · [#296](https://github.com/kimchanhyung98/egasu/pull/296) by @kimchanhyung98
- 현재 키보드 배열에 맞춰 실행 취소·다시 실행·설정 단축키 처리. General 탭의 자동 실행 상태 중복 조회 제거. [#312](https://github.com/kimchanhyung98/egasu/pull/312) · [#267](https://github.com/kimchanhyung98/egasu/pull/267) by @kimchanhyung98
- Keychain 읽기 실패 로그에서 서비스명 제외. [#266](https://github.com/kimchanhyung98/egasu/pull/266) by @kimchanhyung98
- 프로바이더 공식 요율과 모델 별칭 갱신. Gemini Neon과 Codex 전문 모델의 요청별 Fast·장문·캐시 비용 추정 보정. [#280](https://github.com/kimchanhyung98/egasu/pull/280) · [#304](https://github.com/kimchanhyung98/egasu/pull/304) · [#310](https://github.com/kimchanhyung98/egasu/pull/310) by @kimchanhyung98
- 사이트 미리보기의 지표 단위·계정명과 실제 앱 표시 정합성 수정. [#283](https://github.com/kimchanhyung98/egasu/pull/283) by @kimchanhyung98

### Chores

- zstd를 1.6.0으로 갱신해 손상된 스트리밍 압축 데이터 처리의 보안 수정 반영. [#309](https://github.com/kimchanhyung98/egasu/pull/309) by @dependabot
- 첫 실행·오프라인 비용 추정에 사용하는 번들 가격표 갱신. LiteLLM 1개 추가, models.dev 49개 추가·39개 변경, 과거 모델 항목 보존. [#316](https://github.com/kimchanhyung98/egasu/pull/316) by @kimchanhyung98
- PostHog SDK를 3.98.2, Astro를 7.4.13, Playwright를 1.65.1로 갱신. [#238](https://github.com/kimchanhyung98/egasu/pull/238) · [#237](https://github.com/kimchanhyung98/egasu/pull/237) · [#236](https://github.com/kimchanhyung98/egasu/pull/236) by @dependabot
- 현재 동작에 맞춰 사용 안내·대표 화면과 통화·인증·동기화 설명 정리. Claude 초기화권의 공식 확인 위치와 앱 표시 범위 안내. [#281](https://github.com/kimchanhyung98/egasu/pull/281) · [#282](https://github.com/kimchanhyung98/egasu/pull/282) · [#290](https://github.com/kimchanhyung98/egasu/pull/290) · [#298](https://github.com/kimchanhyung98/egasu/pull/298) by @kimchanhyung98
- 문서 이미지 용량 최적화. [#246](https://github.com/kimchanhyung98/egasu/pull/246) by @imgbot
- 대시보드 헤더 드래그 회귀 테스트 안정화. [#275](https://github.com/kimchanhyung98/egasu/pull/275) by @kimchanhyung98
- 개발 도구의 프로젝트 스킬 공유와 기본 설정·작성 지침 정리. [b732d87](https://github.com/kimchanhyung98/egasu/commit/b732d877396bcdff67427cd6f6062c6e159596be) · [dccc440](https://github.com/kimchanhyung98/egasu/commit/dccc440824a20b07cc77e42cbbe687692fced775) · [52f12de](https://github.com/kimchanhyung98/egasu/commit/52f12def1bb5ba11b447b29094a5fb306aae1bde) by @kimchanhyung98

### Heads-up

- Early Access 베타 릴리스. Beta Updates를 켠 설치에 제공.
- iCloud 사용 이력을 계속 동기화하려면 참여하는 모든 Mac을 새 버전으로 업데이트. 구버전은 새 저장 경로의 이력을 읽지 못함.
- 이전에 받은 가격 캐시가 있으면 네트워크 갱신이 성공할 때까지 해당 캐시의 단가를 사용할 수 있음.
- 새 서명본의 기존 설치 업데이트, macOS 15 실기기, 위젯 갤러리, 두 Mac iCloud와 알림 실제 전달은 별도 검증 대상.

---

### Changelog

**Full Changelog**: [v1.0.0-beta.6...v1.0.0-beta.7](https://github.com/kimchanhyung98/egasu/compare/d97e0c70b014452a84092de51e24fc795a528d1e...e0fbfa8b08c813d0d8a7cc0b2dc792f6cf5a7018)

## v1.0.0-beta.6

### New Features

- Claude·Codex 계정 전환 추천과 실험실의 추천 켜기·끄기·사용률 기준 설정 추가. 추천을 닫으면 출발·대상 계정의 5시간 세션이 초기화될 때까지 같은 대상의 재추천 차단. [#241](https://github.com/kimchanhyung98/egasu/pull/241) · [#245](https://github.com/kimchanhyung98/egasu/pull/245) · [#247](https://github.com/kimchanhyung98/egasu/pull/247) by @kimchanhyung98
- General에 구독 타이머 자동 시작 전역 설정 추가. 끄면 대기·준비 중인 자동 메시지를 취소하고, 이미 시작한 전송과 인증 저장은 완료까지 보호. [#262](https://github.com/kimchanhyung98/egasu/pull/262) by @kimchanhyung98
- macOS 데스크톱에 Priority·All Usage 위젯 추가. 위젯별 계정·지표 선택과 소형·중형·대형 표시 지원. [#263](https://github.com/kimchanhyung98/egasu/pull/263) by @kimchanhyung98

### Bug Fixes

- GPT-5.3 Codex의 하이픈 표기를 OpenAI 공식 요율로 연결. 일반·Fast 요청의 비용 추정에 배율을 한 번만 적용. [#264](https://github.com/kimchanhyung98/egasu/pull/264) by @kimchanhyung98
- Claude 공유 Keychain 접근을 유지하고 토큰 갱신·저장 중 조회 취소와 앱 종료로 인한 인증 손실 방지. [#235](https://github.com/kimchanhyung98/egasu/pull/235) · [#239](https://github.com/kimchanhyung98/egasu/pull/239) by @kimchanhyung98
- Codex 만료 계정의 격리 재로그인과 전환 동선 보완. 동일 사용자 검증과 중단 복구에서 이후 CLI 로그인 보존. [#240](https://github.com/kimchanhyung98/egasu/pull/240) · [#256](https://github.com/kimchanhyung98/egasu/pull/256) by @kimchanhyung98
- Codex 추천 전환 직전 출발·대상 사용자와 워크스페이스 재검증. [#244](https://github.com/kimchanhyung98/egasu/pull/244) by @kimchanhyung98
- Codex 초기화권을 만료 시각별로 묶어 표시하고 날짜 미확인 수량·큰 수량·Flex 잔액 처리 보완. [#243](https://github.com/kimchanhyung98/egasu/pull/243) · [#255](https://github.com/kimchanhyung98/egasu/pull/255) by @kimchanhyung98
- Claude·Codex 사용 이력에서 조회 시각 이후의 기록 제외. 합산 범위를 넘는 동기화 이력은 경고와 함께 제외하고 정상 이력 보존. [#248](https://github.com/kimchanhyung98/egasu/pull/248) · [#257](https://github.com/kimchanhyung98/egasu/pull/257) by @kimchanhyung98
- Kimi 조회 중 로그인이 바뀌면 이전 계정의 사용량 게시·저장 차단. 토큰 회전 응답·저장 완료까지 종료 대기. [#249](https://github.com/kimchanhyung98/egasu/pull/249) · [#259](https://github.com/kimchanhyung98/egasu/pull/259) by @kimchanhyung98
- Cursor 개인·팀 추가 사용량의 지출과 한도를 같은 범위로 계산하고 정상 0원 표시 보완. [#250](https://github.com/kimchanhyung98/egasu/pull/250) by @kimchanhyung98
- iCloud의 첫 수집 전 정상 이력을 보존하고 읽기 실패·충돌 시 교체와 구형 파일 삭제 보류. [#251](https://github.com/kimchanhyung98/egasu/pull/251) by @kimchanhyung98
- 개인정보 보호 모드와 자동 업데이트 확인의 초기 기본값을 꺼짐으로 변경. 기존 사용자 선택 유지. [#252](https://github.com/kimchanhyung98/egasu/pull/252) by @kimchanhyung98
- 설정 이전·복구에서 숨김·순서·계정별 선택을 보존하고 손상 데이터의 원문과 재시도 조건 유지. [#253](https://github.com/kimchanhyung98/egasu/pull/253) by @kimchanhyung98
- 앱·CLI가 공유 사용량 캐시를 저장할 때 다른 카드의 최신 결과를 보존. [#254](https://github.com/kimchanhyung98/egasu/pull/254) by @kimchanhyung98
- 앱 종료 시 소유한 재로그인 자식 프로세스의 취소와 임시 폴더 정리 완료까지 대기. [#258](https://github.com/kimchanhyung98/egasu/pull/258) by @kimchanhyung98
- 계정 목록·상세 전환과 패널 높이를 동기화하고 뒤로 가기·닫기·재열기·애니메이션 줄이기 처리 보완. [#261](https://github.com/kimchanhyung98/egasu/pull/261) by @kimchanhyung98

### Chores

- 첫 실행·오프라인 추정에 사용하는 LiteLLM·models.dev 번들 가격 스냅샷 갱신. 과거 모델 항목 보존. [#264](https://github.com/kimchanhyung98/egasu/pull/264) by @kimchanhyung98
- Pages 배포 재시도 시 기존 산출물을 재사용하고 태그·소스 검증 유지. [#234](https://github.com/kimchanhyung98/egasu/pull/234) by @kimchanhyung98
- 터미널 도우미 제거 확인창의 취소·재표시 테스트 안정화. [#242](https://github.com/kimchanhyung98/egasu/pull/242) by @kimchanhyung98
- 앱 저장 위치·Keychain 이전·기존 데이터 보존 조건 안내 정정. [#260](https://github.com/kimchanhyung98/egasu/pull/260) by @kimchanhyung98

### Heads-up

- 데스크톱 위젯 갤러리·macOS 15 실기기·실제 설치 업데이트·두 Mac iCloud 검증은 별도 확인 대상.
- iCloud 사용 이력을 계속 동기화하려면 참여하는 모든 Mac을 새 버전으로 업데이트. 구버전은 새 저장 경로의 이력을 읽지 못함.
- 초기 기본값 변경은 새 설정에 적용. 기존에 저장한 개인정보 보호·자동 업데이트 선택은 유지.

---

### Changelog

**Full Changelog**: [v1.0.0-beta.5...v1.0.0-beta.6](https://github.com/kimchanhyung98/egasu/compare/1d8dcde4bcdb9dbfbe07b7b992379530e1aba0ce...13f2781e4ac0757a10b5d6078050acbd444c50b5)

## v1.0.0-beta.5

### New Features

- Codex Business의 개인 크레딧 사용량·상한을 일반 월간 한도 바로 아래 표시. All Usage의 Minimal·Cards에서 상한과 사용률·잔여율 표시. 계정별 고정·숨김, CLI와 로컬 HTTP 조회 지원. [#221](https://github.com/kimchanhyung98/egasu/pull/221) · [#232](https://github.com/kimchanhyung98/egasu/pull/232) by @kimchanhyung98
- OpenCode Go 서버에서 세션·주간·월간 사용률과 초기화 시각 조회. Soft Limit은 주간·월간 실측값 사용. [#223](https://github.com/kimchanhyung98/egasu/pull/223) by @kimchanhyung98
- Cursor 통합 계정에서 주간 공유 한도, 선불 잔액, 월간 추가 지출을 각각 표시. [#220](https://github.com/kimchanhyung98/egasu/pull/220) by @kimchanhyung98
- Claude·Codex·Cursor에서 같은 계정의 소진된 한도를 다시 사용할 수 있을 때 알림 선택 가능. [#224](https://github.com/kimchanhyung98/egasu/pull/224) by @kimchanhyung98
- 빈 Priority 화면에서 전체 사용량으로 이동. 메뉴 막대 표시 설정의 ⓘ에서 지표 고정 방법 안내. [#225](https://github.com/kimchanhyung98/egasu/pull/225) by @kimchanhyung98
- macOS Spotlight가 앱을 색인한 뒤 `openusage`와 `usage`로 egasu 검색 가능. [#216](https://github.com/kimchanhyung98/egasu/pull/216) by @kimchanhyung98

### Bug Fixes

- 가격표 본문이 없거나 손상됐으면 다시 다운로드. 사용할 수 없는 304 응답 뒤에도 마지막 정상 가격을 유지하고 본문 재조회. [#231](https://github.com/kimchanhyung98/egasu/pull/231) by @kimchanhyung98
- 공개 가격표의 잘못된 단가 제외. 개별 비용을 계산할 수 없는 기록도 유효한 토큰은 유지하고 비용만 미확정 처리. [#230](https://github.com/kimchanhyung98/egasu/pull/230) by @kimchanhyung98
- Claude의 조회 권한이 없는 저장 로그인 뒤에도 같은 계정의 Desktop 로그인으로 사용량 조회. 조회 중 CLI 로그인이 바뀌면 새 로그인 우선. [#228](https://github.com/kimchanhyung98/egasu/pull/228) by @kimchanhyung98
- Cursor 회복 알림에서 구독·요청 수와 개인·팀 한도를 각각 비교. 주간 지표가 없어도 월간 추가 지출 상한의 회복 감지. [#229](https://github.com/kimchanhyung98/egasu/pull/229) by @kimchanhyung98
- Claude OAuth 갱신 시 기존 권한 범위를 유지하고 서버가 반환한 범위 저장. 조회 권한이 없으면 사용 가능한 다른 로그인 확인. 대체 로그인이 없으면 로컬 기록과 재로그인 안내 표시. [#219](https://github.com/kimchanhyung98/egasu/pull/219) by @kimchanhyung98
- Cursor 조회 중 로그인이 바뀌면 이전 계정의 사용량·잔액 폐기. [#220](https://github.com/kimchanhyung98/egasu/pull/220) by @kimchanhyung98
- OpenCode Go 인증 JSON·파일·환경 변수의 우선순위를 OpenCode와 일치시킴. 키가 바뀐 응답과 시작 시 이전 한도 캐시 제외. 프로젝트·플러그인의 키 재지정은 미지원. [#223](https://github.com/kimchanhyung98/egasu/pull/223) by @kimchanhyung98
- 프록시 설정의 유효 포트를 1~65535로 제한. 포트를 생략하면 해당 방식의 기본값 사용. [#217](https://github.com/kimchanhyung98/egasu/pull/217) by @kimchanhyung98
- 같은 커밋의 베타·정식 승격에 별도 Sparkle 빌드 번호 부여. 재시도는 공개 DMG를 재사용하고 과거 피드 항목과 서명 보존. 후속 버전 게시 후에도 DMG만 공개된 이전 태그의 피드 복구 가능. [#226](https://github.com/kimchanhyung98/egasu/pull/226) by @kimchanhyung98

### Chores

- 프로바이더 추가 안내의 OpenCode 예시 갱신. 최신 Codex·Cursor·OpenCode Go·Priority 안내 이미지 무손실 압축. [#222](https://github.com/kimchanhyung98/egasu/pull/222) by @imgbot, @kimchanhyung98
- 오프라인 사용량 추정에 쓰는 LiteLLM·models.dev 번들 가격표 갱신. [#227](https://github.com/kimchanhyung98/egasu/pull/227) · [#233](https://github.com/kimchanhyung98/egasu/pull/233) by @kimchanhyung98
- 사이트 CI에서 검증할 커밋의 잠금 파일로 Playwright 1.65.0 컨테이너 선택. [#168](https://github.com/kimchanhyung98/egasu/pull/168) by @dependabot, @kimchanhyung98
- Copilot의 GitHub 인증 출처와 Z.ai API 호스트 안내 보완. [#218](https://github.com/kimchanhyung98/egasu/pull/218) by @kimchanhyung98
- Astro를 7.4.11로 갱신. [#167](https://github.com/kimchanhyung98/egasu/pull/167) by @dependabot
- PostHog SDK를 3.97.0으로 갱신. [#169](https://github.com/kimchanhyung98/egasu/pull/169) by @dependabot
- Kimi·실험실·숨긴 지표 안내 이미지 용량 최적화. [#215](https://github.com/kimchanhyung98/egasu/pull/215) by @imgbot

---

### Changelog

**Full Changelog**: [v1.0.0-beta.4...v1.0.0-beta.5](https://github.com/kimchanhyung98/egasu/compare/ed0a6826c565131a6225be0cb208c14710226d1a...f9cfe8df9cde0735f2d43d9a0dad9eadef0e6aea)

## v1.0.0-beta.4

### New Features

- 베타 업데이트를 켜면 설정에 실험실 탭 표시. 기존 Soft Limit과 Terminal Helper를 실험실로 이동. 실측한 주간·월간 한도에 Soft Limit 적용. 경고와 위험을 포함해 Priority 표시 조건을 개별 설정하고, 모든 조건을 끄면 전체 사용량만 표시. ([#208](https://github.com/kimchanhyung98/egasu/pull/208)) by @kimchanhyung98
- 실험실에서 Codex·Claude·Kimi의 한도를 확인한 뒤 새 CLI를 시작하는 명령 복사. 그 외 지원 프로바이더는 한도 확인 명령 제공. 이미 실행 중인 작업은 계속 진행. ([#210](https://github.com/kimchanhyung98/egasu/pull/210)) by @kimchanhyung98

### Bug Fixes

- Kimi 세션 사용량이 0%여도 서버가 제공한 초기화 시각을 표시하고, 시각이 없거나 유효하지 않으면 사용량만 표시. ([#214](https://github.com/kimchanhyung98/egasu/pull/214)) by @kimchanhyung98
- Cursor 조회 시간 초과 후 승인 창 없이 계정을 재확인. 같은 계정의 마지막 사용량과 지출 이력을 유지하고 이전 한도 측정값은 자동화 판단에서 제외. ([#211](https://github.com/kimchanhyung98/egasu/pull/211)) by @kimchanhyung98
- OpenRouter·Z.ai에서 API 키를 저장·삭제할 때 손상된 JSON, 한 줄 설정과 기존 구조화된 필드 보존. 기존 파일 형식 때문에 저장할 수 없으면 오류 안내. ([#212](https://github.com/kimchanhyung98/egasu/pull/212)) by @kimchanhyung98
- 복사한 CLI 시작 명령에서 셸 별칭·함수로 로그인이 바뀌는 문제 수정. Codex 시작 명령은 파일 인증을 사용하며 Keychain 전용 로그인과 인증 저장소를 강제하는 관리자 정책은 지원 범위에서 제외. Kimi는 기본 모델의 서비스와 인증을 확인할 수 있을 때만 시작 허용. ([#213](https://github.com/kimchanhyung98/egasu/pull/213)) by @kimchanhyung98
- 이전 OpenUsage의 Claude 셸 함수를 사용하는 환경에서 기본 CLI 로그인 이전과 검증 후 함수 제거. 토큰 갱신과 계정 전환이 겹치거나 전환 중 앱이 종료된 경우의 복구 개선. 확인할 수 없는 로그인은 보존하고 이전 보류. ([#206](https://github.com/kimchanhyung98/egasu/pull/206)) by @kimchanhyung98
- OpenRouter·Z.ai API 키 읽기 오류를 표시하고, 키 삭제가 실패하면 계정 추적 유지. ([#207](https://github.com/kimchanhyung98/egasu/pull/207)) by @kimchanhyung98
- Cursor 계정별 캐시와 사용 이력 복구, Kimi 일부 응답 처리 개선. ([#201](https://github.com/kimchanhyung98/egasu/pull/201)) by @kimchanhyung98
- 구독 타이머 실행 직전 한도와 로그인 재확인. 한도 기간이 바뀌면 새 기간의 잔량 알림 재개. ([#202](https://github.com/kimchanhyung98/egasu/pull/202)) by @kimchanhyung98
- 셸 시작 파일이 배너를 출력하는 환경에서 PATH를 보존해 Codex 실행 파일 탐색 오류 수정. ([#204](https://github.com/kimchanhyung98/egasu/pull/204)) by @shlifedev
- CLI를 먼저 사용한 경우에도 앱 첫 실행 시 로컬 프로바이더 탐지. ([#199](https://github.com/kimchanhyung98/egasu/pull/199)) by @kimchanhyung98
- 사이트 미리보기에서 계정 이름 중복 방지 및 숨긴 지표를 다시 표시하는 방법 안내. ([#198](https://github.com/kimchanhyung98/egasu/pull/198)) by @kimchanhyung98
- 사용량 조회·인증·계정 전환 실패를 진단 로그에서 구분. 오류 신고용 로그의 민감 정보 보호 개선. ([#205](https://github.com/kimchanhyung98/egasu/pull/205)) by @kimchanhyung98

### Chores

- 첫 실행·오프라인 비용 추정에 사용하는 LiteLLM·models.dev 번들 단가표 갱신. ([f8a068e](https://github.com/kimchanhyung98/egasu/commit/f8a068ec42572d80e927509896c48187641d6d94)) by @kimchanhyung98
- 문서와 사이트 이미지의 색상 정보를 보존하면서 파일 크기 축소. ([#197](https://github.com/kimchanhyung98/egasu/pull/197)) by @kimchanhyung98
- 계정 이름 숨김 표시 검증 및 기존 레이아웃 설정 이전 조건 문서화. ([#200](https://github.com/kimchanhyung98/egasu/pull/200)) by @kimchanhyung98
- 설치·업데이트 절차와 프로바이더 설명을 한국어로 정리. ([#209](https://github.com/kimchanhyung98/egasu/pull/209)) by @kimchanhyung98

---

### Changelog

**Full Changelog**: [v1.0.0-beta.3...v1.0.0-beta.4](https://github.com/kimchanhyung98/egasu/compare/0702b04e0ffab90ca6c8a8e2a6db5e29a3a0dd90...f8a068ec42572d80e927509896c48187641d6d94)

## v1.0.0-beta.3

### New Features

- Claude·Kimi·Antigravity·Z.ai 활성 계정의 지원 한도에 구독 타이머 자동 시작 추가. 실행 전에 최신 한도와 인증을 확인하며, 전송하는 짧은 메시지는 구독 사용량을 소모할 수 있음. ([#183](https://github.com/kimchanhyung98/egasu/pull/183)) by @kimchanhyung98
- Priority와 macOS 알림에 남은 한도, 예상 소진 속도, 초기화까지 남은 시간과 잔량을 반영. 빠른 소진과 초기화 전 사용의 Priority 표시·알림을 각각 설정. ([#185](https://github.com/kimchanhyung98/egasu/pull/185)) by @kimchanhyung98
- Accounts에서 계정 추가와 순서를 관리. Claude·Codex 등록 계정의 이름 변경·재로그인·저장 로그인 전환·Keychain 접근 재시도 지원. OpenRouter·Z.ai는 API 키 관리 지원. Customize·Increase Transparency·Party Mode 제거. ([#186](https://github.com/kimchanhyung98/egasu/pull/186)) by @kimchanhyung98
- All Usage에 기존 Density 설정을 대체하는 Minimal 목록과 계정별 Cards 추가. 계정별 조회 상태와 한도 지표의 초기화 시각 표시. 계정과 지표의 표시 순서는 Accounts에서 관리. ([#188](https://github.com/kimchanhyung98/egasu/pull/188)) by @kimchanhyung98
- 저장한 기본 탭이 없으면 처음 여는 대시보드에 Priority 표시. 메뉴 막대에서 Running Out·Priority·Pinned Only 기준으로 지표를 최대 5개 표시. 저장한 Priority 고정 목록이 없고 기존 별표 설정이 기본값과 다르면, 표시 중이며 고정 가능한 별표 지표를 한 번 이전. 새 설치와 레이아웃 초기화에서 Codex Reset Watch 표시를 기본으로 켬. 알림은 별도 설정에서 켤 수 있으며 기본값은 꺼짐. ([#189](https://github.com/kimchanhyung98/egasu/pull/189)) by @kimchanhyung98
- 기간별 내역에서 비용·토큰 상위 모델을 확인하고, Total Spend의 도넛 중앙이나 범례 값에서 비용·백만 토큰당 비용·토큰을 전환. Priority·프로바이더 섹션·Total Spend·기간별 내역을 PNG로 복사. 공유 이미지에서는 이메일이 포함된 계정명을 생략하거나 프로바이더명으로 표시. On Demand 지표를 일반 지표 뒤에 통합하며 각 구역의 상대 순서와 숨김 설정 유지. 오류·경고 없이 수집한 기록에서 빠진 기간은 지원 항목에 0을 표시. 실패·부분 수집에서 빠진 기간은 No data로 표시. ([#190](https://github.com/kimchanhyung98/egasu/pull/190)) by @kimchanhyung98
- Settings를 General·Display·Alerts·Advanced로 재구성. 기본 탭, 로그인 시 실행, 전역 단축키, 대시보드와 메뉴 막대 표시, 알림을 각 탭에서 설정. 업데이트 피드가 없는 개발 빌드에서도 Beta Updates 선택은 저장하며 자동·수동 업데이트 확인은 비활성. ([#192](https://github.com/kimchanhyung98/egasu/pull/192)) by @kimchanhyung98
- 사이트의 대시보드 미리보기와 기능 투어를 현재 앱에 맞게 갱신. 데스크톱과 모바일에서 예시 데이터로 Priority·All Usage·Total Spend와 기간별 내역을 탐색. ([#193](https://github.com/kimchanhyung98/egasu/pull/193)) by @kimchanhyung98
- 웹 미리보기의 Customize를 Accounts와 Settings로 교체. 예시 계정명·순서·지표 표시·고정과 언어 설정을 같은 브라우저에서 복원. Privacy Mode에서 대시보드의 예시 계정명과 이메일을 가림. 예시 사용량이 없는 프로바이더는 Mac 앱 로그인 안내를 표시하며 미리보기에서 제거하거나 다시 추가할 수 있음. ([#194](https://github.com/kimchanhyung98/egasu/pull/194)) by @kimchanhyung98

### Bug Fixes

- 업데이트 배너를 닫으면 메뉴 막대의 업데이트 표시도 숨김. 자동 확인이 켜져 있고 업데이트가 계속 제공되면 다음 예약 확인에서 다시 표시. Beta Updates를 끄면 대기 중인 베타 제안을 철회하고 이미 시작한 다운로드·설치는 계속 진행. ([#191](https://github.com/kimchanhyung98/egasu/pull/191)) by @kimchanhyung98
- 이전 카드 표시 설정이 남아 있어도 정상적인 계정 순서를 불러오고 다시 정렬할 수 있도록 수정. 순서 데이터를 읽을 수 없으면 기존 값을 보존하고 오류 표시. 같은 앱 실행 중 Settings로 돌아왔을 때 해결되지 않은 로그인 시 실행·언어 재시작·Terminal Helper 오류를 다시 표시. Codex 5시간·주간 구독 타이머의 공통 오류 안내를 영어·한국어·일본어에서 수정. ([#195](https://github.com/kimchanhyung98/egasu/pull/195)) by @kimchanhyung98

### Refactor

- 기존 Codex 기본 풀의 주간 타이머를 공통 처리 경로로 옮기고, 기본 풀의 5시간 타이머와 Spark 풀의 5시간·주간 타이머 자동 시작을 추가. 기존 전송 기록을 이어 읽고 계정·한도별 전송 상한 적용. ([#182](https://github.com/kimchanhyung98/egasu/pull/182)) by @kimchanhyung98
- 기존 egasu·OpenUsage의 지표 표시·숨김·순서를 이전. 계정별 한도 지표와 같은 프로바이더의 계정이 공유하는 사용 이력의 표시·순서를 각각 관리. ([#184](https://github.com/kimchanhyung98/egasu/pull/184)) by @kimchanhyung98

### Chores

- CI에서 Intel 실행기로 Swift 테스트를 실행하고 ARM64 앱과 테스트를 교차 빌드. Swift·GitHub Actions·JavaScript/TypeScript의 CodeQL 검사 추가. ([#185](https://github.com/kimchanhyung98/egasu/pull/185)) by @kimchanhyung98
- 사용량 수집·프로바이더·프록시·설정 가이드를 현재 앱에 맞게 정리. All Usage의 Minimal·Cards 화면 예시를 라이트·다크 모드로 갱신하고 개발 주석과 기여 지침 정리. ([#196](https://github.com/kimchanhyung98/egasu/pull/196)) by @kimchanhyung98

---

### Changelog

**Full Changelog**: [v1.0.0-beta.2...v1.0.0-beta.3](https://github.com/kimchanhyung98/egasu/compare/432a4bcc51dc213dd01b2b86eaf87610491a6922...9b2ae9568db23b3d58ea6af3b82d8f54e0c20068)

## v1.0.0-beta.2

### New Features

- Kimi CLI 설정의 공식 서버와 OAuth·API 키 인증을 지원하고 Total Usage·Extra Usage·Extra Balance 지표 추가. 요청 상세가 없는 로컬 기록의 토큰·모델별 추정 비용도 집계. ([#178](https://github.com/kimchanhyung98/egasu/pull/178)) by @kimchanhyung98
- Cursor 사용 이력을 사용 이벤트 API로 수집하고 서버가 보고한 추가 과금액 표시. 무료·포함 사용의 토큰을 유지하며 이력 조회 실패 시 동일 계정의 기존 이력 보존. ([#180](https://github.com/kimchanhyung98/egasu/pull/180)) by @kimchanhyung98
- 웹사이트 로고에 마우스를 올리거나 키보드로 선택하면 egasu가 usage로 바뀌는 애니메이션 추가. ([90a9bea](https://github.com/kimchanhyung98/egasu/commit/90a9bea377b75120a90cb3ee6f9e55db091e5a6b)) by @kimchanhyung98

### Bug Fixes

- Codex Rosalind 장문 요율과 Grok 모델 별칭의 가격 누락 수정. Z.ai 무료 캐시 사용이 섞인 비용 합계와 Copilot Free 플랜·한도 표시 보정. ([#163](https://github.com/kimchanhyung98/egasu/pull/163)) by @kimchanhyung98
- 기존 OpenUsage 데이터·인증 정보를 egasu 저장 위치로 이전하고 개발 앱·CLI 저장 공간 분리. 이전 실패 시 기존 데이터를 보존하고 다음 실행에서 재시도. ([#172](https://github.com/kimchanhyung98/egasu/pull/172)) by @kimchanhyung98
- HTTP 응답 본문을 로그에서 제외하고 네트워크 오류 구분 개선. 테스트 진단 로그 격리와 로컬 HTTP 서버 참조 수명 수정. ([#173](https://github.com/kimchanhyung98/egasu/pull/173)) by @kimchanhyung98
- 별도 셸 설정 없이 기본 Claude CLI 로그인과 등록 계정 선택을 반영하고 첫 계정 등록 실패의 재로그인 복구 개선. 계정 전환·사용량 조회 중 계정과 조직을 검증해 기존 인증 정보 보호. ([#174](https://github.com/kimchanhyung98/egasu/pull/174)) by @kimchanhyung98
- iCloud 사용 이력의 기존·새 저장 위치를 함께 읽고 기기별 최신 기록만 반영. 앱 전용 영역의 변경 감지와 파일 정리 재시도 개선. 계속 동기화할 모든 Mac에 새 버전 설치 필요. ([#176](https://github.com/kimchanhyung98/egasu/pull/176)) by @kimchanhyung98
- Claude Fable·Mythos 5.2와 Gemini 신규 모델 별칭 지원 및 GPT-5.6 Sol·Gemini의 일반 정가 추정 보정. Fast·캐시·장문 요율을 유지하고 번들 가격표와 Cursor 모델명 표시 갱신. 정가 환산액은 한시 할인 청구액과 다를 수 있음. ([#177](https://github.com/kimchanhyung98/egasu/pull/177)) by @kimchanhyung98

- Antigravity 한도 조회의 서버 우선순위와 클라이언트 식별을 보정하고 Argon Weekly 지표 추가. 비활성·잘못된 한도를 제외하고 소량 사용 시 재설정 카운트다운 유지. 원본 DB 변경 없이 종료된 대화 이력 수집 개선. ([#179](https://github.com/kimchanhyung98/egasu/pull/179)) by @kimchanhyung98

### Refactor

- 프로바이더 갱신 조정·작업·스냅샷 처리를 분리하고 계정별 갱신 상태 관리 정리. 부분 실패 시 마지막 정상 한도를 보존하고 로컬 이력과 동기화 표시 결과 분리. ([#175](https://github.com/kimchanhyung98/egasu/pull/175)) by @kimchanhyung98

### Chores

- 앱·사이트·가격표 게시 기준을 버전 태그로 통일하고 수동 게시·Pages 재배포를 검증된 소스와 산출물에 연결. ([#170](https://github.com/kimchanhyung98/egasu/pull/170)) by @kimchanhyung98
- 개발 빌드의 서명·버전 설정과 실행 전 검사를 보강하고 수동 Swift 포맷 워크플로 추가. ([#171](https://github.com/kimchanhyung98/egasu/pull/171)) by @kimchanhyung98
- 웹사이트의 Astro를 7.4.4에서 7.4.5로 업데이트. ([#164](https://github.com/kimchanhyung98/egasu/pull/164)) by @dependabot[bot]
- PostHog SDK를 3.92.7에서 3.93.6으로 업데이트. ([#165](https://github.com/kimchanhyung98/egasu/pull/165)) by @dependabot[bot]
- 기존 변경 이력의 v1.0.0 표기를 v1.0.0-beta.1로 정정. ([b8313cf](https://github.com/kimchanhyung98/egasu/commit/b8313cf0ba7abec12e868130054c37f9bffba1c9)) by @kimchanhyung98

---

### Changelog

**Full Changelog**: [v1.0.0-beta.1...v1.0.0-beta.2](https://github.com/kimchanhyung98/egasu/compare/9402b49bc1dbcdef5c6eec4c53b25a84a17c7c78...3c51519e95ed37477deaf59d213081f324505af8)

## v1.0.0-beta.1

### 새 기능

- Z.ai 기간별 토큰·추정 비용 통계 추가 ([#140](https://github.com/kimchanhyung98/egasu/pull/140)) by @kimchanhyung98.
- Kimi CLI 토큰·추정 비용 통계 추가 ([#141](https://github.com/kimchanhyung98/egasu/pull/141)) by @kimchanhyung98.
- Devin CLI 사용량 기반 기간별 통계 추가 ([#142](https://github.com/kimchanhyung98/egasu/pull/142)) by @kimchanhyung98.
- Kiro 로컬 크레딧·토큰 추정 통계 추가 ([#143](https://github.com/kimchanhyung98/egasu/pull/143)) by @kimchanhyung98.
- 여러 도구의 사용 기록을 함께 처리하는 공통 수집 모듈 추가 ([#155](https://github.com/kimchanhyung98/egasu/pull/155)) by @kimchanhyung98.
- Gemini CLI·Qwen CLI 세션 사용량 수집 추가 ([#158](https://github.com/kimchanhyung98/egasu/pull/158)) by @kimchanhyung98.
- OpenClaw·Hermes Agent·DeepSeek Harness 사용 기록 수집 추가 ([#159](https://github.com/kimchanhyung98/egasu/pull/159)) by @kimchanhyung98.
- Kilo Code·Kilo CLI·Junie 및 Kimi·Kiro 보충 기록 수집 추가 ([#160](https://github.com/kimchanhyung98/egasu/pull/160)) by @kimchanhyung98.

### 오류 수정

- 스냅샷 갱신 시 공개 피드에서 삭제된 과거 모델의 단가 보존 ([#162](https://github.com/kimchanhyung98/egasu/pull/162)) by @kimchanhyung98.
- Claude·Codex 사용량 알림에 계정명 표시 ([#133](https://github.com/kimchanhyung98/egasu/pull/133)) by @kimchanhyung98.
- 상단 통계 안내문의 프로바이더 이름 중복 제거 ([#134](https://github.com/kimchanhyung98/egasu/pull/134)) by @kimchanhyung98.
- Codex 재로그인·계정 전환 시 인증 충돌 방지 ([#139](https://github.com/kimchanhyung98/egasu/pull/139)) by @kimchanhyung98.
- Codex 압축·중단 응답 사용량의 누락과 중복 수정 ([#144](https://github.com/kimchanhyung98/egasu/pull/144)) by @kimchanhyung98.
- OpenCode fork 사용량 중복 집계 수정 ([#145](https://github.com/kimchanhyung98/egasu/pull/145)) by @kimchanhyung98.
- Grok 세션 간 모델 혼동에 따른 비용 집계 오류 수정 ([#146](https://github.com/kimchanhyung98/egasu/pull/146)) by @kimchanhyung98.
- Pi 사용량의 독립 집계 및 압축 호출 모델 오귀속 수정 ([#147](https://github.com/kimchanhyung98/egasu/pull/147)) by @kimchanhyung98.
- 배포 앱에 필요한 리소스 번들만 포함 ([#149](https://github.com/kimchanhyung98/egasu/pull/149)) by @kimchanhyung98.
- 현재 요금제 정보와 모델 가격 매칭 갱신 ([#150](https://github.com/kimchanhyung98/egasu/pull/150)) by @kimchanhyung98.
- 프로바이더별 인증·할당량·잔액 처리 수정 ([#151](https://github.com/kimchanhyung98/egasu/pull/151)) by @kimchanhyung98.
- 백그라운드 작업 순차 실행 및 갱신 대기 상태 표시 ([#152](https://github.com/kimchanhyung98/egasu/pull/152)) by @kimchanhyung98.
- 가격이 없는 모델의 토큰 보존 및 불완전한 총비용 표시 방지 ([#153](https://github.com/kimchanhyung98/egasu/pull/153)) by @kimchanhyung98.
- 프로바이더 내부 분석 요청을 순차 실행하도록 수정 ([#154](https://github.com/kimchanhyung98/egasu/pull/154)) by @kimchanhyung98.
- 기존 CLI 원장과 특수 사용량 기록 보존 ([#157](https://github.com/kimchanhyung98/egasu/pull/157)) by @kimchanhyung98.
- 수집 실패 시 정상 사용 이력 보존 및 조치가 필요 없는 경고 축소 ([#161](https://github.com/kimchanhyung98/egasu/pull/161)) by @kimchanhyung98.

### 구조 개선

- 앱·CLI·사이트 이름을 egasu로 변경. 기존 계정·설정·iCloud 이력과 이전 CLI 명령 유지, 업데이트 시 앱 이름 이전 및 중단 후 복구 지원 ([#148](https://github.com/kimchanhyung98/egasu/pull/148)) by @kimchanhyung98.

### 유지보수

- Node.js 타입 정의 26.6.6으로 갱신 ([#135](https://github.com/kimchanhyung98/egasu/pull/135)) by @dependabot[bot].
- Astro 7.4.4로 갱신 ([#136](https://github.com/kimchanhyung98/egasu/pull/136)) by @dependabot[bot].
- PostHog 3.92.7로 갱신 ([#137](https://github.com/kimchanhyung98/egasu/pull/137)) by @dependabot[bot].
- Sparkle 2.10.1로 갱신 ([#138](https://github.com/kimchanhyung98/egasu/pull/138)) by @dependabot[bot].
- 오래된 조사 문서 정리 ([#156](https://github.com/kimchanhyung98/egasu/pull/156)) by @kimchanhyung98.
- 동작 설명과 공식 근거 링크 정리 ([e25e935](https://github.com/kimchanhyung98/egasu/commit/e25e935b3c6431208a778a91018e34e081c168c7)) by @kimchanhyung98.
- 오프라인 가격 조회용 LiteLLM·models.dev 스냅샷 갱신 by @kimchanhyung98.

---

### 변경 이력

**전체 변경 이력**: [v0.14.3...v1.0.0-beta.1](https://github.com/kimchanhyung98/egasu/compare/aad6ff61e2a07ed58499c9843059aff7d1ccf103...0158a488cc2c68e5a006fb3f7f9430ae0d7e0979)

## v0.11.3

### New Features

- feat(codex): show scheduled resets as 99% forecasts ([#35](https://github.com/kimchanhyung98/openusage/pull/35)) by @kimchanhyung98.
- feat(site): add an interactive Korean landing page ([#34](https://github.com/kimchanhyung98/openusage/pull/34)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.11.2...v0.11.3](https://github.com/kimchanhyung98/openusage/compare/v0.11.2...v0.11.3)

## v0.11.2

### Bug Fixes

- fix(codex): show zero reset chance when no active signal exists ([#25](https://github.com/kimchanhyung98/openusage/pull/25)) by @kimchanhyung98.
- fix(telemetry): harden diagnostics, consent, and account isolation ([#24](https://github.com/kimchanhyung98/openusage/pull/24)) by @kimchanhyung98.
- fix(git-hooks): isolate repository environment in pre-commit ([#26](https://github.com/kimchanhyung98/openusage/pull/26)) by @kimchanhyung98.
- fix(local-api): handle empty paths and peer disconnects ([#27](https://github.com/kimchanhyung98/openusage/pull/27)) by @kimchanhyung98.
- fix(accounts): guard cache and refreshes across credential changes ([#28](https://github.com/kimchanhyung98/openusage/pull/28)) by @kimchanhyung98.
- fix(usage-logs): preserve failure state until confirmed recovery ([#29](https://github.com/kimchanhyung98/openusage/pull/29)) by @kimchanhyung98.
- fix(telemetry): retain crash locations and Swift exception types ([#30](https://github.com/kimchanhyung98/openusage/pull/30)) by @kimchanhyung98.
- fix(diagnostics): classify installer, updater, and pricing failures ([#31](https://github.com/kimchanhyung98/openusage/pull/31)) by @kimchanhyung98.
- fix(accounts): show actual session status in settings ([#32](https://github.com/kimchanhyung98/openusage/pull/32)) by @kimchanhyung98.
- fix(tokscale): add result dismissal and sync cooldown ([#33](https://github.com/kimchanhyung98/openusage/pull/33)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.11.1...v0.11.2](https://github.com/kimchanhyung98/openusage/compare/v0.11.1...v0.11.2)

## v0.11.1

### Bug Fixes

- fix(accounts): hide unregistered shared-home account cards ([#23](https://github.com/kimchanhyung98/openusage/pull/23)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.11.0...v0.11.1](https://github.com/kimchanhyung98/openusage/compare/v0.11.0...v0.11.1)

## v0.11.0

### New Features

- feat(release): derive bundle versions from git tags ([#16](https://github.com/kimchanhyung98/openusage/pull/16)) by @kimchanhyung98.
- feat(codex): add Reset Watch forecast ([#17](https://github.com/kimchanhyung98/openusage/pull/17)) by @kimchanhyung98.
- feat(tokscale): add CLI sync settings ([#19](https://github.com/kimchanhyung98/openusage/pull/19)) by @kimchanhyung98.
- feat(status): add provider server status indicators ([#20](https://github.com/kimchanhyung98/openusage/pull/20)) by @kimchanhyung98.
- feat(accounts): add shared card modes and account ordering ([#21](https://github.com/kimchanhyung98/openusage/pull/21)) by @kimchanhyung98.
### Bug Fixes

- fix(codex): show Reset Watch only on the main account card ([#22](https://github.com/kimchanhyung98/openusage/pull/22)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.9.5...v0.11.0](https://github.com/kimchanhyung98/openusage/compare/v0.9.5...v0.11.0)

## v0.9.5

### Bug Fixes

- Retry durable iCloud usage-history deletions after a transient failure ([#15](https://github.com/kimchanhyung98/openusage/pull/15)) by @kimchanhyung98.
- Conceal menu-bar usage while the screen is being captured ([#14](https://github.com/kimchanhyung98/openusage/pull/14)) by @kimchanhyung98.
- Reject symlinked account sign-in workspaces ([#11](https://github.com/kimchanhyung98/openusage/pull/11)) by @kimchanhyung98.
- Bind Cursor SQLite values instead of interpolating authentication tokens ([#12](https://github.com/kimchanhyung98/openusage/pull/12)) by @kimchanhyung98.
- Redact account names at the local HTTP API boundary ([#13](https://github.com/kimchanhyung98/openusage/pull/13)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.9.4...v0.9.5](https://github.com/kimchanhyung98/openusage/compare/cf33dbd890b9b9b3e2d78e1cfd0774616e29cb3c...ade70bb8e24955cd50de4572337311b63d73450d)

## v0.9.4

### Bug Fixes

- Update GPT-5.6 pricing and aliases ([#10](https://github.com/kimchanhyung98/openusage/pull/10)) by @kimchanhyung98.
- Map Daybreak Blue usage to GPT-5.6 Sol ([219e88c](https://github.com/kimchanhyung98/openusage/commit/219e88cab0a3d12a4b9840383d9621718499f269)) by @kimchanhyung98.

### Chores

- Optimize bundled images ([#2](https://github.com/kimchanhyung98/openusage/pull/2)) by @imgbot[bot].

---

### Changelog

**Full Changelog**: [v0.9.3...v0.9.4](https://github.com/kimchanhyung98/openusage/compare/a5ee0028817e617db1dd501912c5e2a5b3b413fe...cf33dbd890b9b9b3e2d78e1cfd0774616e29cb3c)

## v0.9.3

### Bug Fixes

- Keep one shared customizable card for each provider across managed accounts ([#9](https://github.com/kimchanhyung98/openusage/pull/9)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.9.2...v0.9.3](https://github.com/kimchanhyung98/openusage/compare/edfee95e71fa1c5b835386266595cb11fa2da868...a5ee0028817e617db1dd501912c5e2a5b3b413fe)

## v0.9.2

### Bug Fixes

- Keep account-card layout, notifications, and menu-bar pins scoped to their provider ([d25f6dc](https://github.com/kimchanhyung98/openusage/commit/d25f6dcf344988a0fb716d3506bd78f00fb66b43)) by @kimchanhyung98.
- Store layout per provider and hide unregistered logins ([076871f](https://github.com/kimchanhyung98/openusage/commit/076871f55be91c6dc2dd7d78658afb2a56239629)) by @kimchanhyung98.
- Harden Claude reauthentication reconciliation ([e8403f3](https://github.com/kimchanhyung98/openusage/commit/e8403f3abdb4b61a265cae9eb1a52dfdda5544eb)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.9.1...v0.9.2](https://github.com/kimchanhyung98/openusage/compare/21427211078a7a31ab8e2d4bd160115647e12c3c...edfee95e71fa1c5b835386266595cb11fa2da868)

## v0.9.1

### Bug Fixes

- Reconcile Claude terminal reauthentication without mixing account identities ([#8](https://github.com/kimchanhyung98/openusage/pull/8)) by @kimchanhyung98.

### Documentation

- Standardize documentation and code-comment style ([#7](https://github.com/kimchanhyung98/openusage/pull/7)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.9.0...v0.9.1](https://github.com/kimchanhyung98/openusage/compare/5ed3693ced27839379f1eb35659be3a02613718f...21427211078a7a31ab8e2d4bd160115647e12c3c)

## v0.9.0

### New Features

- Add managed Claude and Codex account switching, per-account dashboard cards, and read-only account CLI commands ([#6](https://github.com/kimchanhyung98/openusage/pull/6)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.8.2...v0.9.0](https://github.com/kimchanhyung98/openusage/compare/e6ec605d77d12243ebfb16f947c72bfff139968b...5ed3693ced27839379f1eb35659be3a02613718f)

## v0.8.2

### Bug Fixes

- Unblock the release pipeline and retarget telemetry ([#5](https://github.com/kimchanhyung98/openusage/pull/5)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.8.1...v0.8.2](https://github.com/kimchanhyung98/openusage/compare/aee49294353255825585fc88cb1548ec2ea74c03...e6ec605d77d12243ebfb16f947c72bfff139968b)

## v0.8.1

### Chores

- Retarget app identifiers, signing, iCloud containers, and the update feed ([#4](https://github.com/kimchanhyung98/openusage/pull/4)) by @kimchanhyung98.
- Make compact density the default dashboard layout ([0865c1f](https://github.com/kimchanhyung98/openusage/commit/0865c1f0159778d23538d9b6822f8d3a282ca702)) by @kimchanhyung98.

---

### Changelog

**Full Changelog**: [v0.8.0...v0.8.1](https://github.com/kimchanhyung98/openusage/compare/3fdbef4e0076e8493a4be634dcf51d0917166ead...aee49294353255825585fc88cb1548ec2ea74c03)

## v0.8.0

### New Features

- Add Kimi and Kiro usage tracking ([#1](https://github.com/kimchanhyung98/openusage/pull/1)) by @kimchanhyung98.

### Bug Fixes

- Add Claude Opus 5 pricing and native fast-mode pricing ([#3](https://github.com/kimchanhyung98/openusage/pull/3)) by @kimchanhyung98.

---

### Changelog

**Release Commit**: [3fdbef4e](https://github.com/kimchanhyung98/openusage/commit/3fdbef4e0076e8493a4be634dcf51d0917166ead)
