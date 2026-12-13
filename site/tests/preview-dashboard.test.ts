import assert from 'node:assert/strict';
import { test } from 'node:test';
import { initialPreviewState, setMetric, activateAccount, changePreference, restorePreviewState, moveMetric, orderedMetrics, setProviderEnabled, renameAccount } from '../src/data/preview-state.ts';
import { cards } from '../src/data/dashboard.ts';
import { providers } from '../src/data/providers.ts';
import { metricID } from '../src/data/metrics.ts';
import { priorityBoard, dashboardLines, menuBarItems, menuBarResetCountdown, menuBarText, softLimitAccountStatuses } from '../src/data/preview-dashboard.ts';

test('Priority separates low and spent limits and keeps pinned limits in one section', () => {
  let state = initialPreviewState();
  let board = priorityBoard(state);
  assert.ok(board.runningOut.some((line) => line.key === 'codex.weekly@account-1'));
  assert.ok(board.usedUp.some((line) => line.key === 'copilot.premium@default'));
  assert.equal(board.allClear, false);
  state = setMetric(state, 'codex.weekly', 'account-1', 'pin');
  state = setMetric(state, 'copilot.premium', 'default', 'pin');
  board = priorityBoard(state);
  assert.ok(board.pinned.some((line) => line.key === 'codex.weekly@account-1'));
  assert.ok(board.pinned.some((line) => line.key === 'copilot.premium@default'));
  assert.ok(!board.runningOut.some((line) => line.key === 'codex.weekly@account-1'));
  assert.ok(!board.usedUp.some((line) => line.key === 'copilot.premium@default'));
  assert.equal(board.allClear, false, 'Pinned warnings still count as matches');
});

test('Priority distinguishes hidden limits from providers with no reported limits', () => {
  let state = initialPreviewState();
  for (const line of dashboardLines(state)) {
    if (line.row.kind === 'bounded') state = setMetric(state, line.id, line.accountID, 'hide');
  }
  assert.ok(!dashboardLines(state).some((line) => line.row.kind === 'bounded'));
  assert.equal(priorityBoard(state).allClear, false);
  assert.equal(priorityBoard(state).noLimits, false);
  assert.equal(priorityBoard(state).hiddenLimits, true);

  for (const provider of state.enabledProviders) state = setProviderEnabled(state, provider, false);
  assert.equal(priorityBoard(state).noLimits, true);
  assert.equal(priorityBoard(state).hiddenLimits, false);
  // 모든 프로바이더에 예시가 있어 다시 켜면 숨긴 한도로 판단.
  const restored = priorityBoard(setProviderEnabled(state, 'cursor', true));
  assert.equal(restored.noLimits, false);
  assert.equal(restored.hiddenLimits, true);
});

test('hiding a metric unpins only that account while shared settings survive switching', () => {
  let state = setMetric(initialPreviewState(), 'claude.weekly', 'account-1', 'pin');
  state = setMetric(state, 'claude.weekly', 'account-2', 'pin');
  state = setMetric(state, 'claude.weekly', 'account-1', 'hide');
  assert.deepEqual(state.pinnedMetrics, ['claude.weekly@account-2']);
  assert.ok(!dashboardLines(state).some((line) => line.key === 'claude.weekly@account-1'));
  assert.ok(dashboardLines(state).some((line) => line.key === 'claude.weekly@account-2'));
  state = setMetric(state, 'claude.today', 'account-1', 'pin');
  state = activateAccount(state, 'claude', 'account-2');
  const shared = dashboardLines(state).filter((line) => line.id === 'claude.today');
  assert.equal(shared.length, 1);
  assert.equal(shared[0].accountID, 'account-2');
  assert.ok(state.pinnedMetrics.includes(shared[0].key));
  assert.deepEqual(restorePreviewState(JSON.parse(JSON.stringify(state))), state);
});

test('all descriptors start visible, have no pin cap, and omit unreported values', () => {
  let state = initialPreviewState();
  assert.deepEqual(state.hiddenMetrics, []);
  assert.deepEqual(state.pinnedMetrics, []);
  for (const id of ['claude.session', 'claude.weekly', 'claude.fable', 'claude.today']) state = setMetric(state, id, 'account-1', 'pin');
  assert.equal(state.pinnedMetrics.length, 4);
  assert.ok(!dashboardLines(state).some((line) => line.id === 'antigravity.argonWeekly'));
  assert.throws(() => setMetric(state, 'claude.trend', 'account-1', 'pin'));
  state = setMetric(state, 'claude.weekly', 'account-1', 'hide');
  assert.throws(() => setMetric(state, 'claude.weekly', 'account-1', 'pin'));
});

