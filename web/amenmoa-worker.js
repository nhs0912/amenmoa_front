// App releases are fetched from the network. This worker handles push only.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', () => {});
self.addEventListener('push', event => {
  event.waitUntil(self.registration.showNotification('아멘모아', {
    body: '새 알림이 도착했어요.',
    icon: '/icons/amenmoa-192.png',
    tag: 'amenmoa-notifications',
  }));
});
self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil(self.clients.openWindow('/?notifications=1'));
});
