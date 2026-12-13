// App releases are fetched from the network. This worker handles push only.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', () => {});

function compactText(value) {
  return typeof value === 'string' ? value.replace(/\s+/g, ' ').trim() : '';
}

function notificationCopy(payload, english) {
  const t = (ko, en) => english ? en : ko;
  const general = {title: t('아멘모아', 'AmenMoa'), body: t('새 알림이 도착했어요.', 'You have a new notification.')};
  const subject = compactText(payload?.subject);
  const snippet = compactText(payload?.snippet);
  const quoted = subject ? `“${subject}”` : '';
  switch (payload?.kind) {
    case 'FOLLOW': {
      if (!subject) return general;
      const handle = subject.startsWith('@') ? subject : `@${subject}`;
      return {
        title: t('새 팔로워', 'New follower'),
        body: t(`${handle} 님이 팔로우했어요.`, `${handle} started following you.`),
      };
    }
    case 'TOPIC_HEART': {
      const actor = compactText(payload.actor);
      if (!actor) return general;
      const handle = actor.startsWith('@') ? actor : `@${actor}`;
      return {
        title: t('내 기도제목에 새 하트', 'New heart on your prayer'),
        body: subject
          ? t(`${handle} 님이 ${quoted}에 하트를 눌렀어요.`, `${handle} liked your prayer ${quoted}.`)
          : t(`${handle} 님이 내 기도제목에 하트를 눌렀어요.`, `${handle} liked your prayer.`),
      };
    }
    case 'COMMENT':
    case 'REPLY':
      return {
        title: payload.kind === 'COMMENT' ? t('새 댓글', 'New comment') : t('새 답글', 'New reply'),
        body: [quoted, snippet].filter(Boolean).join(' · ') || general.body,
      };
    case 'GROUP_INVITE':
      return {
        title: t('새 모임 초대', 'Group invitation'),
        body: subject ? t(`${quoted} 모임에 초대받았어요.`, `You were invited to ${quoted}.`) : general.body,
      };
    case 'ROOM_START':
      return {
        title: t('기도방 시작', 'Prayer room started'),
        body: subject ? t(`${quoted} 기도방이 열렸어요.`, `The ${quoted} prayer room is open.`) : general.body,
      };
    case 'MENTION':
      return {
        title: t('기도제목에 나를 태그했어요', 'You were mentioned in a prayer'),
        body: subject ? t(`${quoted} 기도글에서 회원님을 태그했어요.`, `You were mentioned in ${quoted}.`) : general.body,
      };
    case 'MENTION_DIGEST':
      return {
        title: t('나를 위한 기도 요약', 'Prayers for you'),
        body: t('알림함에서 기도제목별 참여 인원과 기도 시간을 확인하세요.',
          'See how many people prayed and for how long in your inbox.'),
      };
    case 'TOPIC_TIMER_START': {
      const actor = compactText(payload.actor);
      const handle = actor && !actor.startsWith('@') ? `@${actor}` : actor;
      return {
        title: t('기도 시작', 'Prayer started'),
        body: handle && subject
          ? t(`${handle} 님이 ${quoted}으로 기도를 시작했어요.`, `${handle} started praying for ${quoted}.`)
          : subject
            ? t(`누군가 ${quoted}으로 기도를 시작했어요.`, `Someone started praying for ${quoted}.`)
            : general.body,
      };
    }
    default:
      return general;
  }
}

self.addEventListener('push', event => {
  event.waitUntil((async () => {
    const cache = await caches.open('amenmoa-preferences').catch(() => null);
    const response = await cache?.match('/amenmoa-language').catch(() => null);
    const language = (await response?.text().catch(() => null)) ?? self.navigator.language;
    const english = /^en\b/i.test(language ?? '');
    let payload;
    try {
      payload = event.data?.json();
    } catch (_) { /* Display a general notification if details are unavailable. */ }
    const {title, body} = notificationCopy(payload, english);
    const id = typeof payload?.id === 'string' && /^\d+$/.test(payload.id) ? payload.id : 'general';
    await self.registration.showNotification(title, {
      body,
      lang: english ? 'en' : 'ko',
      icon: '/icons/amenmoa-192.png',
      tag: `amenmoa-notification-${id}`,
    });
  })());
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil(self.clients.openWindow('/?notifications=1'));
});