test('menu bar fills spare Priority slots with Used Up without counting them in overflow', () => {
  let state = changePreference(initialPreviewState(), 'menuBarLimit', 'Up to 1');
  state = changePreference(state, 'menuBarItems', 'Priority');
  const result = menuBarItems(state);
  assert.equal(result.items.length, 1);
  assert.ok(!result.items.some((line) => line.group === 'usedUp'));
  const board = priorityBoard(state);
  assert.equal(result.overflow, board.runningOut.length + board.useItOrLoseIt.length - 1);
  for (const line of [...board.runningOut, ...board.useItOrLoseIt]) state = setMetric(state, line.id, line.accountID, 'hide');
  const spare = menuBarItems(state);
  assert.equal(spare.items[0].group, 'usedUp');
  assert.equal(spare.overflow, 0);
  state = changePreference(state, 'menuBarItems', 'Pinned Only');
  assert.equal(menuBarItems(state).items.length, 0);
});

test('menu bar Bars excludes non-limit pins while explicit Used Up pins still count', () => {
  let state = changePreference(initialPreviewState(), 'menuBarItems', 'Pinned Only');
  state = changePreference(state, 'menuBarLimit', 'Up to 1');
  state = changePreference(state, 'iconStyle', 'Text');
  state = setMetric(state, 'claude.today', 'account-1', 'pin');
  state = setMetric(state, 'copilot.premium', 'default', 'pin');
  assert.equal(menuBarItems(state).overflow, 1);
  state = changePreference(state, 'iconStyle', 'Bars');
  assert.deepEqual(menuBarItems(state).items.map((line) => line.key), ['copilot.premium@default']);
  assert.equal(menuBarItems(state).overflow, 0);
  state = changePreference(state, 'menuBarLimit', 'App Icon Only');
  assert.deepEqual(menuBarItems(state), { items: [], overflow: 0 });
});

test('menu bar countdown uses the frozen reset time of active percent limits', () => {
  let state = initialPreviewState();
  state = setProviderEnabled(setProviderEnabled(state, 'kiro', true), 'opencode', true);
  const lines = dashboardLines(state);
  const session = lines.find((line) => line.key === 'codex.session@account-1');
  const weekly = lines.find((line) => line.key === 'codex.weekly@account-1');
  assert.ok(session?.row.kind === 'bounded');
  assert.ok(weekly?.row.kind === 'bounded');
  const { row } = session;
  assert.equal(menuBarResetCountdown(state, row), undefined);

  state = changePreference(state, 'menuBarResetCountdown', true);
  assert.equal(menuBarResetCountdown(state, row), '3h+');
  assert.equal(menuBarResetCountdown(state, weekly.row), '3d+');
  assert.equal(menuBarResetCountdown(state, { ...row, resetRelative: 'Resets in 32m' }), '32m');
  assert.equal(menuBarResetCountdown(state, { ...row, resetRelative: 'Resets in <1m' }), '<1m');
  assert.equal(menuBarResetCountdown(state, { ...row, resetRelative: 'Resets in 0m' }), undefined);
  assert.equal(menuBarResetCountdown(state, { ...row, resetRelative: undefined }), undefined);
  assert.equal(menuBarResetCountdown(state, { ...row, used: 0 }), '3h+');
  assert.equal(menuBarResetCountdown(state, { ...row, used: 0, notStarted: true }), undefined);
  for (const id of ['codex.resetWatch', 'codex.today', 'kiro.credits', 'opencode.monthly']) {
    const item = lines.find((line) => line.id === id);
    assert.ok(item, id);
    assert.equal(menuBarResetCountdown(state, item.row), undefined, id);
  }
  assert.equal(menuBarResetCountdown(changePreference(state, 'iconStyle', 'Bars'), row), undefined);
  assert.equal(menuBarResetCountdown(changePreference(state, 'menuBarLimit', 'App Icon Only'), row), undefined);
});

test('thresholds remain ordered and update Priority without changing sample values', () => {
  let state = changePreference(initialPreviewState(), 'warning', '20% left');
  state = changePreference(state, 'critical', '25% left');
  assert.equal(state.preferences.warning, '30% left');
  state = changePreference(state, 'warning', '20% left');
  assert.equal(state.preferences.critical, '15% left');
  assert.ok(!priorityBoard(state).runningOut.some((line) => line.key === 'claude.weekly@account-1'));
});

