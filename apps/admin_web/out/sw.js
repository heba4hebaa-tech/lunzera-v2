/* LUNZERA Admin — Service Worker (W7)
   cache-first للملفات الثابتة، network-first للتنقّل (الصفحات). */
const VERSION = 'lunzera-admin-v1';
const STATIC_CACHE = `${VERSION}-static`;
const PAGE_CACHE = `${VERSION}-pages`;

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(STATIC_CACHE).then((cache) =>
      Promise.allSettled([
        cache.add('/'),
        cache.add('/manifest.json'),
        cache.add('/icon.svg'),
      ]),
    ).then(() => self.skipWaiting()),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => !k.startsWith(VERSION)).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;

  const url = new URL(req.url);
  // لا نخزّن استدعاءات الـAPI إطلاقاً (مصادقة + بيانات حيّة).
  if (url.pathname.includes('/api/') || url.origin !== self.location.origin) return;

  // التنقّل: network-first مع احتياطي من الكاش.
  if (req.mode === 'navigate') {
    event.respondWith(
      fetch(req)
        .then((res) => {
          const copy = res.clone();
          caches.open(PAGE_CACHE).then((c) => c.put(req, copy)).catch(() => {});
          return res;
        })
        .catch(() => caches.match(req).then((hit) => hit || caches.match('/'))),
    );
    return;
  }

  // الملفات الثابتة: cache-first مع تحديث في الخلفية.
  const isStatic = url.pathname.startsWith('/_next/static/') ||
    url.pathname.endsWith('.css') || url.pathname.endsWith('.js') ||
    url.pathname.endsWith('.svg') || url.pathname.endsWith('.png') ||
    url.pathname.endsWith('.woff2') || url.pathname === '/manifest.json';

  if (isStatic) {
    event.respondWith(
      caches.match(req).then((hit) => {
        if (hit) {
          fetch(req).then((res) => { if (res && res.ok) caches.open(STATIC_CACHE).then((c) => c.put(req, res.clone())); }).catch(() => {});
          return hit;
        }
        return fetch(req).then((res) => {
          if (res && res.ok) {
            const copy = res.clone();
            caches.open(STATIC_CACHE).then((c) => c.put(req, copy)).catch(() => {});
          }
          return res;
        });
      }),
    );
  }
});
