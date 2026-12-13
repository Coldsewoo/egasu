# 로컬 HTTP API

egasu는 루프백 인터페이스에 읽기 전용 HTTP API를 제공 — 다른 로컬 앱에서도 메뉴 막대와 같은 사용량 데이터 활용 가능.

**기본 URL:** `http://127.0.0.1:6736`

서버는 앱과 함께 자동 시작.
포트가 이미 사용 중이면 해당 세션에서 알림 없이 기능 비활성화.

앱의 Language 선택은 API 식별자·단위·수치·오류 원문을 변경하지 않음.
화면용 번역 메타데이터는 응답에서 제외.
레거시 `/v1/usage`의 금액·단위 문자열은 기존 영어 형식 유지.
레거시 차트의 `label`은 생성 시점의 앱 실행 locale로 현지화한 월/일 표시 문자열.
언어 변경 후 새 조회에서는 날짜 문구가 달라질 수 있으며 기존 캐시 문자열은 재생성 전까지 유지.

## 라우트

### `GET /v1/limits`

**활성화된** 모든 프로바이더를 담은 시스템 연동용 응답 객체 반환.
프로바이더와 리소스는 안정적인 ID를 키로 사용하고, 값은 단위를 명시한 원시 스칼라.
새 연동에 권장하는 라우트이며, `egasu` CLI와 같은 스키마 사용.

### `GET /v1/limits/:id`

해당 ID가 가리키는 모든 프로바이더를 담은 같은 응답 객체 반환.
비활성화된 프로바이더에도 동작.
매칭은 단순 문자열 비교 — 정확한 프로바이더 ID는 해당 프로바이더를, 계열 ID(`claude`, `codex`)는 해당 계열의 모든 계정 카드를 가리키며 계정이 하나면 그 카드 하나만 해당.
별칭이나 "올바른 계정 고르기" 로직은 없고, 같은 요청은 항상 같은 프로바이더를 가리킴.

- **200 OK** — 데이터가 있는 매칭 프로바이더를 모두 담은 limits 응답 객체(새로 고침이 실패하면 `errors` 항목 등장, 아직 데이터가 없는 매칭 프로바이더는 항목 자체가 없음).
- **404 Not Found** — 해당 ID가 알려진 프로바이더나 계열을 가리키지 않음.

### `GET /v1/usage`

**활성화된** 모든 프로바이더의 레거시 UI 지향 스냅샷을 저장된 프로바이더 순서대로 반환.
이 라우트는 폐기 예정이지만 기존 연동은 계속 지원하며, 새 연동은 `/v1/limits` 사용 권장.
레거시 응답의 `fetchedAt`은 로컬 스냅샷 생성 시각.
마지막 정상 한도 조회 시각과 다를 수 있음.
Claude의 429 대기 중 한도 최신 여부는 `/v1/limits`의 `fetchedAt`·`expiresAt`·`stale`로 확인.

두 라우트 모두 렌더링된 같은 프로바이더 스냅샷을 읽음.
Claude·Codex·Antigravity의 초기화권은 응답 생성 시점에 이미 만료된 항목을 수량과 만료 목록에서 제외.
만료 시각이 없는 초기화권은 수량에 포함.
Antigravity가 초기화권을 10,000개 넘게 보고해 캐시만으로 만료 후 잔량을 계산할 수 없으면 다음 조회까지 해당 리소스와 행 생략.
HTTP 조회로 구독 타이머용 메시지 전송이나 새로 고침을 시작하지 않음.
따라서 iCloud 동기화가 켜져 있으면 둘 다 대시보드와 같은 iCloud 합산 사용량을 보게 되며, `/v1/usage`는 기존 UI 지향 형태를 반환하고 `/v1/limits`는 그 데이터를 안정적인 리소스 ID와 원시 스칼라 값으로 투영.
All Usage 레이아웃과 Accounts의 계정 표시 순서에 관계없이 활성화된 프로바이더에서 사용 가능한 계정 스냅샷을 반환.

- **200 OK** — JSON 배열(아직 아무것도 가져오지 않았으면 빈 `[]`일 수 있음).

