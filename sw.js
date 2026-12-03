/* ことばの森 — Service Worker
   GitHub Pages サブディレクトリ対応（相対パス使用） */

const CACHE_NAME = 'kotoba-no-mori-v12';
const OFFLINE_URLS = [
  './',
  './index.html',
  './manifest.json',
  './icon.svg?v=20261203',
  './favicon.ico?v=20261203',
  './favicon-32.png?v=20261203',
  './apple-touch-icon-v2.png?v=20261203',
  './apple-touch-icon-v2.png?v=20261203',
  './icon-maskable.svg?v=20261203',
  './icon-192.png?v=20261203',
  './icon-512.png?v=20261203',
  './favicon-32.png?v=20261203'
];

/* 新しいWorkerへの即時切り替え要求 */
self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'SKIP_WAITING') {
    self.skipWaiting();
  }
});

/* インストール時: コアファイルをキャッシュ */
self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => {
      return cache.addAll(OFFLINE_URLS).catch((err) => {
        console.warn('SW install cache failed:', err);
      });
    }).then(() => self.skipWaiting())
  );
});

/* アクティベーション時: 古いキャッシュを削除 */
self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) => {
      return Promise.all(
        keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k))
      );
    }).then(() => self.clients.claim())
  );
});

/* フェッチ: ネットワーク優先、失敗時キャッシュ */
self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;

  /* Pantry API へのリクエストはキャッシュしない */
  if (req.url.includes('getpantry.cloud')) {
    event.respondWith(
      fetch(req).catch(() => {
        return new Response(JSON.stringify({ board: [] }), {
          headers: { 'Content-Type': 'application/json' }
        });
      })
    );
    return;
  }

  event.respondWith(
    fetch(req)
      .then((res) => {
        if (res && res.status === 200) {
          const clone = res.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(req, clone));
        }
        return res;
      })
      .catch(() => {
        return caches.match(req).then((cached) => {
          if (cached) return cached;
          if (req.mode === 'navigate') return caches.match('./index.html');
          return new Response('Offline', { status: 503 });
        });
      })
  );
});
/* 通知をタップしたら、既存のアプリ画面へ戻す */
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
