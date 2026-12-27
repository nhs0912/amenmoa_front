import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const worker = readFileSync(new URL('../web/amenmoa-worker.js', import.meta.url), 'utf8');

async function showNotification(payload, appLanguage, browserLanguage = 'ko-KR') {
  const listeners = {};
  let shown;
  vm.runInNewContext(worker, {
    self: {
      navigator: {language: browserLanguage},
      addEventListener: (event, listener) => { listeners[event] = listener; },
      registration: {showNotification: async (title, options) => { shown = {title, ...options}; }},
    },
    caches: {open: async () => ({
      match: async () => appLanguage ? {text: async () => appLanguage} : undefined,
    })},
  });
  let pending;
  listeners.push({
    data: payload === undefined ? undefined : {json: () => payload},
    waitUntil: promise => { pending = promise; },
  });
  await pending;
  return shown;
}

test('the selected app language controls detailed follower previews', async () => {
  const event = {id: '26', kind: 'FOLLOW', subject: 'prayerfriend'};
  const english = await showNotification(event, 'en', 'ko-KR');
  assert.equal(english.title, 'You have a new follower');
  assert.equal(english.body, '@prayerfriend started following you.');
  assert.equal(english.lang, 'en');
  assert.equal(english.tag, 'amenmoa-notification-26');

  const korean = await showNotification(event, 'ko', 'en-US');
  assert.equal(korean.body, '@prayerfriend 님이 팔로우했어요.');
  assert.equal(korean.lang, 'ko');
});

test('delivery without a preview displays a general notification in the app language', async () => {
  const english = await showNotification(undefined, 'en');
  assert.equal(english.body, 'You have a new notification.');
  const korean = await showNotification({kind: 'UNKNOWN'}, 'ko', 'en-US');
  assert.equal(korean.body, '새 알림이 도착했어요.');
});

test('short comment previews include the prayer title and excerpt', async () => {
  const comment = {kind: 'COMMENT', subject: 'Prayer request', snippet: 'Thinking of you.\nI’m praying.'};
  const result = await showNotification(comment, 'en');
  assert.equal(result.title, 'New comment on your prayer request');
  assert.equal(result.body, 'Prayer request\nThinking of you. I’m praying.');
});

test('heart previews name the person and the prayer in the selected language', async () => {
  const payload = {kind: 'TOPIC_HEART', actor: 'grace', subject: 'Peace'};
  assert.equal((await showNotification(payload, 'en')).body, '@grace liked your prayer “Peace”.');
  assert.equal((await showNotification(payload, 'ko')).body, '@grace 님이 “Peace”에 하트를 눌렀어요.');
});

test('a prayer start preview names its sender when shared', async () => {
  const payload = {kind: 'TOPIC_TIMER_START', actor: 'eunhae', subject: 'Peace'};
  assert.equal((await showNotification(payload, 'en')).body, '@eunhae started praying for “Peace”.');
  assert.equal((await showNotification(payload, 'ko')).body, '@eunhae 님이 “Peace”으로 기도를 시작했어요.');
  assert.equal(
    (await showNotification({...payload, actor: '은혜 (@eunhae)'}, 'ko')).body,
    '은혜 (@eunhae) 님이 “Peace”으로 기도를 시작했어요.',
  );
  assert.equal((await showNotification({...payload, actor: null}, 'en')).body, 'Someone started praying for “Peace”.');
});

test('a prayer finish preview includes the friend name and prayer duration', async () => {
  const payload = {kind: 'TOPIC_TIMER_FINISH', actor: '은혜 (@eunhae)', subject: '가족 건강', snippet: '185'};
  assert.equal((await showNotification(payload, 'ko')).body, '은혜 (@eunhae) 님이 “가족 건강”으로 3분 5초 기도했어요.');
  assert.equal((await showNotification({...payload, actor: 'eunhae'}, 'en')).body, '@eunhae prayed for “가족 건강” for 3m 5s.');
});

test('title-only and hidden previews never render supplied content', async () => {
  const payload = {id: '37', kind: 'COMMENT', subject: 'private', snippet: 'private'};
  const title = await showNotification({...payload, mode: 'TITLE'}, 'en');
  assert.equal(title.title, 'New comment on your prayer request');
  assert.equal(title.body, '');
  const hidden = await showNotification({...payload, mode: 'HIDDEN'}, 'en');
  assert.equal(hidden.body, 'You have a new notification.');
  assert.equal(hidden.data.id, '37');
});

