/* ことばの森 — Service Worker
   GitHub Pagesのサブパス配信に対応。アイコンは更新ごとに新しいファイル名を使用。 */
const CACHE_NAME = 'kotoba-no-mori-v16';
const OFFLINE_URLS = [
  './',
  './index.html',
  './manifest.json',
  './icon-20261204.svg',
  './icon-maskable-20261204.svg',
  './apple-touch-icon-20261204.png'
];

self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'SKIP_WAITING') self.skipWaiting();
});

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then((cache) => cache.addAll(OFFLINE_URLS))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((key) => key !== CACHE_NAME).map((key) => caches.delete(key))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;

  if (request.url.includes('getpantry.cloud')) {
    event.respondWith(fetch(request).catch(() => new Response(JSON.stringify({ board: [] }), {
      headers: { 'Content-Type': 'application/json' }
    })));
    return;
  }

  event.respondWith(
    fetch(request).then((response) => {
      if (response && response.status === 200 && new URL(request.url).origin === self.location.origin) {
        const copy = response.clone();
        caches.open(CACHE_NAME).then((cache) => cache.put(request, copy));
      }
      return response;
    }).catch(() => caches.match(request).then((cached) => {
      if (cached) return cached;
      if (request.mode === 'navigate') return caches.match('./index.html');
      return new Response('Offline', { status: 503 });
    }))
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of windows) {
      if ('focus' in client) return client.focus();
    }
    if (self.clients.openWindow) return self.clients.openWindow('./');
  })());
});
