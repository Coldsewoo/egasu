// 공개용 예시 사용량. 계정명·상태는 공통 예시 계정 목록에서 가져옴.
// 손으로 적는 것은 앱이 실제로 받는 입력(used/limit/경과율/시각)뿐.
// 심각도·pace 문구·헤드라인은 demo.ts의 paceView/boundedView가 앱 규칙대로 계산.
import type { Row } from './demo.ts';
import { providerMetrics } from './metrics.ts';
import { accountFamilies, type DemoAccount } from './accounts.ts';

export interface QuickLink {
  label: string;
  href: string;
}

/** 계정별 예시. family 계정 순서와 같은 위치의 값으로 카드 기본값을 대체. */
export interface AccountSample {
  plan?: string;
  always: Row[];
  onDemand?: Row[];
}

export interface Card {
  id: string;
  icon: string;
  /** 지표 id의 앞부분(ProviderAccountID.family). 마크 이름과 우연히 같아도 별개 축이라 따로 적음. */
  provider: string;
  /** 프로바이더 섹션 제목. */
  title: string;
  /** ProviderPlanBadge. 배지가 아니라 .secondary 평문. 없으면 렌더하지 않음. */
  plan?: string;
  /** 공개 예시의 등록 계정명. */
  account?: string;
  accountID?: string;
  accountOptions?: DemoAccount[];
  always: Row[];
  onDemand: Row[];
  /** 두 번째 계정부터의 예시. 첫 계정은 카드 기본값 사용. onDemand는 같은 라벨만 대체. */
  accounts?: AccountSample[];
  links: QuickLink[];
}

/** 한도를 보고하지 않는 행은 No data로 유지하고 렌더 단계에서 숨김. */
export function cardRows(card: Card): Row[] {
  const supplied = [...card.always, ...card.onDemand];
  return providerMetrics[card.provider].rows.map((metric) => supplied.find((row) => row.label === metric.title)
    ?? { kind: 'text', label: metric.title, values: ['No data'] });
}

// elapsed는 pace 투영(used / elapsed)의 입력이라 화면 문구를 되돌려 정한 값.
// 예: Session 46% 사용에 elapsed 0.56 → 투영 82 → "~18% left at reset".
// 초기화 시각·남은 시간은 예시 기준 시각 10월 26일(월) 13:08에 맞춤.
// 구성은 실행 중인 앱 화면 기준. 일부 수치만 예시용으로 조정.
const weekdayReset = { resetAbsolute: 'Resets Oct 30 at 09:00', resetRelative: 'Resets in 3d 19h' };
const sessionReset = { resetAbsolute: 'Resets today at 16:10', resetRelative: 'Resets in 3h 2m' };
const monthlyReset = { resetAbsolute: 'Resets Nov 10 at 10:00', resetRelative: 'Resets in 15d' };