test('warning and critical visibility follow separate thresholds without changing urgency or alerts', () => {
  let state = restorePreviewState({ ...initialPreviewState(), preferences: { warningNotification: true, showBurningFast: false } });
  const shown = (key: string) => priorityBoard(state).runningOut.some((line) => line.key === key);
  const warning = 'claude.weekly@account-1';
  const critical = 'codex.weekly@account-1';
  assert.ok(shown(warning) && shown(critical));
  state = changePreference(state, 'showWarning', false);
  assert.ok(!shown(warning) && shown(critical));
  assert.equal(dashboardLines(state).find((line) => line.key === warning)?.severity, 'warning');
  state = changePreference(state, 'showCritical', false);
  assert.ok(!shown(critical));
  state = changePreference(state, 'showBurningFast', true);
  assert.ok(shown(critical), 'the critical fixture also qualifies as Burning Fast');
  state = changePreference(state, 'showWarning', true);
  assert.ok(shown(warning));
  assert.equal(state.preferences.warningNotification, true);
  assert.equal(state.preferences.criticalNotification, false);
  assert.deepEqual(restorePreviewState(JSON.parse(JSON.stringify(state))), state);
});

test('metric ordering preserves each account and common slots across scope boundaries', () => {
  let state = moveMetric(initialPreviewState(), 'claude', 'account-1', 'claude.weekly', 'claude.session');
  assert.equal(orderedMetrics(state, 'claude', 'account-1')[0].id, 'claude.weekly');
  assert.equal(orderedMetrics(state, 'claude', 'account-2')[0].id, 'claude.session');
  const dropIndex = orderedMetrics(state, 'claude', 'account-1').findIndex((row) => row.id === 'claude.today');
  state = moveMetric(state, 'claude', 'account-1', 'claude.weekly', 'claude.today');
  const saved = orderedMetrics(state, 'claude', 'account-1').map((row) => row.id);
  assert.equal(saved.indexOf('claude.weekly'), dropIndex);
  assert.ok(saved.indexOf('claude.today') < saved.indexOf('claude.weekly'));
  state = activateAccount(state, 'claude', 'account-2');
  assert.deepEqual(orderedMetrics(state, 'claude', 'account-1').map((row) => row.id), saved);
  assert.deepEqual(orderedMetrics(restorePreviewState(JSON.parse(JSON.stringify(state))), 'claude', 'account-1').map((row) => row.id), saved);
});

test('restored metric order is applied to the saved account and keeps shared slots', () => {
  const initial = initialPreviewState();
  const state = restorePreviewState({
    ...initial,
    metricOrder: { 'claude:account-1': ['claude.weekly'] },
  });
  const accountOrder = (preview: typeof initial, accountID: string) => dashboardLines(preview)
    .filter((line) => line.provider === 'claude' && line.accountID === accountID).map((line) => line.id);
  const original = accountOrder(initial, 'account-1');
  assert.deepEqual(accountOrder(state, 'account-1'), ['claude.weekly', 'claude.session', ...original.slice(2)]);
  assert.deepEqual(accountOrder(state, 'account-2'), accountOrder(initial, 'account-2'));
});

test('Soft Limit reports separate account readings and distinguishes estimates from measured quotas', () => {
  let state = initialPreviewState();
  state.accountOrder.codex = ['account-2', 'account-1'];
  for (const id of ['kiro', 'opencode', 'cursor']) state = setProviderEnabled(state, id, true);
  state = changePreference(state, 'softLimitWindow', 'Weekly');
  let statuses = softLimitAccountStatuses(state);
  assert.deepEqual(statuses.filter((row) => row.provider === 'codex').map(({ accountID, message }) => [accountID, message]), [
    ['account-2', '35% used'], ['account-1', '97% used · Soft limit reached'],
  ]);
  assert.ok(!statuses.some((row) => row.provider === 'kiro'));
  state = changePreference(state, 'softLimitWindow', 'Monthly');
  state = changePreference(state, 'softLimitThreshold', '35');
  statuses = softLimitAccountStatuses(state);
  assert.equal(statuses.find((row) => row.provider === 'kiro')?.message, '46% used · Soft limit reached');
  assert.equal(statuses.find((row) => row.provider === 'opencode')?.message, 'Estimated usage: 40%');
  assert.equal(statuses.find((row) => row.provider === 'cursor')?.message, '41% used · Soft limit reached');
  assert.deepEqual(statuses.filter((row) => row.provider === 'codex').map((row) => row.message), [
    'Quota not verified', 'Quota not verified',
  ]);
  assert.ok(!statuses.some((row) => row.provider === 'claude'));
  assert.deepEqual(softLimitAccountStatuses({ ...state, enabledProviders: [] }), []);
});

