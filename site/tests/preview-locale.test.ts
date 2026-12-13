import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createTranslator, parseStrings, type PreviewLocale } from '../src/data/preview-locale.ts';
import { previewTranslations } from '../src/data/preview-translations.ts';

function translator(locale: PreviewLocale) {
  const table = Object.assign({}, ...['Common', 'Errors', 'Accounts', 'Customize', 'Dashboard', 'Metrics', 'Settings']
    .map((name) => parseStrings(readFileSync(new URL(`../../Sources/Egasu/Resources/Localization/${locale}.lproj/${name}.strings`, import.meta.url), 'utf8'))));
  if (locale !== 'en') Object.assign(table, Object.fromEntries(Object.entries(previewTranslations).map(([key, values]) => [key, values[locale]])));
  return createTranslator(table, locale);
}

test('native resources translate nested reset times, usage, and account labels', () => {
  const ko = translator('ko');
  assert.equal(ko('By Oct 27 at 10:00 AM'), '10월 27일 오전 10:00까지');
  assert.equal(ko('Resets today at 3:07 PM'), '오늘 오후 3:07 초기화');
  assert.equal(ko('Resets in 4d 17h'), '4일 17시간 후 초기화');
  assert.equal(ko('Within 18h 30m'), '18시간 30분 이내');
  assert.equal(ko('~29% left at reset'), '초기화 시 약 29% 남음');
  assert.equal(ko('3% used / 97% left'), '3% 사용 / 97% 남음');
  assert.equal(ko('Community vote share: 72%'), '커뮤니티 투표 비율: 72%');
  assert.equal(translator('ja')('Community vote share: 72%'), 'コミュニティの投票の割合: 72%');
  assert.equal(ko('Claude Account 1'), 'Claude 계정 1');
  assert.equal(ko('Expires Oct 31 at 10:00'), '10월 31일 10:00 만료');
  assert.equal(translator('ja')('Expires Oct 31 at 10:00'), '10月31日 10:00に期限切れ');
  assert.equal(ko('Use Account 2 in this demo? Your Mac’s sign-in will stay unchanged.'),
    '이 미리보기의 사용 계정을 계정 2로 바꿀까요? Mac의 로그인 상태는 그대로 유지됩니다.');
});

test('native positional arguments preserve values in Korean and Japanese', () => {
  const ko = translator('ko');
  assert.equal(ko('Total cost $6.39 across 2 providers'), '공급자 2개의 총비용 $6.39');
  assert.equal(translator('ja')('Resets in 4d 17h'), '4日 17時間後にリセット');
  assert.equal(translator('en')('Resets today at 15:07'), 'Resets today at 15:07');
  assert.equal(ko('  Codex  '), '  Codex  ');
  assert.equal(ko('$7.29/MTok'), '$7.29/MTok');
});

test('Soft Limit translates observed and estimated percentages in Korean and Japanese', () => {
  const ko = translator('ko');
  const ja = translator('ja');
  assert.equal(ko('97.5% used · Soft limit reached'), '97.5% 사용 · 소프트 한도 도달');
  assert.equal(ja('97.5% used · Soft limit reached'), '97.5% 使用 · ソフト上限に到達');
  assert.equal(ko('Estimated usage: 40%'), '추정 사용량 40%');
  assert.equal(ja('Estimated usage: 40%'), '推定使用率 40%');
});

test('standalone reset countdowns use native compact durations in Korean and Japanese', () => {
  const ko = translator('ko');
  const ja = translator('ja');
  for (const [source, korean, japanese] of [
    ['4d 20h', '4일 20시간', '4日 20時間'],
    ['11d 20h', '11일 20시간', '11日 20時間'],
    ['18h 30m', '18시간 30분', '18時間 30分'],
    ['4m', '4분', '4分'],
    ['4d+', '4일+', '4日+'],
    ['3h+', '3시간+', '3時間+'],
    ['<1m', '1분 미만', '1分未満'],
    ['Codex 28%, Resets in 3h+', 'Codex 28%, 3시간+ 후 초기화', 'Codex 28%、3時間+後にリセット'],
    ['11mo 30d', '11개월 30일', '11か月 30日'],
    ['1y 11mo', '1년 11개월', '1年 11か月'],
  ]) {
    assert.equal(ko(source), korean);
    assert.equal(ja(source), japanese);
  }
});

test('compact weekday reset clocks follow the ICU order for each locale', () => {
  assert.equal(translator('ko')('Fri 10:23 AM'), '(금) 오전 10:23');
  assert.equal(translator('ja')('Fri 10:23'), '10:23 (金)');
  assert.equal(translator('en')('Fri 10:23'), 'Fri 10:23');
});