export const cards: Card[] = [
  {
    id: 'claude',
    icon: 'claude',
    provider: 'claude',
    title: 'Claude',
    plan: 'Pro',
    always: [
      // 여유 있게 소비 중 — 파랑.
      { kind: 'bounded', label: 'Session', periodHours: 5, used: 46, limit: 100, elapsed: 0.56,
        resetAbsolute: 'Resets today at 15:20', resetRelative: 'Resets in 2h 12m' },
      // 남은 양이 경고 기준(30% left) 이하지만 소비 속도는 완만 — Priority의 Running Out.
      { kind: 'bounded', label: 'Weekly', periodHours: 168, used: 76, limit: 100, elapsed: 0.8,
        resetAbsolute: 'Resets Oct 27 at 22:00', resetRelative: 'Resets in 1d 8h' },
    ],
    onDemand: [
      { kind: 'text', label: 'Rate Limit Resets', values: ['4 held'] },
      { kind: 'trend', label: 'Usage Trend', bars: [0.12, 0.18, 0.1, 0.24, 0.14, 0.08, 0.15, 0.35, 0.24, 0.16, 0.52, 0.31, 0.28, 0.19, 0.42, 0.71, 0.39, 0.28, 0.44, 0.21, 0.33, 0.88, 0.6, 0.34, 0.45, 0.29, 0.51, 0.38, 0.63, 0.25] },
      { kind: 'text', label: 'Today', values: ['$32.27', '74.6M tokens'] },
      { kind: 'text', label: 'Yesterday', values: ['$41.30', '52.1M tokens'] },
      { kind: 'text', label: 'Last 30 Days', values: ['$812.40', '1.1B tokens'] },
    ],
    accounts: [
      {
        plan: 'Pro',
        always: [
          { kind: 'bounded', label: 'Session', periodHours: 5, used: 12, limit: 100, elapsed: 0.39, ...sessionReset },
          { kind: 'bounded', label: 'Weekly', periodHours: 168, used: 35, limit: 100, elapsed: 0.52,
            resetAbsolute: 'Resets Oct 29 at 21:00', resetRelative: 'Resets in 3d 7h' },
        ],
        onDemand: [
          { kind: 'text', label: 'Rate Limit Resets', values: ['1 held'] },
        ],
      },
    ],
    links: [
      { label: 'Status', href: 'https://status.claude.com/' },
      { label: 'Dashboard', href: 'https://claude.ai/settings/usage' },
    ],
  },
  {
    id: 'codex',
    icon: 'codex',
    provider: 'codex',
    title: 'Codex',
    plan: 'Pro Max',
    always: [
      { kind: 'bounded', label: 'Session', periodHours: 5, used: 28, limit: 100, elapsed: 0.31,
        resetAbsolute: 'Resets today at 16:35', resetRelative: 'Resets in 3h 27m' },
      // 리셋 전에 한도 초과 예상 — 빨강 + 소진 예상 시각.
      { kind: 'bounded', label: 'Weekly', periodHours: 168, used: 97, limit: 100, elapsed: 0.9, runOutAt: 'today at 15:07',
        resetAbsolute: 'Resets Oct 30 at 10:23', resetRelative: 'Resets in 3d 21h' },
    ],
    onDemand: [
      { kind: 'trend', label: 'Usage Trend', bars: [0.1, 0.16, 0.08, 0.22, 0.15, 0.27, 0.18, 0.61, 0.33, 0.28, 0.44, 0.24, 0.19, 0.79, 0.46, 0.32, 0.35, 0.21, 0.14, 0.92, 0.56, 0.41, 0.25, 0.58, 0.38, 0.2, 0.32, 0.7, 0.26, 0.16] },
      { kind: 'forecast', label: 'Reset Watch', probability: 65, voteShare: 72,
        resetAbsolute: 'By Oct 27 at 10:00', resetRelative: 'Within 20h 52m' },
      { kind: 'text', label: 'Rate Limit Resets', values: ['2 available'] },
      { kind: 'text', label: 'Extra Usage', values: ['$659.08', '16.5K credits'] },
      { kind: 'text', label: 'Today', values: ['$61.46', '73.7M tokens'] },
      { kind: 'text', label: 'Yesterday', values: ['$18.92', '27.4M tokens'] },
      { kind: 'text', label: 'Last 30 Days', values: ['$356.75', '486M tokens'] },
    ],
    accounts: [
      {
        plan: 'Plus',
        always: [
          { kind: 'bounded', label: 'Session', periodHours: 5, used: 42, limit: 100, elapsed: 0.65,
            resetAbsolute: 'Resets today at 16:35', resetRelative: 'Resets in 3h 27m' },
          { kind: 'bounded', label: 'Weekly', periodHours: 168, used: 35, limit: 100, elapsed: 0.65,
            resetAbsolute: 'Resets Oct 30 at 10:23', resetRelative: 'Resets in 3d 21h' },
        ],
        onDemand: [
          { kind: 'text', label: 'Rate Limit Resets', values: ['1 available'] },
          { kind: 'text', label: 'Extra Usage', values: ['$189.08', '4.7K credits'] },
        ],
      },
    ],
    links: [
      { label: 'Status', href: 'https://status.openai.com/' },
      { label: 'Dashboard', href: 'https://platform.openai.com/usage' },
    ],
  },
  {
    id: 'cursor',
    icon: 'cursor',
    provider: 'cursor',
    title: 'Cursor',
    plan: 'Pro',
    always: [
      { kind: 'bounded', label: 'Total Usage', periodHours: 30 * 24, used: 38, limit: 100, elapsed: 0.5, ...monthlyReset },
      { kind: 'bounded', label: 'Auto Usage', periodHours: 30 * 24, used: 24, limit: 100, elapsed: 0.5, ...monthlyReset },
      { kind: 'bounded', label: 'API Usage', periodHours: 30 * 24, used: 41, limit: 100, elapsed: 0.5, ...monthlyReset },
    ],
    // Total Spend 예시(demo.ts spendInput)와 같은 서버 보고 비용.
    onDemand: [
      { kind: 'text', label: 'Yesterday', values: ['$6.40'] },
      { kind: 'text', label: 'Last 30 Days', values: ['$84.00'] },
    ],
    links: [],
  },
  {
    id: 'antigravity',
    icon: 'antigravity',
    provider: 'antigravity',
    // 계정 family가 아니라 계정명·선택 메뉴가 없음.
    title: 'Antigravity',
    plan: 'Pro',
    always: [
      // 아직 첫 메시지를 보내지 않은 session 창.
      { kind: 'bounded', label: 'Session', periodHours: 5, used: 0, limit: 100, elapsed: 0, notStarted: true },
      // 절반 미만 사용에 하루 안에 초기화 — Priority의 Use It or Lose It.
      { kind: 'bounded', label: 'Weekly', periodHours: 168, used: 42, limit: 100, elapsed: 0.889,
        resetAbsolute: 'Resets tomorrow at 08:52', resetRelative: 'Resets in 19h 44m' },
    ],
    onDemand: [
      { kind: 'bounded', label: 'Claude', periodHours: 5, used: 41, limit: 100, elapsed: 0.62,
        resetAbsolute: 'Resets tomorrow at 08:52', resetRelative: 'Resets in 19h 44m' },
      { kind: 'bounded', label: 'Claude Weekly', periodHours: 168, used: 58, limit: 100, elapsed: 0.889,
        resetAbsolute: 'Resets tomorrow at 08:52', resetRelative: 'Resets in 19h 44m' },
      // 활성 watch strong의 고정 예측값. 커뮤니티 투표가 없어 투표율 없음.
      { kind: 'forecast', label: 'Reset Watch', probability: 80,
        resetAbsolute: 'By today at 18:00', resetRelative: 'Within 4h 52m' },
      { kind: 'text', label: 'Banked Resets', values: ['2 held'] },
    ],
    links: [],
  },
  {
    id: 'copilot',
    icon: 'copilot',
    provider: 'copilot',
    title: 'Copilot',
    plan: 'Individual',
    always: [
      // 월간 크레딧 소진 — Priority의 Used Up.
      { kind: 'bounded', label: 'Credits', periodHours: 30 * 24, used: 100, limit: 100, elapsed: 0.81,
        resetAbsolute: 'Resets Nov 1 at 09:00', resetRelative: 'Resets in 5d 19h' },
    ],
    onDemand: [],
    links: [],
  },
  {
    id: 'deepseek',
    icon: 'deepseek',
    provider: 'deepseek',
    title: 'DeepSeek',
    always: [
      { kind: 'text', label: 'Balance (USD)', values: ['USD 18.42'] },
      { kind: 'text', label: 'Balance (CNY)', values: ['CNY 36.50'] },
      { kind: 'text', label: 'API Access', values: ['Available'] },
    ],
    onDemand: [],
    links: [],
  },
  {
    id: 'devin',
    icon: 'devin',
    provider: 'devin',
    title: 'Devin',
    always: [
      { kind: 'bounded', label: 'Daily', periodHours: 24, used: 12, limit: 100, elapsed: 0.17,
        resetAbsolute: 'Resets tomorrow at 09:00', resetRelative: 'Resets in 19h 52m' },
      { kind: 'bounded', label: 'Weekly', periodHours: 168, used: 38, limit: 100, elapsed: 0.45, ...weekdayReset },
    ],
    onDemand: [
      { kind: 'text', label: 'Extra Balance', values: ['$12.50 left'] },
    ],
    links: [],
  },
  {
    id: 'grok',
    icon: 'grok',
    provider: 'grok',
    title: 'Grok',
    always: [
      { kind: 'bounded', label: 'Weekly', periodHours: 168, used: 31, limit: 100, elapsed: 0.45, ...weekdayReset },
    ],
    onDemand: [
      { kind: 'text', label: 'Extra Usage', values: ['$25.00 cap'] },
    ],
    links: [],
  },
  {
    id: 'kimi',
    icon: 'kimi',
    provider: 'kimi',
    title: 'Kimi',
    always: [
      { kind: 'bounded', label: 'Session', periodHours: 5, used: 18, limit: 100, elapsed: 0.39, ...sessionReset },
      { kind: 'bounded', label: 'Total Usage', periodHours: 30 * 24, used: 65, limit: 100, elapsed: 0.71,
        resetAbsolute: 'Resets Nov 4 at 09:00', resetRelative: 'Resets in 8d 19h' },
      { kind: 'text', label: 'Extra Usage', values: ['$4.20 spent'] },
      { kind: 'text', label: 'Extra Balance', values: ['$15.80 left'] },
    ],
    onDemand: [],
    links: [],
  },
  {
    id: 'kiro',
    icon: 'kiro',
    provider: 'kiro',
    title: 'Kiro',
    always: [
      { kind: 'bounded', label: 'Credits', periodHours: 30 * 24, unit: 'count', used: 23, limit: 50, elapsed: 0.5, ...monthlyReset },
    ],
    onDemand: [],
    links: [],
  },
  {
    id: 'openai-api',
    icon: 'codex',
    provider: 'openai-api',
    title: 'OpenAI API',
    always: [
      { kind: 'text', label: 'Last 30 Days', values: ['USD 128.4'] },
      { kind: 'text', label: 'Billing Scope', values: ['Organization'] },
      { kind: 'text', label: 'Credit Balance', values: ['Unavailable'] },
      { kind: 'text', label: 'Last Updated', values: ['2026-10-26 13:05:00 UTC'] },
    ],
    onDemand: [],
    links: [],
  },
  {
    id: 'opencode',
    icon: 'opencode',
    provider: 'opencode',
    title: 'OpenCode',
    plan: 'Go',
    always: [
      { kind: 'bounded', label: 'Monthly', periodHours: 30 * 24, unit: 'dollars', estimated: true, used: 24, limit: 60, elapsed: 0.5, ...monthlyReset },
    ],
    onDemand: [],
    links: [],
  },
  {
    id: 'openrouter',
    icon: 'openrouter',
    provider: 'openrouter',
    title: 'OpenRouter',
    plan: 'Pay as you go',
    always: [
      { kind: 'text', label: 'Balance', values: ['$23.36 left'] },
    ],
    onDemand: [
      { kind: 'text', label: 'Today', values: ['$0.42'] },
      { kind: 'text', label: 'This Week', values: ['$3.18'] },
      { kind: 'text', label: 'This Month', values: ['$11.64'] },
    ],
    links: [],
  },
  {
    id: 'qwencloud',
    icon: 'cloud',
    provider: 'qwencloud',
    title: 'QwenCloud',
    always: [
      { kind: 'bounded', label: 'Weekly', periodHours: 168, used: 22, limit: 100, elapsed: 0.45, ...weekdayReset },
      { kind: 'bounded', label: 'Monthly', periodHours: 30 * 24, used: 30, limit: 100, elapsed: 0.5, ...monthlyReset },
    ],
    onDemand: [],
    links: [],
  },
  {
    id: 'zai',
    icon: 'zai',
    provider: 'zai',
    title: 'Z.ai',
    always: [
      { kind: 'bounded', label: 'Session', periodHours: 5, used: 15, limit: 100, elapsed: 0.39, ...sessionReset },
      { kind: 'bounded', label: 'Weekly', periodHours: 168, used: 27, limit: 100, elapsed: 0.45, ...weekdayReset },
    ],
    onDemand: [
      { kind: 'bounded', label: 'Web Searches', periodHours: 30 * 24, unit: 'count', used: 120, limit: 1000, elapsed: 0.5, ...monthlyReset },
    ],
    links: [],
  },
];

export function accountCardVariants(card: Card): Card[] {
  const family = accountFamilies.find((entry) => entry.id === card.provider);
  if (!family) return [card];
  return family.profiles.map((profile, index) => {
    const sample = index === 0 ? undefined : card.accounts?.[index - 1];
    return {
      ...card,
      id: `${card.id}-${profile.id}`,
      accountID: profile.id,
      account: profile.name,
      accountOptions: family.profiles,
      plan: sample ? sample.plan : card.plan,
      always: sample?.always ?? card.always,
      // 공통 지표(추세·Reset Watch·지출)는 사용 중 계정에만 보이므로 계정 값과 함께 유지.
      onDemand: sample?.onDemand
        ? [...sample.onDemand, ...card.onDemand.filter((row) => !sample.onDemand!.some((own) => own.label === row.label))]
        : card.onDemand,
    };
  });
}
