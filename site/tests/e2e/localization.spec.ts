import { settingGroups } from '../../src/data/settings';
import type { Locator } from '@playwright/test';
import { test, expect, accountDetail, allUsage, openHome, openSettings } from './fixtures';

async function choose(app: Locator, id: string, value: string): Promise<void> {
  const group = settingGroups.find((group) => group.rows.some((row) => row.id === id))!;
  await app.locator(`button[data-settings-tab="${group.tab}"]`).click();
  const picker = app.locator(`[data-picker="${id}"]`);
  await picker.click();
  await app.locator(`[data-pick="${id}"][data-value="${value}"]`).click();
  await expect(picker).toBeFocused();
}

async function settings(app: Locator): Promise<void> {
  await app.locator('[data-options]').click();
  await app.locator('.am-optmenu [data-go="settings"]').click();
  await expect(app).toHaveAttribute('data-screen', 'settings');
}

test('subscription timer automation preview translates and restores the saved toggle', async ({ page }) => {
  await openHome(page);
  await openSettings(page);
  const app = page.locator('[data-mock]');
  const english = app.getByRole('switch', { name: 'Auto-Start Subscription Timers', exact: true });
  await expect(english).toBeChecked();
  await english.click();
  await expect(english).not.toBeChecked();
  await expect(app.locator('[data-pill]')).toHaveText('Preview value changed. Apply this setting in the Mac app.');

  for (const [language, label, info] of [
    ['한국어', '구독 타이머 자동 시작', '꺼도 사용량은 계속 갱신됩니다.'],
    ['日本語', 'サブスクリプションタイマーを自動開始', 'オフにしても使用量の更新は続きます。'],
  ]) {
    await choose(app, 'language', language);
    await expect(app.getByRole('switch', { name: label, exact: true })).not.toBeChecked();
    await expect(app.getByRole('button', { name: new RegExp(info) })).toHaveCount(1);
  }

  await page.reload();
  await expect(page.locator('html')).toHaveAttribute('data-ready', '1');
  await settings(app);
  await expect(app.getByRole('switch', { name: 'サブスクリプションタイマーを自動開始', exact: true })).not.toBeChecked();
});

