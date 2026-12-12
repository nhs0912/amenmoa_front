// App releases are fetched from the network. This worker handles push only.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', () => {});
self.addEventListener('push', event => {
  event.waitUntil((async () => {
    const cache = await caches.open('amenmoa-preferences').catch(() => null);
    const language = await cache?.match('/amenmoa-language').catch(() => null);
    const english = (await language?.text()) === 'en';
    await self.registration.showNotification(english ? 'AmenMoa' : '아멘모아', {
      body: english ? 'You have a new notification.' : '새 알림이 도착했어요.',
      icon: '/icons/amenmoa-192.png',
      tag: 'amenmoa-notifications',
    });
  })());
});
self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil(self.clients.openWindow('/?notifications=1'));
});
