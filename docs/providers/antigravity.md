# Antigravity

앱 또는 `agy` CLI가 Mac에 이미 저장한 인증 정보로 Antigravity(Google의 AI IDE) 공유 풀 할당량 추적.
이 Mac의 대화 이력으로 토큰과 추정 비용도 집계.

## 추적 항목

응답에 포함된 공유 Gemini 풀과 Gemini 외 풀의 5시간·주간 할당량 표시.
계정에 별도로 제공되는 Argon 주간 한도도 응답에 있을 때 표시.
제공 기간은 요금제와 응답에 따라 다름.
[공식 요금제 안내](https://antigravity.google/docs/plans)에서 Free는 주간 한도, Pro·Ultra는 5시간·주간 한도로 구분.

| 지표 | 의미 |
|---|---|
| Session | 공유 Gemini 풀(Pro와 Flash가 같은 할당량 사용)의 순환 5시간 기간 |
| Weekly | 같은 Gemini 풀의 주간 기간 |
| Claude | 공유 Gemini 외 풀(Claude, GPT-OSS, …)의 순환 5시간 기간 |
| Claude Weekly | 같은 Gemini 외 풀의 주간 기간 |
| Argon Weekly | 계정에 별도로 제공되는 Argon 주간 한도 |
| Reset Watch | 확률과 기한으로 표시하는 전역 리셋 예측 — 선택적이며 계정 사용량과 독립(아래 참조) |
| Banked Resets | 계정의 한도 초기화권 보유 수량 |

Antigravity가 `Pro`, `Ultra` 같은 구독 등급을 보고하면 대시보드 계정 줄의 배지에 표시.
Google AI Ultra는 미국 기준 월 $99.99·$199.99의 두 등급이며, [구독 요금제](/docs/pricing.md#구독-요금제) 참조.
Cloud Code의 `g1-ultra-tier`·`g1-ultra-lite-tier`는 현재 공식 상품명인 Ultra로 표시.
이름만으로 결제 금액이나 사용량 배수를 추정하지 않음.

Gemini Pro와 Gemini Flash는 하나의 풀로, 어느 모델을 사용하든 같은 할당량이 줄어들어 egasu에서는 Pro와 Flash 미터를 따로 두지 않고 기간별로 하나만 표시.
다른 프로바이더 행의 명명 방식에 맞춰 Session과 Weekly로 명명.
모든 Gemini 외 모델은 두 번째 풀을 공유하며 Claude라는 이름으로 표시(Codex의 Spark 쌍과 같은 방식).
Argon 주간 한도는 공유 Gemini 주간 한도와 합치지 않음.
알려진 한도 ID에 유효한 잔여 비율이 있고 비활성 상태가 아닐 때만 값 표시.
할당량은 비율로 보고되며, 가득 찬 상태는 0% 사용을 뜻함.
사용률은 반올림하지 않고 보관하며, 화면에 표시할 때만 정수 %로 반올림.
토큰과 비용은 할당량 비율 대신 로컬 대화 이력으로 계산.

5시간 미터의 사용량이 정확히 0이고 응답의 유효한 재설정 시각이 아직 지나지 않았으면 카운트다운 대신 **Not started** 표시.
조금이라도 사용한 세션은 `0%`로 보여도 시작된 기간으로 처리해 카운트다운 유지.
마우스를 올리면 첫 메시지 후 세션이 시작된다는 설명 표시.
주간 미터는 응답에 유효한 재설정 시각이 있을 때 카운트다운 표시.

## 구독 타이머

적용 한도·실행 조건·CLI 로그인 요건은 [구독 타이머 자동 시작](/docs/refreshing.md#구독-타이머-자동-시작) 참조.
타이머 실행 시 임시 HOME에서 기존 macOS Keychain 로그인만 참조.
사용자의 CLI 설정·훅·대화 기록은 임시 실행 환경과 분리.
Argon 한도는 자동 메시지 대상에서 제외.

## Reset Watch

Reset Watch는 [agyresets.com](https://agyresets.com/)과 해당 [API](https://agyresets.com/api/docs)를 기반으로 하는 선택적 예측 지표.
Antigravity 팀의 X 게시물을 AI로 분류한 전역·비공식 정보이며 Google의 약속이나 보장이 아님.
API가 확률을 제공하지 않으므로 egasu가 정한 고정 예측값 표시.

- 리셋 예정 정보: **99% chance**와 **Reset time unknown**.
  API에 예정 시각이 없어 시간 제한 없이 유지.
- 활성 watch `strong`: **80% chance**와 `Within …` 기한.
- 활성 watch `elevated`: **50% chance**와 `Within …` 기한.
- API가 확률을 제공하면 고정값 대신 해당 확률 사용.

고정 예측값은 API가 제공한 확률이 아님.
커뮤니티 투표 기능이 없어 투표율은 조회·표시하지 않음.
유효한 리셋 예정 정보와 활성 watch가 없으면 **0% chance** 표시.
기한·만료·실패 안내·막대 색은 [Codex Reset Watch](/docs/providers/codex.md#reset-watch)와 같은 규칙 적용.

기본 순서에서는 Argon Weekly 바로 뒤.
기존 레이아웃은 저장한 순서를 유지하고 Antigravity 지표 목록 끝에 추가.
새로 설치하거나 기존 레이아웃에 추가될 때 표시는 켜지고 Priority 고정은 해제된 상태로 시작.
기존에 숨긴 지표는 숨김 유지.
Antigravity 프로바이더가 켜져 있고 지표 표시 또는 **Antigravity Reset Watch** 알림이 켜져 있으면 인증 없는 `GET https://agyresets.com/api/v1/status`를 사용량과 독립된 15분 주기로 조회.
Antigravity 로그인 불필요.
요청에 Antigravity 토큰, 계정 정보, 사용량 값, 로컬 로그, Cookie를 보내지 않음.
수동 Refresh(⌘R)도 예측을 재검증하며 캐시·재시도 대기 규칙은 Codex Reset Watch와 같음.
로컬 API와 일회성 CLI 출력에서는 제외.

### Reset Watch 알림

**Settings → Alerts → Other Notifications → Antigravity Reset Watch**에서 사용 여부 선택, 기본값 꺼짐.
Antigravity 프로바이더가 켜져 있으면 지표를 숨겨도 알림만 사용 가능.
판정과 중복 방지 규칙은 [Codex Reset Watch 알림](/docs/providers/codex.md#reset-watch-알림)과 같음.
중복 방지 기록은 Codex와 따로 보관.

## Banked Resets

할당량 요약 응답의 `bankedResets` 항목으로 보유 수량 표시.
응답에 항목이 없거나 보유 수량이 0개이면 행 숨김.
공식 문서에 없는 기능이며, 앱과 `agy` 바이너리의 리버스 엔지니어링으로 확인한 응답·요청 형식 사용.
실제 초기화권을 보유한 계정으로는 검증하지 않음.

- 개수는 항목별 `remainingCount` 합계.
  사용 가능한 항목의 `remainingCount`가 없거나 0이면 1개로 계산.
  음수·소수이거나 합계를 정확히 표시할 수 없는 수량은 제외.
  같은 ID가 여러 번 나온 항목과 만료 시각·사용 가능 여부의 형식이 잘못된 항목은 제외.
  합계가 10,000개를 넘으면 수량은 유지하고 만료 시각만 항목당 한 번씩 표시.
  지금 사용할 수 없는 보유 초기화권도 개수에 포함하며, 이유는 팝오버에 표시.
- 값에 마우스를 올리거나 클릭하면 항목별 이름·수량·만료 시각 팝오버 표시.
  만료 시각이 없으면 **No expiration** 표시.
- 사용할 수 없는 항목은 만료 문구와 함께 이유 표시.
  Google One 가족 요금제 관리자만 사용할 수 있는 경우와 아직 사용량이 기준에 못 미치는 경우를 구분.
- 기본 순서에서는 Reset Watch 바로 뒤.
  기존 레이아웃은 저장한 순서를 유지하고 끝에 추가하며 표시 켜짐으로 시작.
- [로컬 API](/docs/local-http-api.md)의 리소스 키는 `bankedResets`.

### 팝오버에서 사용

사용 가능한 항목에 **Use** 버튼 표시.
**Use**를 선택하면 확인 문구와 **Reset** / **Cancel** 표시.
**Reset**을 선택하면 해당 초기화권 한 회로 한도 초기화 요청.
사용 성공 후 Antigravity 사용량 재조회.

되돌릴 수 없는 사용을 위한 안전장치:

- 자동 사용 없음.
  팝오버에서 **Use**와 **Reset**을 차례로 선택해야 진행.
- 사용 요청은 화면의 목록을 받은 출처 하나로만 전송.
  언어 서버에서 받은 목록은 같은 종류의 언어 서버(앱 또는 `agy`)로, Cloud Code에서 받은 목록은 같은 서버로 요청.
  목록 조회와 사용 요청 모두 HTTP 리디렉션을 따르지 않음.
- 사용 요청 직전에 같은 출처에서 다시 받은 목록에 잘못된 항목이나 중복 ID가 있으면 사용 중단.
  선택한 초기화권의 `resetId`와 만료 시각이 모두 일치하고 아직 사용 가능한 경우에만 진행.
  Cloud Code에서는 목록을 조회한 로그인과 현재 로그인이 일치할 때만 사용 요청.
  언어 서버는 계정 정보를 제공하지 않아 같은 종류의 서버에서 초기화권 ID와 만료 시각, 사용 가능 여부만 확인.
- 사용 요청의 처리 여부가 불확실하면 팝오버를 다시 열어도 앱 실행 중에는 원래 서버와 요청 ID로만 재시도.
  보유 수량이 바뀌거나 사용 직전 조회에서 일시적으로 사라진 초기화권도 기존 요청 ID 유지.
  앱·`agy`·Cloud Code 사이에서 조회 경로가 바뀌거나 같은 로그인에서 Cloud Code 서버가 바뀌면 같은 초기화권의 재시도 중단.
  출처가 다르고 `resetId`가 같으면 양쪽의 만료 시각이 모두 확인되고 서로 다를 때만 새 초기화권으로 처리.
  서로 다른 Cloud Code 로그인의 요청은 별도로 관리.
  원래 출처에서 다시 조회한 뒤 같은 초기화권을 선택하면 기존 요청 ID로 재시도.
  사용 성공 뒤 같은 항목의 다음 사용에는 새 ID 사용.
- 첫 요청이 성공하면 사용 직전에 확인한 목록에서 한 회를 차감해 같은 출처의 카드와 캐시에 반영.
  재시도가 성공하면 중복 차감을 피하기 위해 다시 조회한 수량으로 갱신.
  사용 중 Cloud Code 로그인 변경이 확인되면 이전 목록을 지우고 카드 재조회.
- 출처 정보와 초기화권 ID, 요청 ID는 앱 실행 중에만 보관.
  디스크 캐시·로컬 API·CLI에는 수량과 만료 정보만 포함.
  iCloud 사용 이력에는 초기화권 정보 미포함.
  앱 재실행 후에는 새 조회가 끝날 때까지 **Use** 미표시.

## 로컬 사용량과 비용

앱·CLI·독립 실행형 Antigravity IDE의 `~/.gemini/antigravity/conversations/*.db`, `~/.gemini/antigravity-cli/conversations/*.db`, `~/.gemini/antigravity-ide/conversations/*.db`를 읽기 전용으로 조회.
DB 헤더로 형식을 먼저 확인하고, 일반 DB는 전체 파일을 메모리에 복사하지 않고 SQLite로 조회.
WAL(미반영 변경을 보관하는 SQLite 보조 파일)이 없는 WAL 형식 DB는 변경 여부를 확인한 메모리 복사본에서 조회.
이 경로는 복사 중 DB 크기의 약 두 배를 임시 버퍼로 사용하므로, 큰 DB는 메모리 사용량 증가.
DB 복사 버퍼 외에도 SQLite 조회에 추가 메모리 사용.
파싱한 대화 기록은 캐시에 남아 갱신 사이에도 메모리 사용.
파일이 바뀌지 않고 필요한 조회 범위가 캐시에 포함되면 파싱 결과 재사용.
원본 DB 수정이나 보조 파일 생성 없이 종료된 대화 기록도 수집.
WAL 파일이 있으면 SQLite 트랜잭션으로 현재 기록을 읽으며, 복사 중 원본이 바뀌면 해당 조회는 실패로 처리.
공식 VS Code 확장의 기본 백엔드는 앱 데이터 경로를 사용하므로 같은 원장을 별도 수집하지 않음.
다른 편집기·사용자 지정 데이터 경로·원격 호스트의 원장까지 지원한다는 의미는 아님.
대화 단계에 기록된 발생 시각·모델·토큰 수를 기존 공통 가격 계산과 일별 집계에 연결.
조회 시각 이후의 기록은 합산에서 제외.
기록 시각에 도달한 뒤 다시 조회하면 원본 변경 없이 반영.
현재 확보한 모델 가격으로 계산한 사용 가치 추정치이며, 구독료나 실제 청구액과 다름.
가격 산정 방식은 [모델 가격](/docs/pricing.md) 참조.
가격을 확인할 수 없는 모델의 토큰은 유지하고 해당 날짜·기간의 총비용 생략.
가격 미확정 모델은 진단 로그에 기록하며 프로바이더 헤더에 경고를 표시하지 않음.

로컬 사용량은 상단 링의 **Today**·**Yesterday**·**30 Days** 합계에 반영.
선택 기간에 유효한 이력이 없으면 상단 통계의 기존 빈 상태 적용.
이력은 이 Mac의 Antigravity 패밀리 합계로 취급하며, 현재 로그인 계정이나 선택 계정에 임의로 귀속하지 않음.
[Mac 간 동기화](/docs/icloud-sync.md)를 켜면 같은 로컬 이력 합산 규칙 적용.
할당량 조회에 실패해도 유효한 로컬 사용량은 유지하고 조회 실패 경고 표시.
일부 원장 읽기에 실패하면 읽을 수 있는 다른 원장만 계속 반영하고 불완전 이력 경고 표시.
전체 수집에 실패하거나 취소된 결과로 이전 정상 이력을 비우지 않음.

Pi·OMP 등 공유 도구가 `google-antigravity` 또는 `antigravity`로 기록한 사용량도 로컬 합계에 반영.
기존 앱·CLI·독립 실행형 IDE 데이터베이스와 VS Code 확장의 공유 원장은 하나의 native 수집기에서 조회하여 이중 수집 방지.

## 인증 정보 출처

egasu는 토큰을 요구하지 않고 Antigravity가 Google 계정 로그인으로 이미 보관한 인증 정보를 읽어 할당량 조회.
[Gemini API 키 직접 사용 모드](https://antigravity.google/docs/install#using-a-gemini-api-key)는 이 계정 세션을 만들지 않음.

- **로컬 언어 서버 조회** — 실행 중인 Antigravity 또는 `agy`의 언어 서버에 먼저 요청.
  현재 macOS 사용자 소유의 프로세스와 수신 포트만 탐색해 다른 사용자의 실행 중 계정에 연결하지 않음.
- **로컬 조회 실패** — Antigravity / `agy`가 macOS 키체인에 저장한 OAuth 토큰으로 Google Cloud Code API 조회.
  앱이 종료된 경우에도 이 경로 사용.
  할당량 요약은 daily 서버를 먼저 조회하고, 사용량 항목이 빠져 있으면 production 서버에서 보충.
  만료된 토큰은 자동 갱신(egasu는 Antigravity 자체 키체인 항목에 다시 쓰지 않음).
  단기 캐시는 같은 키체인 로그인이 존재하며 읽을 수 있을 때만 재사용.

로컬 조회에 실패하고 사용할 로그인 정보도 없으면 *Start Antigravity or run `agy` and try again.* 표시.
인증 만료, 키체인 접근 실패, 일시적 API 장애는 각각 별도 오류로 안내.

## 문제 해결

- **"Start Antigravity or run `agy`…"** — Antigravity 앱이나 `agy`에서 Google 계정 로그인 후 새로 고침.
  Gemini API 키 직접 사용 모드로 `agy`를 실행하는 것만으로는 할당량 조회용 계정 인증이 생성되지 않음.
- **"Couldn't read Antigravity credentials…"** — 키체인 잠금 해제 또는 Antigravity 재로그인.
  현재 로그인을 확인하기 전까지 캐시된 액세스 토큰 사용 안 함.
- **주간 미터에 "No data" 표시** — 주간 데이터를 받지 못한 상태.
  요약 API 미지원, 일시적 조회 실패 또는 응답 내 주간 항목 누락 가능.
  Antigravity 업데이트 후 새로 고침.
  5시간 데이터만 조회되면 주간 미터는 계속 "No data" 표시.
- **특정 미터에 "No data" 표시** — 최신 응답에 해당 풀·기간이 없거나 사용 가능한 값이 없는 상태.
  유효한 값이 있는 다른 미터는 계속 갱신.
- **Gemini Pro와 Flash 미터가 보이지 않는다면?** — 두 모델이 하나의 공유 Gemini 풀을 사용하므로 단일 Session 미터로 병합.
- **많이 사용했는데도 할당량이 가득 차 보임** — 미터의 집계 기간과 재설정 시각 확인.
  재설정 시각은 응답에 포함된 경우에만 표시.

## 내부 동작

우선순위가 높은 출처부터 시도: `language_server` / `agy` 프로세스를 탐색해 로컬 언어 서버를 찾고 CSRF 토큰과 수신 포트를 읽은 뒤, 실패하면 필요할 때 Google OAuth로 갱신한 키체인 토큰을 사용해 Google Cloud Code 호출.
`agy`에 CSRF 토큰 인자가 있으면 로컬 요청에 사용하고, 토큰 없는 CLI도 기존 방식으로 조회.
egasu는 갱신된 액세스 토큰의 단기 캐시를 현재 키체인 갱신 인증 정보의 단방향 지문에 연결.
로그아웃, 계정 변경, 레거시 캐시, 만료되거나 손상된 항목으로는 이전 계정의 액세스 토큰 재사용 불가.
각 출처에서 먼저 할당량 요약 엔드포인트(언어 서버의 `RetrieveUserQuotaSummary`, Cloud Code의 `v1internal:retrieveUserQuotaSummary`) 요청 — 병합된 풀과 주간 기간을 보고하는 유일한 엔드포인트.
Banked Resets 목록은 Cloud Code 요약 중 `bankedResets` 키가 있는 첫 서버의 응답 하나만 사용하며 서버 간에 합치지 않음.
초기화권 사용은 언어 서버의 `ClaimBankedQuotaReset`(`resetId`·`requestId`) 또는 Cloud Code의 `v1internal:claimBankedQuotaReset` 사용.
Cloud Code 요약은 daily 서버 우선 조회.
요약 요청은 요금제 조회와 같은 `antigravity/hub/2.24.0` 클라이언트 User-Agent 사용.
Hub 식별을 포함해 계정에 별도로 제공되는 Argon 한도도 요청.
단순 `antigravity` User-Agent에서는 정상 응답이어도 Gemini 항목이 빠질 수 있음.
production 서버가 사용 중인 Gemini 기간을 미사용 상태로 보고할 수 있어 daily 응답 우선.
공유 풀의 네 기간(Session·Weekly·Claude·Claude Weekly)에 유효한 잔여 비율이 있고 보고된 다른 주간 한도도 확인되면 추가 조회 없이 종료.
공유 풀 항목이 빠졌거나 보고된 Argon 주간 한도를 읽을 수 없거나 조회가 실패하면 production 서버에서도 조회.
같은 `bucketId`의 잔여 비율과 재설정 시각은 각각 처음 확인한 값으로 병합.
재설정 시각이 있어도 끝까지 유효한 잔여 비율이 없으면 해당 항목 제외.
보고된 주간 한도의 활성 여부나 잔여 비율을 두 응답 모두에서 확인할 수 없으면 정상 항목은 유지.
이때 확인한 한도 중 기준에 도달한 항목이 없으면 소프트 한도는 **한도 미확인**으로 표시.
보고되지 않았거나 명시적으로 꺼진 선택 항목은 판정에서 제외.
정상 요약을 하나라도 받으면 다른 서버의 인증 오류나 일시 장애 때문에 해당 사용량을 버리지 않음.
요약 API 미지원, 일시적 조회 실패 또는 응답 해석 실패 시 이전 모델별 엔드포인트 시도.
두 서버 모두에서 정상 요약을 얻지 못하고 인증 오류가 있으면 이전 엔드포인트 대신 인증 갱신 절차로 진행.
이전 모델별 엔드포인트의 인증 오류도 인증 갱신 대상으로 처리.
로컬에서는 `GetUserStatus` / `GetCommandModelConfigs`, 원격에서는 `fetchAvailableModels` / `retrieveUserQuota` 사용.
Cloud Code의 요금제·이전 할당량 요청도 daily 서버 우선 조회.
이전 엔드포인트의 모델별 할당량은 풀마다 가장 낮은 잔여 비율로 합쳐 표시.
이 경로에서는 5시간 데이터만 표시.
요약 응답을 정상적으로 해석한 경우에는 항목이 비어 있어도 이전 엔드포인트로 전환하지 않음.
요금제 이름은 상속된 Windsurf 요금제 필드보다 Antigravity 자체 `userTier` 우선.
Cloud Code 요금제 요청에는 Antigravity 클라이언트 정보 포함.
응답의 알려진 `paidTier.id`를 먼저 해석하고, 해당하지 않으면 `paidTier.name`과 `currentTier.name` 순서로 확인.
요금제를 확인하지 못해도 정상 사용량은 유지하며, 원인은 로그에 기록.

> 앱과 언어 서버 바이너리의 리버스 엔지니어링 결과로, 엔드포인트와 저장 방식은 예고 없이 변경될 수 있음.

## 공유 도구 사용량

공통 수집 대상은 Pi·Oh My Pi(OMP).
도구별 경로·중복 제거·가격 규칙은 [사용량 수집](/docs/usage-collection.md) 참조.
계정 귀속을 확인하지 못하는 기록은 계정 전용 카드에 합산하지 않음.
공통 수집이 실행되면 읽지 못한 저장소를 경고하고 읽은 기록은 보존.
네이티브 이력의 실패 탐지와 화면 반영은 해당 provider의 수집 경로에 따름.
기록에 명시된 provider 귀속과 기존 가격 엔진을 사용하며 모델 제조사만으로 구독을 추측하지 않음.
공유 도구의 가격 미확정 토큰은 유지하고 해당 기간의 총비용 생략.