test('Korean applies immediately to settings, accounts, dashboard details, and metric settings', async ({ page }) => {
  await openHome(page);
  const app = page.locator('[data-mock]');
  const documentStart = await page.evaluate(() => performance.timeOrigin);
  await openSettings(page);
  await choose(app, 'language', '한국어');
  await expect(app).toHaveAttribute('lang', 'ko');
  await expect(app).toHaveAttribute('data-screen', 'settings');
  expect(await page.evaluate(() => performance.timeOrigin)).toBe(documentStart);
  for (const download of await page.locator('[data-download]').all()) await expect(download).toContainText('다운로드');

  const screen = app.locator('[data-scr="settings"]');
  await expect(screen.locator('.am-topbar > b')).toHaveText('설정');
  await expect(screen.locator('[data-settings-group="general"] > b')).toHaveText('일반');
  await expect(screen.locator('[data-settings-group="privacy"] > b')).toHaveText('개인정보 보호');
  await expect(screen.locator('button[data-settings-tab="Advanced"]')).toHaveText('고급');
  await expect(screen.locator('[data-language-notice]')).toHaveText('이 미리보기에서는 언어가 즉시 바뀝니다. Mac 앱에서는 재시작 후 적용됩니다.');
  await expect(screen.getByRole('button', { name: '언어', exact: true })).toContainText('한국어');
  await screen.getByRole('button', { name: '단축키 지정', exact: true }).click();
  await expect(app.getByRole('status')).toHaveText('Mac 앱에서 전역 단축키를 지정하세요.');
  await screen.locator('button[data-settings-tab="Alerts"]').click();
  await expect(screen.getByRole('switch', { name: 'Claude 초기화권 만료 알림', exact: true })).not.toBeChecked();
  await expect(screen.getByRole('switch', { name: 'Antigravity 보관 초기화권 만료 알림', exact: true })).not.toBeChecked();

  await screen.locator('.am-back').click();
  await app.locator('[data-options]').click();
  await app.locator('.am-optmenu [data-go="accounts"]').click();
  await app.locator('[data-account-list] .am-open[data-go="account:codex:account-2"]').click();
  await app.locator('[data-scr="account:codex:account-2"] [data-account-switch]').click();
  const dialog = app.getByRole('dialog', { name: '계정을 전환할까요?' });
  await expect(dialog).toBeVisible();
  await expect(dialog.locator('[data-account-confirm-text]')).toHaveText('이 미리보기의 사용 계정을 계정 2로 바꿀까요? Mac의 로그인 상태는 그대로 유지됩니다.');
  await dialog.getByRole('button', { name: '취소', exact: true }).click();
  await app.locator('.am-scr:not([hidden]) .am-back').click();
  await app.locator('.am-scr:not([hidden]) .am-back').click();
  await app.locator('button[data-dashboard-tab="All Usage"][role="tab"]').click();

  const spend = app.locator('.am-spend-card');
  await expect(spend.getByRole('radio', { name: '오늘', exact: true })).toBeVisible();
  await expect(spend.locator('[data-state="today:tokens"] .am-ring-center')).toContainText('백만');

  const claude = app.locator('[data-card="claude-account-1"]');
  await expect(claude.locator('.am-reset-trigger')).toContainText('4개 보유');
  await claude.locator('.am-reset-trigger').click();
  const claudeDetails = claude.getByRole('dialog', { name: '한도 초기화권', exact: true });
  await expect(claudeDetails.locator('.am-reset-kind')).toHaveText(['전체', 'Fable', '5시간', '주간']);
  await expect(claudeDetails.locator('.am-reset-date').last()).toHaveText('만료일 미확인');
  await expect(claudeDetails.locator('.am-reset-countdown').last()).toHaveText('1개 보유');
  await claude.locator('.am-reset-trigger').click();

  const codex = app.locator('[data-card="codex-account-1"]');
  await expect(codex.locator('.am-account-caption [data-account-name]')).toHaveText('계정 1');
  await expect(codex.locator('[data-metric="codex.session"] .am-metric-label')).toHaveText('세션');
  const forecast = codex.locator('[data-metric="codex.resetWatch"]');
  await expect(forecast).toBeVisible();
  await expect(forecast.locator('.am-row-label > b')).toHaveText('초기화 예측');
  await expect(forecast.locator('.am-headline')).toHaveText('가능성 65%');
  await expect(forecast.getByRole('img', { name: '초기화 가능성 높음', exact: true })).toBeVisible();
  await expect(forecast.locator('.am-votes')).toHaveText('72%가 초기화 예상');
  await expect(forecast.locator('.am-votes')).toHaveAttribute('aria-label', '커뮤니티 투표 비율: 72%');
  await codex.locator('.am-reset-trigger').click();
  await expect(codex.locator('.am-reset-trigger')).toContainText('2개 사용 가능');
  const resetDetails = codex.getByRole('dialog', { name: '한도 초기화권', exact: true });
  await expect(resetDetails).toBeVisible();
  await expect(resetDetails.locator('.am-reset-date')).toHaveText(['10월 31일 10:00', '11월 7일 10:00']);
  await expect(resetDetails.locator('.am-reset-countdown')).toHaveText(['4일 20시간', '11일 20시간']);
  await codex.locator('.am-reset-trigger').click();
  await expect(resetDetails).toBeHidden();

  await app.locator('[data-options]').click();
  await app.locator('.am-optmenu [data-go="accounts"]').click();
  await app.locator('[data-account-list] .am-open[data-go="account:codex:account-1"]').click();
  const metrics = app.locator('[data-scr="account:codex:account-1"]');
  await expect(metrics.locator('.am-group > b')).toHaveText(['계정별 설정', '공통 설정']);
  await expect(metrics.getByRole('switch', { name: '초기화 예측', exact: true })).toBeVisible();
  await expect(metrics.locator('[data-pin="codex.session"]')).toHaveAttribute('aria-pressed', 'false');
});

