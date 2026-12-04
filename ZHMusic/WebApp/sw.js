const CACHE_NAME = 'zhmusic-v10';
const ASSETS = ['./', './index.html', './manifest.json'];

let latestLockArt = null;
const lockArtById = new Map();

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE_NAME).then((c) => c.addAll(ASSETS)));
  self.skipWaiting();
});

self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k)))
    )
  );
  self.clients.claim();
});

self.addEventListener('message', (e) => {
  const data = e.data;
  if (data && data.type === 'SET_LOCK_ART' && data.blob) {
    latestLockArt = data.blob;
    lockArtById.set(String(data.id), data.blob);
    if (lockArtById.size > 15) {
      const firstKey = lockArtById.keys().next().value;
      lockArtById.delete(firstKey);
    }
  }
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.pathname.endsWith('/lockscreen-art.jpg')) {
    const id = url.searchParams.get('v') || '';
    const blob = lockArtById.get(id) || latestLockArt;
    if (blob) {
      e.respondWith(
        new Response(blob, {
          status: 200,
          headers: {
            'Content-Type': 'image/jpeg',
            'Cache-Control': 'no-store, no-cache, must-revalidate'
          }
        })
      );
      return;
    }
  }
  const isNav = req.mode === 'navigate' || req.url.endsWith('/') || req.url.endsWith('index.html');
  if (isNav) {
    e.respondWith(
      fetch(req)
        .then((res) => {
          const copy = res.clone();
          caches.open(CACHE_NAME).then((c) => c.put(req, copy));
          return res;
        })
        .catch(() => caches.match(req))
    );
    return;
  }
  e.respondWith(caches.match(req).then((cached) => cached || fetch(req)));
});