### `GET /v1/usage/:id`

해당 ID가 가리키는 모든 프로바이더의 최신 스냅샷 반환(`/v1/limits/:id`와 같은 매칭).
비활성화된 프로바이더에도 동작.

- **200 OK** — JSON 배열, 스냅샷이 있는 매칭 프로바이더당 하나(아직 하나도 없으면 `[]`).
- **404 Not Found** — 해당 ID가 알려진 프로바이더나 계열을 가리키지 않음.

ID가 계정 하나를 가리켜도 클라이언트는 성공 응답을 배열로 처리.

### 그 외 모든 경우

다음 요청은 라우트 확인 전에 거부:

- 요청 헤더를 해석할 수 없거나 `Host`가 허용되지 않으면 **400** 반환.
- 요청 헤더와 `Host`가 유효해도 `Origin` 헤더가 있으면 **403** 반환.

요청 검증을 통과한 뒤에는 다음 기준으로 응답:

- 알려진 라우트의 `GET` 이외 메서드는 **405** 반환.
- 알 수 없는 라우트는 메서드와 관계없이 **404** 반환.

쿼리는 라우팅에 영향을 주지 않으며, 경로가 비어 있거나 쿼리만 있는 `GET` 요청은 **404** 반환.
쿼리에 지원 라우트 이름이 있어도 쿼리만 있는 요청은 알 수 없는 라우트로 로그 기록.
서버가 최대치인 동시 연결 16개를 이미 처리 중이면 요청에 **503** 반환 — 간격을 두고 재시도.

## Limits 응답 형식

```jsonc
{
  "schema": "openusage.limits.v1",
  "generatedAt": "2026-07-13T01:40:00.000Z",
  "providers": {
    "codex": {
      "displayName": "Codex",
      "plan": "Pro",
      "fetchedAt": "2026-07-13T01:39:30.000Z",
      "expiresAt": "2026-07-13T01:44:30.000Z",
      "stale": false,
      "resources": {
        "session": {
          "kind": "consumption",
          "unit": "percent",
          "used": 42,
          "limit": 100,
          "remaining": 58,
          "utilization": 0.42,
          "resetsAt": "2026-07-13T06:00:00.000Z",
          "windowSeconds": 18000
        },
        "credits": {
          "kind": "balance",
          "unit": "credits",
          "available": 821
        }
      }
    }
  },
  "errors": []
}
```