test('Korean remains applied after display changes and restores on reload', async ({ page }) => {
  await openHome(page);
  const app = page.locator('[data-mock]');
  await openSettings(page);
  await choose(app, 'language', '한국어');
  await choose(app, 'timeFormat', '12-hour');
  await choose(app, 'showUsageAs', 'Left');
  await choose(app, 'allUsageLayout', 'Cards');
  await expect(app.locator('[data-picker="showUsageAs"]')).toContainText('남음');
  await expect(app.locator('[data-picker="allUsageLayout"]')).toContainText('카드');
  await app.locator('button[data-settings-tab="General"]').click();
  const timeFormat = app.locator('[data-picker="timeFormat"]');
  await expect(timeFormat).toBeVisible();
  await expect(timeFormat).toContainText('12시간제');
  await app.locator('[data-scr="settings"] .am-back').click();
  await app.locator('button[data-dashboard-tab="All Usage"][role="tab"]').click();

  const codex = app.locator('[data-card="codex-account-1"]');
  const session = codex.locator('[data-metric="codex.session"]');
  await expect(session.locator('.am-headline .l')).toHaveText('72%');
  await expect(session.locator('.abs-card')).toHaveText('오늘 오후 4:35 초기화');
  await expect(session.locator('.abs')).toHaveText('오후 4:35');
  const forecast = codex.locator('[data-metric="codex.resetWatch"]');
  await expect(forecast.locator('.abs-card')).toHaveText('10월 27일 오전 10:00까지');
  await expect(forecast.locator('.abs-card')).toBeVisible();
  await expect(forecast.locator('.abs')).toBeHidden();
  await forecast.locator('[data-toggle-reset]').click();
  await expect(forecast.locator('.rel')).toBeVisible();
  await expect(forecast.locator('.rel')).toHaveText('20시간 52분 이내');
  await expect(session.locator('.rel-card')).toHaveText('3시간 27분 후 초기화');

  await page.reload();
  await app.locator('button[data-dashboard-tab="All Usage"][role="tab"]').click();
  await expect(app).toHaveAttribute('lang', 'ko');
  await expect(app).toHaveAttribute('data-mode', 'left');
  await expect(app).toHaveAttribute('data-reset', 'relative');
  await expect(session.locator('.am-headline .l')).toHaveText('72%');
  await settings(app);
  await expect(app.locator('[data-picker="language"] [data-picker-value]')).toHaveText('한국어');
  await expect(app.locator('[data-picker="language"] [data-picker-value]')).toHaveAttribute('lang', 'ko');
  await expect(app.locator('[data-picker="timeFormat"]')).toContainText('12시간제');
  await expect(app.locator('[data-picker="resetTimes"]')).toContainText('남은 시간');
  expect(await page.evaluate(() => JSON.parse(localStorage.getItem('openusage.site.preview.v1')!).preferences))
    .toMatchObject({ language: '한국어', timeFormat: '12-hour', showUsageAs: 'Left', resetTimes: 'Countdown' });
});