test('Soft Limit compares the unrounded quantity at a threshold boundary', () => {
  const state = changePreference(initialPreviewState(), 'softLimitThreshold', '98');
  const codex = cards.find((card) => card.provider === 'codex')!;
  const weekly = codex.always.find((row) => row.kind === 'bounded' && row.label === 'Weekly');
  assert.ok(weekly?.kind === 'bounded');
  for (const [used, limit, expected] of [
    [97.99, 100, '97.9% used'], [98, 100, '98% used · Soft limit reached'],
    [-1, 100, 'Quota not verified'], [10, 0, 'Quota not verified'], [NaN, 100, 'Quota not verified'], [10, Infinity, 'Quota not verified'],
    [Number.MAX_VALUE, Number.MIN_VALUE, 'Quota not verified'],
  ] as const) {
    const sample = { ...codex, always: [{ ...weekly, used, limit }], onDemand: [] };
    const statuses = softLimitAccountStatuses(state, [sample]);
    assert.equal(statuses.find((row) => row.provider === 'codex' && row.accountID === 'account-1')?.message, expected);
  }
});

test('each reported fixture row maps to a descriptor and rendered example', () => {
  let state = initialPreviewState();
  for (const card of cards) state = setProviderEnabled(state, card.provider, true);
  const lines = dashboardLines(state);
  for (const card of cards) {
    for (const row of [...card.always, ...card.onDemand]) {
      const id = metricID(card.provider, row.label);
      assert.ok(id, `${card.provider}: ${row.label}`);
      assert.ok(lines.some((line) => line.id === id && line.row.kind === row.kind), id);
    }
  }
  assert.deepEqual(orderedMetrics(state, 'claude', 'account-1').slice(2, 5).map((row) => row.id),
    ['claude.fable', 'claude.rateLimitResets', 'claude.trend']);
  assert.equal(lines.filter((line) => line.id === 'claude.rateLimitResets').length, 2);
  assert.equal(lines.filter((line) => line.id === 'codex.resetWatch').length, 1);
  assert.equal(lines.filter((line) => line.id === 'codex.rateLimitResets').length, 2);
});

test('shared Reset Watch follows the active account and preserves its forecast', () => {
  const initial = initialPreviewState();
  const forecasts = (state: typeof initial) => dashboardLines(state).filter((line) => line.id === 'codex.resetWatch');
  const before = forecasts(initial);
  assert.deepEqual(before.map((line) => line.accountID), ['account-1']);

  const changed = forecasts(activateAccount(initial, 'codex', 'account-2'));
  assert.deepEqual(changed.map((line) => line.accountID), ['account-2']);
  assert.deepEqual(changed[0].row, {
    kind: 'forecast', label: 'Reset Watch', probability: 65, voteShare: 72,
    resetAbsolute: 'By Oct 27 at 10:00', resetRelative: 'Within 20h 52m',
  });
  assert.deepEqual(before[0].row, changed[0].row);
});

test('Antigravity shows its Reset Watch without votes and banked resets in native order', () => {
  const lines = dashboardLines(initialPreviewState()).filter((line) => line.provider === 'antigravity');
  assert.deepEqual(lines.map((line) => line.id), [
    'antigravity.geminiPro', 'antigravity.geminiWeekly', 'antigravity.claude', 'antigravity.claudeWeekly',
    'antigravity.resetWatch', 'antigravity.bankedResets',
  ]);
  const forecast = lines.find((line) => line.id === 'antigravity.resetWatch')!.row;
  assert.equal(forecast.kind, 'forecast');
  assert.ok(forecast.kind === 'forecast' && forecast.voteShare === undefined);
  assert.deepEqual(lines.find((line) => line.id === 'antigravity.bankedResets')!.row,
    { kind: 'text', label: 'Banked Resets', values: ['2 held'] });
});