`kind`는 `consumption`(`used`) 또는 `balance`(`available`).
Claude의 `rateLimitResets`와 Antigravity의 `bankedResets`에서 `available`은 지금 사용할 수 없는 초기화권도 포함한 보유 수량.
진행률 리소스에는 `limit`과 `remaining` 포함.
`limit`이 양수이면 `utilization`에 사용량을 한도로 나눈 값 반환.
사용량이 한도를 넘으면 `utilization`은 1 초과 가능.
`limit`이 0이거나 나눗셈 결과가 유한한 숫자 범위를 벗어나면 `utilization`만 생략.
초기화·기간·만료 목록·`estimated` 필드는 프로바이더가 해당 개념을 제공할 때만 포함.
현재 값이 없는 프로바이더나 리소스는 0으로 만들어 내지 않고 생략.
한도 조회에 실패하고 한도·잔액이 없는 프로바이더는 로컬 지출 이력이 있어도 `limits`의 `providers`에서 생략.
마지막 정상 한도 조회 시각이 저장돼 있으면 `fetchedAt`에 해당 시각 사용.
해당 시각이 없으면 로컬 스냅샷 생성 시각 사용.
`expiresAt`은 `fetchedAt`에 일반 사용량 5분·Claude 15분을 더한 값.
응답 생성 시각이 `fetchedAt`보다 이르거나 `expiresAt` 이상이면 `stale`을 `true`로 표시.
Claude의 429 대기 중에도 캐시 유효 기간을 늘리지 않으며, 마지막 정상 한도 값이 없으면 `stale`로 표시.
현재 계정에 맞는 마지막 정상 한도 값이 있으면 새로 고침 실패 후에도 재사용하며, 오류는 `errors`에 `{"providerId":"…","message":"…"}` 형태로 포함.
계정 변경·신원 미확인에 따른 예외는 [캐싱 동작](/docs/local-http-api.md#캐싱-동작) 참조.
상한이 있는 진행률 리소스에서 `unit`은 프로바이더의 현재 지표 형식을 따름.
예를 들어 Cursor `totalUsage`는 백분율 기반 요금제에서는 `percent`, 요청 기반 Enterprise 요금제에서는 `requests`, Cursor가 달러 풀을 보고할 때는 `usd`.
Copilot `premiumCredits`는 할당량 사용 비율일 때 `percent`, 조직 관리 좌석의 개인 사용 크레딧 수일 때 `credits`.
개인 크레딧 수에는 `used`만 제공하며 `limit`, `remaining`, `utilization`은 생략.
`percent` 값은 프로바이더가 보고한 정밀도 그대로 반환.
Antigravity는 잔여 비율에서 계산하므로 `used`·`remaining`이 정수가 아닐 수 있으며, 표시할 때는 필요한 자릿수로 반올림.

### 공개 리소스

| 프로바이더 | 리소스 키 |
| --- | --- |
| Claude | `session`, `weekly`, `sonnet`, `fable`, `extraUsage`, `rateLimitResets` |
| Codex | `session`, `weekly`, `monthly`, `spark`, `sparkWeekly`, `sparkMonthly`, `credits`, `creditValue`, `individualCredits`, `rateLimitResets` |
| Cursor | `totalUsage`, `autoUsage`, `apiUsage`, `onDemand`, `requests`, `credits` |
| Antigravity | `geminiSession`, `geminiWeekly`, `nonGeminiSession`, `nonGeminiWeekly`, `argonWeekly`, `bankedResets` |
| Copilot | `premiumCredits`, `extraUsage`, `orgCredits`, `orgSpend`, `chat`, `completions` |
| DeepSeek | `balanceUSD` (단위 `usd`), `balanceCNY` (단위 `cny`) |
| Devin | `daily`, `weekly`, `extraUsageBalance` |
| Grok | `weekly`, `monthly` |
| Kimi | `session`, `weekly`, `totalUsage`, `extraUsage`, `extraUsageBalance` |
| Kiro | `credits` |
| OpenCode | 계정 실측(%) `goSession`, `goWeekly`, `goMonthly`. 로컬 추정(USD) `session`, `weekly`, `monthly` |
| OpenRouter | `credits`, `balance`, `keyLimit` |
| QwenCloud | 개인 Token Plan의 주기에 따라 `weekly` 또는 `monthly` (%) |
| Z.ai | `session`, `weekly`, `monthly`, `webSearches` |

차트, 색상, 부제목, 형식화된 배지, 레이아웃 상태, 과거 지출 기간은 이 계약에서 제외.
Codex의 결합된 Credits UI 행은 `credits`와 `creditValue` 두 스칼라 리소스로 분리.
`GET /v1/limits/deepseek`는 보고된 각 통화의 총잔액을 `available`에 숫자로 반환.
잔액이 0인 통화도 포함하며, 보고된 통화가 없으면 `resources`는 빈 객체.

## 레거시 Usage 응답 형식

```jsonc
{
  "providerId": "claude",
  "displayName": "Claude",
  "plan": "Team 5x",
  "lines": [
    {
      "type": "progress",
      "label": "Session",
      "used": 42.0,
      "limit": 100.0,
      "format": { "kind": "percent" },          // "dollars" 또는 "count"(+ "suffix")도 가능
      "resetsAt": "2026-03-26T13:00:00.161Z",   // 선택 사항
      "periodDurationMs": 18000000,             // 선택 사항
      "color": null
    },
    {
      "type": "text",
      "label": "Today",
      "value": "$5.17 · 9.2M tokens",
      "color": null,
      "subtitle": null
    },
    {
      "type": "badge",
      "label": "Pay as you go",
      "text": "2500 cap",
      "color": "#22c55e",
      "subtitle": null
    },
    {
      "type": "barChart",
      "label": "Usage Trend",
      "points": [
        { "label": "Mar 25", "value": 1200000.0, "valueLabel": "1.2M tokens" },
        { "label": "Mar 26", "value": 2400000.0, "valueLabel": "2.4M tokens" }
      ],
      "note": "Estimated from local Claude logs at API rates.",
      "color": null
    }
  ],
  "fetchedAt": "2026-03-26T11:16:29.000Z"
}
```

행 타입은 `progress`, `text`, `badge`, `barChart`.
`barChart` 행은 날짜별 `{ label, value, valueLabel? }`를 오래된 순으로 담은 `points` 배열과 선택적 `note`를 포함 — `value`는 해당 날의 토큰 수, `valueLabel`은 미리 형식화한 표시 값, `label`은 현지화한 월/일(예: "Mar 25").
`fetchedAt`은 로컬 스냅샷 생성 시각(ISO 8601).
Claude의 이전 한도를 재사용한 경우, 마지막 정상 한도 조회 시각과 다를 수 있음.
한도 최신 여부는 `/v1/limits`의 `fetchedAt`·`expiresAt`·`stale`로 확인.

지출 행에 마우스를 올렸을 때 나오는 앱 내 모델별 내역은 아직 이 API에 없음.
지출 행은 계속 동일한 `text` 행으로 직렬화되므로 기존 로컬 연동의 현재 형태 유지.
DeepSeek의 통화별 총잔액은 `text` 행의 `value`에 통화 코드와 서버가 보고한 금액 문자열을 반환.
예를 들어 `USD 0.0000000100`은 끝자리 0까지 유지.

두 응답 형식 모두에서 Claude·Codex의 `displayName`은 `Claude`·`Codex` 같은 프로바이더명 유지.
All Usage 레이아웃과 관계없이 루프백 HTTP 응답에 계정명이나 대시보드의 `{Provider}: {name}` 제목을 포함하지 않음.
신뢰된 1회 실행 CLI는 같은 스키마를 사용하지만 `displayName`에 해석된 Claude·Codex 계정명을 유지할 수 있음.
매칭은 이름이 아니라 `providerId`(또는 응답 객체의 키) 기준.

## 오류

```json
{ "error": "provider_not_found" }
```

코드: `bad_request`, `forbidden`, `provider_not_found`, `not_found`, `method_not_allowed`, `server_busy`.

요청 수신·응답 송신 중 상대 연결 초기화나 broken pipe는 진단에서 취소된 요청으로 집계하며, 그 외 전송 오류는 실패로 유지.

## 브라우저 경계 및 개인정보

서버는 루프백 인터페이스(`127.0.0.1`)에서만 수신하고 `Host`를 `127.0.0.1[:6736]` 또는 `localhost[:6736]`로 제한.
DNS rebinding과 임의 웹 페이지의 loopback 읽기를 막기 위해 `Origin`이 있는 요청을 거부하고 CORS 응답 헤더를 제공하지 않음.
따라서 `curl`과 native local app의 `GET` 연동은 유지되지만 브라우저 페이지와 CORS preflight는 지원하지 않음.
응답에는 메뉴 막대와 같은 사용량 수치가 포함될 수 있으나 인증 정보나 토큰은 제공하지 않음.

## 캐싱 동작

API는 앱이 보관한 프로바이더 스냅샷 조회.
새로 고침 실패 시 현재 계정의 마지막 정상 한도 값은 유지하며, 독립적으로 수집한 로컬 사용량 이력은 갱신 가능.
계정 신원이 바뀌면 이전 신원의 스냅샷 제외.
신원을 확인하지 못한 Claude 계정은 이전 캐시를 숨기며, 조회 실패 시 메모리에 남은 스냅샷도 제거.
해당 ID에 사용할 스냅샷이 없으면 `/v1/usage/:id`는 `200 OK`와 빈 배열 `[]` 반환.
[새로 고침 및 캐싱](/docs/refreshing.md) 참조.