test('language cycles through Korean, Japanese, and English across interactive and tour screens', async ({ page }) => {
  await openHome(page);
  const app = page.locator('[data-mock]');
  const tour = page.locator('[data-tour-mock]');
  const sheet = page.locator('[data-tour-sheet]');
  const downloads = page.locator('[data-download]');
  // 다운로드 링크는 페이지 본문 문구라 미리보기 언어와 무관하게 한국어 유지.
  const expectKoreanDownloads = async () => { for (const link of await downloads.all()) await expect(link).toHaveText('다운로드'); };
  await expectKoreanDownloads();
  await openSettings(page);
  await app.getByRole('switch', { name: 'Beta Updates', exact: true }).click();
  for (const [language, locale, title, label, sheetTitle, labsLabel] of [
    ['한국어', 'ko', '설정', '언어', 'Claude 계정 추가', '실험실'],
    ['日本語', 'ja', '設定', '言語', 'Claude アカウントを追加', 'ラボ'],
    ['English', 'en', 'Settings', 'Language', 'Add Claude Account', 'Labs'],
  ]) {
    await choose(app, 'language', language);
    for (const root of [app, tour, sheet]) await expect(root).toHaveAttribute('lang', locale);
    await expect(app.locator('[data-scr="settings"] .am-topbar > b')).toHaveText(title);
    await expect(app.getByRole('tab', { name: labsLabel, exact: true })).toBeVisible();
    const betaInfo = app.getByRole('button', { name: new RegExp(labsLabel) });
    await betaInfo.focus();
    await expect(betaInfo.getByRole('tooltip')).toBeVisible();
    await expect(betaInfo.getByRole('tooltip')).toContainText(labsLabel);
    await expect(app.locator('[data-picker="language"]')).toHaveAttribute('aria-label', label);
    await expect(app.locator('[data-picker="language"] [data-picker-value]')).toHaveText(language);
    await expect(app.locator('[data-picker="language"] [data-picker-value]')).toHaveAttribute('lang', locale);
    await expect(sheet.locator('.tour-sheet-head > b')).toHaveText(sheetTitle);
    await expectKoreanDownloads();
  }
  await expect(app.locator('[data-language-notice]')).toHaveText('This preview changes language immediately. The Mac app applies it after restarting.');
  await app.locator('[data-scr="settings"] .am-back').click();
  await app.locator('button[data-dashboard-tab="All Usage"][role="tab"]').click();
  const codex = app.locator('[data-card="codex-account-1"]');
  await expect(codex.locator('.am-account-caption [data-account-name]')).toHaveText('Account 1');
  await expect(codex.getByRole('img', { name: 'Reset chance is high', exact: true })).toBeVisible();
  await expect(codex.locator('.am-forecast .am-headline')).toHaveText('65% chance');
  await expect(codex.locator('.am-forecast .abs')).toHaveText('Tue 10:00');
  await expect(app.locator('.am-spend-card [data-period="today"]')).toHaveText('Today');
});

test('Japanese Codex reset credit counts match the menu bar accessibility label', async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem('openusage.site.preview.v1', JSON.stringify({
    preferences: { language: '日本語', menuBarItems: 'Pinned Only' },
    activeAccounts: {}, pinnedMetrics: ['codex.rateLimitResets@account-1'],
  })));
  await openHome(page);
  const app = page.locator('[data-mock]');
  await settings(app);
  await app.locator('[data-settings-tab="Display"]').click();
  const item = app.locator('[data-menu-bar-preview]').getByRole('img');
  await expect(item).toContainText('2回利用可能');
  await expect(item).toHaveAccessibleName('Codex アカウント1 制限リセット権 2回利用可能');
});

test('localized switch actions preserve the saved custom account name', async ({ page }) => {
  await openHome(page);
  const app = page.locator('[data-mock]');
  await accountDetail(page, 'codex', 'account-2');
  const detail = app.locator('[data-scr="account:codex:account-2"]');
  const input = detail.locator('[data-rename-input]');
  await input.fill('Today');
  await input.press('Enter');
  await expect(detail.locator('.am-topbar > b')).toHaveText('Codex: Today');
  await detail.locator('.am-back').click();
  await app.locator('[data-scr="accounts"] .am-back').click();

  for (const [language, menuText, confirmation] of [
    ['한국어', 'Codex 사용: Today', '이 미리보기의 사용 계정을 Today로 바꿀까요? Mac의 로그인 상태는 그대로 유지됩니다.'],
    ['日本語', 'Codexを使用: Today', 'このプレビューでTodayを使用しますか？Macのログイン状態は変わりません。'],
  ]) {
    await settings(app);
    await choose(app, 'language', language);
    await app.locator('[data-scr="settings"] .am-back').click();
    await page.reload();
    await allUsage(page);
    const card = app.locator('[data-card="codex-account-2"]');
    await card.locator('[data-account-actions-trigger]').click({ button: 'right' });
    const action = card.locator('[data-account-switch]');
    await expect(action).toHaveText(menuText);
    await action.click();
    await expect(app.locator('[data-account-confirm-text]')).toHaveText(confirmation);
    await app.locator('[data-account-cancel]').click();
  }
});