test('notification clicks pass only a numeric receipt ID to the same-origin inbox route', async () => {
  const handlers = {};
  const opened = [];
  vm.runInNewContext(worker, {self: {
    addEventListener: (name, handler) => { handlers[name] = handler; },
    clients: {openWindow: path => { opened.push(path); return Promise.resolve(); }},
  }});
  for (const id of ['42', 'https://example.org/']) {
    handlers.notificationclick({notification: {data: {id}, close() {}}, waitUntil() {}});
  }
  assert.deepEqual(opened, ['/?notifications=1&notification=42', '/?notifications=1']);
});

test('prayer goal push shows the sender and target duration only in full previews', async () => {
  const event = {id: '65', kind: 'PRAYER_GOAL', subject: 'grace', snippet: '20'};
  const korean = await showNotification(event, 'ko', 'en-US');
  assert.equal(korean.title, '기도 목표 달성');
  assert.equal(korean.body, '@grace 님이 오늘 기도 목표 20분을 달성했어요.');
  const english = await showNotification(event, 'en', 'ko-KR');
  assert.equal(english.title, 'Prayer goal achieved');
  assert.equal(english.body, '@grace reached today’s 20-minute prayer goal.');
  assert.equal((await showNotification({...event, mode: 'TITLE'}, 'en')).body, '');
  assert.equal((await showNotification({...event, mode: 'HIDDEN'}, 'en')).body,
    'You have a new notification.');
});

test('live prayer invitations use the sender and room name only in full previews', async () => {
  const payload = {kind: 'ROOM_INVITE', subject: 'Evening Prayer', actor: 'grace'};
  const english = await showNotification(payload, 'en');
  assert.equal(english.title, 'Live prayer room invitation');
  assert.equal(english.body, '@grace invited you to the prayer room “Evening Prayer”.');
  assert.equal((await showNotification(payload, 'ko')).body, '@grace 님이 “Evening Prayer” 기도방에 초대했어요.');
  assert.equal((await showNotification({...payload, mode: 'TITLE'}, 'en')).body, '');
});

test('Japanese app language localizes notification previews', async () => {
  const show = await showNotification({kind: 'FOLLOW', subject: 'grace'}, 'ja', 'en-US');
  assert.equal(show.title, '新しいフォロワー');
  assert.equal(show.body, '@grace さんがあなたをフォローしました。');
  assert.equal(show.lang, 'ja');
});

test('prayer answers respect preview mode and never display the answer text', async () => {
  const event = {id: '42', kind: 'PRAYER_ANSWER', subject: 'Topic', snippet: 'private answer'};
  for (const language of ['ko', 'en', 'ja']) {
    const full = await showNotification(event, language);
    assert.equal(full.body, 'Topic');
    const title = await showNotification({...event, mode: 'TITLE'}, language);
    assert.equal(title.body, '');
    assert.equal(title.title, full.title);
    const hidden = await showNotification({...event, mode: 'HIDDEN'}, language);
    assert.notEqual(hidden.title, full.title);
    assert.ok(!hidden.body.includes('Topic'));
  }
});

test('new login previews respect privacy and open a scoped review, never a logout URL', async () => {
  const event = {kind: 'NEW_LOGIN', deviceId: '42', subject: 'iPhone · Safari', mode: 'FULL'};
  const full = await showNotification(event, 'ko');
  assert.match(full.body, /iPhone · Safari/);
  assert.equal((await showNotification({...event, mode: 'TITLE'}, 'ja')).body, '');
  assert.equal((await showNotification({...event, mode: 'HIDDEN'}, 'en')).body, 'You have a new notification.');
  const handlers = {};
  const opened = [];
  vm.runInNewContext(worker, {self: {
    addEventListener: (name, handler) => { handlers[name] = handler; },
    clients: {openWindow: path => { opened.push(path); return Promise.resolve(); }},
  }});
  for (const data of [full.data, {deviceId: '42&redirect=example'}]) {
    handlers.notificationclick({notification: {data, close() {}}, waitUntil() {}});
  }
  assert.deepEqual(opened, ['/?loginDevice=42', '/?notifications=1']);
});