test('showing an account limit restores its warning without pinning it again', () => {
  const id = 'codex.weekly';
  const key = 'codex.weekly@account-1';
  let state = setMetric(initialPreviewState(), id, 'account-1', 'pin');
  assert.ok(priorityBoard(state).pinned.some((line) => line.key === key));

  state = setMetric(state, id, 'account-1', 'hide');
  assert.deepEqual(dashboardLines(state).filter((line) => line.id === id).map((line) => line.key), ['codex.weekly@account-2']);
  const hidden = priorityBoard(state);
  assert.ok(!hidden.pinned.some((line) => line.key === key));
  assert.ok(!hidden.runningOut.some((line) => line.key === key));

  state = setMetric(state, id, 'account-1', 'show');
  assert.equal(dashboardLines(state).filter((line) => line.id === id).length, 2);
  const shown = priorityBoard(state);
  assert.deepEqual(shown.runningOut.filter((line) => line.id === id).map((line) => line.key), [key]);
  assert.ok(!shown.pinned.some((line) => line.key === key));
});

test('every provider starts enabled with sample usage and disabled providers leave the dashboard', () => {
  const state = initialPreviewState();
  assert.deepEqual(state.enabledProviders, providers.map((provider) => provider.id));
  assert.deepEqual(cards.map((card) => card.provider), state.enabledProviders);
  const disabled = setProviderEnabled(state, 'codex', false);
  assert.ok(!dashboardLines(disabled).some((line) => line.provider === 'codex'));
});

test('dashboard restore rejects unknown metric ids, private scopes and unsupported pins', () => {
  const before = initialPreviewState();
  for (const key of ['codex.nonsense@account-1', 'codex.weekly@unknown', 'codex.trend@account-1', 'codex.weekly@account-1@extra']) {
    assert.throws(() => restorePreviewState({ ...before, hiddenMetrics: [key] }), key);
  }
  assert.throws(() => restorePreviewState({ ...before, pinnedMetrics: ['codex.trend'] }));
});


test('menu bar text separates account names, period badges, metric labels and private names', () => {
  let state = initialPreviewState();
  const line = dashboardLines(state).find((line) => line.key === 'claude.weekly@account-1');
  assert.ok(line);
  assert.deepEqual(menuBarText(state, line), {
    label: 'Weekly', accountLabel: false, badge: 'A1', accountName: 'Account 1', metricLabel: 'Weekly',
  });
  state = renameAccount(state, 'claude', 'account-1', 'Personal');
  state = changePreference(state, 'menuBarAccountNames', true);
  assert.deepEqual(menuBarText(state, line), {
    label: 'Personal', accountLabel: true, badge: '7d', accountName: 'Personal', metricLabel: 'Weekly',
  });
  state = changePreference(state, 'menuBarMetricLabels', false);
  assert.deepEqual(menuBarText(state, line), {
    label: 'Personal', accountLabel: true, badge: '', accountName: 'Personal', metricLabel: 'Weekly',
  });
  state = changePreference(state, 'privacyMode', true);
  assert.deepEqual(menuBarText(state, line), {
    label: '', accountLabel: false, badge: '', accountName: '', metricLabel: 'Weekly',
  });
  state = changePreference(state, 'menuBarMetricLabels', true);
  assert.equal(menuBarText(state, line).label, 'Weekly');
  const noAccount = dashboardLines(state).find((line) => line.key === 'claude.today');
  assert.ok(noAccount);
  assert.equal(menuBarText(state, noAccount).label, 'T');
  state = changePreference(state, 'privacyMode', false);
  assert.ok(line.row.kind === 'bounded');
  assert.equal(menuBarText(state, { ...line, row: { ...line.row, periodHours: 0.5 } }).badge, '30m');
  assert.equal(menuBarText(state, { ...line, row: { ...line.row, periodHours: 5 } }).badge, '5h');
});

test('menu bar accessibility and visible labels share the localized metric title', () => {
  const initial = initialPreviewState();
  const line = dashboardLines(initial).find((line) => line.key === 'claude.weekly@account-1');
  assert.ok(line);
  for (const [name, title] of [['계정 1', '주간'], ['アカウント1', '週間']]) {
    const localized = { accountName: name, metricLabel: (label: string) => label === 'Weekly' ? title : label };
    const text = menuBarText(initial, line, localized);
    assert.equal(text.label, title);
    assert.equal(text.accountName, name);
    assert.equal(text.metricLabel, title);
    const privateState = changePreference(initial, 'privacyMode', true);
    const hidden = menuBarText(privateState, line, localized);
    assert.equal(hidden.accountName, '');
    assert.equal(hidden.metricLabel, title);
  }
});
