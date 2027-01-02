// App releases are fetched from the network. This worker handles push only.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', () => {});

function compactText(value) {
  return typeof value === 'string' ? value.replace(/\s+/g, ' ').trim() : '';
}

function formatDuration(totalSeconds, language) {
  const seconds = Math.max(0, Math.floor(totalSeconds));
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  const rem = seconds % 60;
  if (language === 'en') {
    if (hours > 0) return minutes > 0 ? `${hours}h ${minutes}m` : `${hours}h`;
    if (minutes > 0) return rem > 0 ? `${minutes}m ${rem}s` : `${minutes}m`;
    return `${rem}s`;
  }
  if (language === 'ja') {
    if (hours > 0) return minutes > 0 ? `${hours}時間${minutes}分` : `${hours}時間`;
    if (minutes > 0) return rem > 0 ? `${minutes}分${rem}秒` : `${minutes}分`;
    return `${rem}秒`;
  }
  if (hours > 0) return minutes > 0 ? `${hours}시간 ${minutes}분` : `${hours}시간`;
  if (minutes > 0) return rem > 0 ? `${minutes}분 ${rem}초` : `${minutes}분`;
  return `${rem}초`;
}

function notificationCopy(payload, language) {
  const t = (ko, en, ja) => language === 'ja' ? ja : language === 'en' ? en : ko;
  const general = {title: t('아멘모아', 'AmenMoa', 'アーメンモア'), body: t('새 알림이 도착했어요.', 'You have a new notification.', '新しい通知が届きました。')};
  const titles = {
    PRAYER_GOAL: t('기도 목표 달성', 'Prayer goal achieved', '祈りの目標達成'),
    NEW_LOGIN: t('새 기기에서 로그인했어요', 'New device sign-in', '新しい端末からログイン'),
    FOLLOW: t('새 팔로워가 생겼어요', 'You have a new follower', '新しいフォロワー'),
    ANSWER_REMINDER: t('그동안의 기도를 돌아볼까요?', 'Would you like to reflect on your prayer?', 'これまでの祈りを振り返ってみませんか？'),
    PRAYER_ANSWER: t('함께 기도한 제목에 응답이 왔어요', 'An update on a prayer you prayed for', '一緒に祈った課題に応答がありました'),
    TOPIC_HEART: t('내 기도제목에 새 하트', 'New heart on my prayer', '祈りのリクエストに新しいハート'),
    TAG_COMMENT: t('태그된 기도제목에 새 댓글이 달렸어요', 'New comment on a prayer you’re tagged in', 'タグ付けされた祈りに新しいコメントがあります'),
    TAG_REACTION: t('태그된 기도제목에 새 반응이 있어요', 'New reaction to a prayer you’re tagged in', 'タグ付けされた祈りに新しいリアクションがあります'),
    COMMENT: t('내 기도제목에 새 댓글', 'New comment on your prayer request', '祈りのリクエストに新しいコメント'),
    REPLY: t('내 댓글에 새 답글', 'New reply to your comment', 'コメントに新しい返信'),
    GROUP_REQUEST: t('새 모임 가입 요청이 있어요', 'New group join request', 'グループへの参加申請が届きました'),
    GROUP_APPROVED: t('모임 가입이 승인됐어요', 'Your group request was approved', 'グループへの参加が承認されました'),
    GROUP_REJECTED: t('모임 가입 요청이 거절됐어요', 'Your group request was declined', 'グループへの参加申請が却下されました'),
    GROUP_REMOVED: t('모임에서 내보내졌어요', 'You were removed from a group', 'グループから退出となりました'),
    GROUP_INVITE: t('새 모임 초대', 'New group invitation', 'グループへの招待'),
    ROOM_START: t('기도방 시작', 'Prayer room opened', '祈りの部屋が開始'),
    ROOM_INVITE: t('라이브 기도방 초대', 'Live prayer room invitation', 'ライブ祈りの部屋への招待'),
    MENTION: t('기도제목에 나를 태그했어요', 'You were mentioned in a prayer request', '祈りのリクエストでメンションされました'),
    MENTION_DIGEST: t('어제 나를 위한 기도', 'Yesterday’s prayers for you', 'あなたのための昨日の祈り'),
    TOPIC_TIMER_START: t('누군가 내 기도제목으로 기도를 시작했어요', 'Someone started praying for your request', 'あなたのリクエストのために祈りが始まりました'),
    TOPIC_TIMER_FINISH: t('친구가 내 기도제목으로 기도를 마쳤어요', 'A friend finished praying for your request', '友達があなたの祈りを終えました'),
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
          `${handle} reached today’s ${snippet}-minute prayer goal.`, `${handle} さんが今日の目標 ${snippet}分を達成しました。`),
      };
    }
    case 'NEW_LOGIN':
      return {title, body: subject + ' · ' + t('본인이 아닌가요? 눌러서 로그아웃하세요.', 'Not you? Tap to sign out this device.', '心当たりがない場合はタップしてログアウト。')};
    case 'FOLLOW': {
      const follower = compactText(payload.actor) || subject;
      if (!follower) return {title, body: ''};
      const handle = follower.startsWith('@') ? follower : `@${follower}`;
      return {
        title,
        body: t(`${handle} 님이 팔로우했어요.`, `${handle} started following you.`, `${handle} さんがあなたをフォローしました。`),
      };
    }
    case 'ANSWER_REMINDER':
    case 'PRAYER_ANSWER': return {title, body: subject || ''};
    case 'TOPIC_HEART': {
      const actor = compactText(payload.actor);
      if (!actor) return general;
      const handle = actor.startsWith('@') ? actor : `@${actor}`;
      return {
        title,
        body: subject
          ? t(`${handle} 님이 ${quoted}에 하트를 눌렀어요.`, `${handle} liked your prayer ${quoted}.`, `${handle} さんが祈りのリクエスト「${subject}」にハートを送りました。`)
          : t(`${handle} 님이 내 기도제목에 하트를 눌렀어요.`, `${handle} liked your prayer.`, `${handle} さんがあなたの祈りのリクエストにハートを送りました。`),
      };
    }
    case 'ROOM_INVITE': {
      const actor = compactText(payload.actor);
      const handle = actor && !actor.startsWith('@') ? `@${actor}` : actor;
      return {
        title,
        body: handle && subject
          ? t(`${handle} 님이 ${quoted} 기도방에 초대했어요.`, `${handle} invited you to the prayer room ${quoted}.`, `${handle} さんが祈りの部屋「${subject}」に招待しました。`)
          : subject || general.body,
      };
    }
    case 'TAG_REACTION':
      return {title, body: [payload.actor && '@' + payload.actor, subject].filter(Boolean).join(' · ') || general.body};
    case 'TAG_COMMENT':
    case 'COMMENT':
    case 'REPLY':
      return {
        title,
        body: [subject, snippet].filter(Boolean).join('\n') || general.body,
      };
    case 'GROUP_REQUEST':
    case 'GROUP_APPROVED':
    case 'GROUP_REJECTED':
    case 'GROUP_REMOVED':
    case 'GROUP_INVITE':
    case 'ROOM_START':
    case 'MENTION':
      return {title, body: subject || general.body};
    case 'MENTION_DIGEST': {
      const day = /^\d{4}-\d{2}-\d{2}$/.test(subject) ? new Date(subject + 'T00:00:00Z') : null;
      const body = day && !Number.isNaN(day.valueOf())
        ? new Intl.DateTimeFormat(language, {dateStyle: 'medium', timeZone: 'UTC'}).format(day)
        : general.body;
      return {title, body};
    }
    case 'TOPIC_TIMER_START': {
      const actor = compactText(payload.actor);
      const handle = actor ? (actor.includes('@') ? actor : `@${actor}`) : '';
      return {
        title,
        body: handle && subject
          ? t(`${handle} 님이 ${quoted}으로 기도를 시작했어요.`, `${handle} started praying for ${quoted}.`, `${handle} さんが「${subject}」のために祈り始めました。`)
          : subject
            ? t(`누군가 ${quoted}으로 기도를 시작했어요.`, `Someone started praying for ${quoted}.`, `「${subject}」のために祈りが始まりました。`)
            : general.body,
      };
    }
    case 'TOPIC_TIMER_FINISH': {
      const actor = compactText(payload.actor);
      const handle = actor ? (actor.includes('@') ? actor : `@${actor}`) : '';
      const duration = /^\d+$/.test(snippet) && Number(snippet) > 0
        ? formatDuration(Number(snippet), language)
        : '';
      return {
        title,
        body: handle && subject && duration
          ? t(`${handle} 님이 ${quoted}으로 ${duration} 기도했어요.`, `${handle} prayed for ${quoted} for ${duration}.`, `${handle} さんが「${subject}」のために${duration}祈りました。`)
          : handle && subject
            ? t(`${handle} 님이 ${quoted}으로 기도를 마쳤어요.`, `${handle} finished praying for ${quoted}.`, `${handle} さんが「${subject}」の祈りを終えました。`)
            : subject || general.body,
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
    const locale = /^ja\b/i.test(language ?? '') ? 'ja' : /^en\b/i.test(language ?? '') ? 'en' : 'ko';
    let payload;
    try {
      payload = event.data?.json();
    } catch (_) { /* Display a general notification if details are unavailable. */ }
    const {title, body} = notificationCopy(payload, locale);
    const id = typeof payload?.id === 'string' && /^\d+$/.test(payload.id) ? payload.id : 'general';
    const deviceId = payload?.kind === 'NEW_LOGIN' && /^[1-9][0-9]{0,18}$/.test(payload.deviceId) ? String(payload.deviceId) : null;
    await self.registration.showNotification(title, {
      body,
      lang: locale,
      icon: '/icons/amenmoa-192.png',
      tag: deviceId ? `login-${deviceId}` : `amenmoa-notification-${id}`,
      data: deviceId ? {deviceId} : {id},
    });
  })());
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const id = event.notification.data?.id;
  const deviceId = event.notification.data?.deviceId;
  const target = /^[1-9][0-9]{0,18}$/.test(deviceId) ? `/?loginDevice=${deviceId}` : typeof id === 'string' && /^\d+$/.test(id)
    ? `/?notifications=1&notification=${id}`
    : '/?notifications=1';
  event.waitUntil(self.clients.openWindow(target));
});
