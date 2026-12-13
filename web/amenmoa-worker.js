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
  const titles = {
    PRAYER_GOAL: t('기도 목표 달성', 'Prayer goal achieved'),
    FOLLOW: t('새 팔로워가 생겼어요', 'You have a new follower'),
    TOPIC_HEART: t('내 기도제목에 새 하트', 'New heart on my prayer'),
    COMMENT: t('내 기도제목에 새 댓글', 'New comment on your prayer request'),
    REPLY: t('내 댓글에 새 답글', 'New reply to your comment'),
    GROUP_INVITE: t('새 모임 초대', 'New group invitation'),
    ROOM_START: t('기도방 시작', 'Prayer room opened'),
    ROOM_INVITE: t('라이브 기도방 초대', 'Live prayer room invitation'),
    MENTION: t('기도제목에 나를 태그했어요', 'You were mentioned in a prayer request'),
    MENTION_DIGEST: t('어제 나를 위한 기도', 'Yesterday’s prayers for you'),
    TOPIC_TIMER_START: t('누군가 내 기도제목으로 기도를 시작했어요', 'Someone started praying for your request'),
  };
  const title = Object.hasOwn(titles, payload?.kind) ? titles[payload.kind] : general.title;
  if (payload?.mode === 'HIDDEN') return general;
  if (payload?.mode === 'TITLE') return {title, body: ''};
  const subject = compactText(payload?.subject);
  const snippet = compactText(payload?.snippet);
  const quoted = subject ? `“${subject}”` : '';
  switch (payload?.kind) {
    case 'PRAYER_GOAL': {
      if (!subject || !/^\d+$/.test(snippet)) return {title, body: ''};
      const handle = subject.startsWith('@') ? subject : `@${subject}`;
      return {
        title,
        body: t(`${handle} 님이 오늘 기도 목표 ${snippet}분을 달성했어요.`,
          `${handle} reached today’s ${snippet}-minute prayer goal.`),
      };
    }
    case 'FOLLOW': {
      if (!subject) return general;
      const handle = subject.startsWith('@') ? subject : `@${subject}`;
      return {
        title,
        body: t(`${handle} 님이 팔로우했어요.`, `${handle} started following you.`),
      };
    }
    case 'TOPIC_HEART': {
      const actor = compactText(payload.actor);
      if (!actor) return general;
      const handle = actor.startsWith('@') ? actor : `@${actor}`;
      return {
        title,
        body: subject
          ? t(`${handle} 님이 ${quoted}에 하트를 눌렀어요.`, `${handle} liked your prayer ${quoted}.`)
          : t(`${handle} 님이 내 기도제목에 하트를 눌렀어요.`, `${handle} liked your prayer.`),
      };
    }
    case 'ROOM_INVITE': {
      const actor = compactText(payload.actor);
      const handle = actor && !actor.startsWith('@') ? `@${actor}` : actor;
      return {
        title,
        body: handle && subject
          ? t(`${handle} 님이 ${quoted} 기도방에 초대했어요.`, `${handle} invited you to the prayer room ${quoted}.`)
          : subject || general.body,
      };
    }
    case 'COMMENT':
    case 'REPLY':
      return {
        title,
        body: [subject, snippet].filter(Boolean).join('\n') || general.body,
      };
    case 'GROUP_INVITE':
    case 'ROOM_START':
    case 'MENTION':
      return {title, body: subject || general.body};
    case 'MENTION_DIGEST': {
      const day = /^\d{4}-\d{2}-\d{2}$/.test(subject) ? new Date(subject + 'T00:00:00Z') : null;
      const body = day && !Number.isNaN(day.valueOf())
        ? new Intl.DateTimeFormat(english ? 'en' : 'ko', {dateStyle: 'medium', timeZone: 'UTC'}).format(day)
        : general.body;
      return {title, body};
    }
    case 'TOPIC_TIMER_START': {
      const actor = compactText(payload.actor);
      const handle = actor && !actor.startsWith('@') ? `@${actor}` : actor;
      return {
        title,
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
      data: {id},
    });
  })());
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const id = event.notification.data?.id;
  const target = typeof id === 'string' && /^\d+$/.test(id)
    ? `/?notifications=1&notification=${id}`
    : '/?notifications=1';
  event.waitUntil(self.clients.openWindow(target));
});
