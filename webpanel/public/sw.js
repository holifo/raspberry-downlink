// Raspberry-Downlink phone app (v2.17.0): the service worker. It keeps the site's look (styles,
// scripts, icons, thumbnails) for quick starts, shows the last copy of a page when the station
// can't be reached, and opens the right page when a notification is tapped. Admin pages, the Live
// log and the live data are never kept.
const CACHE = 'rd1-v1';
const OFFLINE = '/offline.html';
const NEVER = [/^\/admin/, /^\/log/, /^\/passes\/(live|isslive|aprs)/, /^\/home\/(upcoming|manifest)/, /\/live\//];

self.addEventListener('install', (e) => {
  self.skipWaiting();
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll([OFFLINE, '/assets/web_img/icon-192.png'])));
});

self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
    .then(() => self.clients.claim()));
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin || NEVER.some((r) => r.test(url.pathname))) return;
  if (req.mode === 'navigate') {
    // pages: the network first, the last copy (or the offline page) when it fails
    e.respondWith(fetch(req).then((res) => {
      if (res.ok && !url.search.includes('page_no=') ) {
        const copy = res.clone();
        caches.open(CACHE).then((c) => c.put(req, copy));
      }
      return res;
    }).catch(() => caches.match(req).then((hit) => hit || caches.match(OFFLINE))));
    return;
  }
  if (url.pathname.startsWith('/assets/') || url.pathname.startsWith('/images/thumb/')) {
    // styles, scripts, icons and thumbnails: the kept copy at once, refreshed behind it
    e.respondWith(caches.open(CACHE).then((c) => c.match(req).then((hit) => {
      const net = fetch(req).then((res) => { if (res.ok) c.put(req, res.clone()); return res; }).catch(() => hit);
      return hit || net;
    })));
  }
});

self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  const target = (e.notification.data && e.notification.data.url) || '/home';
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((list) => {
    for (const w of list) {
      if ('focus' in w) { w.navigate(target); return w.focus(); }
    }
    return self.clients.openWindow(target);
  }));
});
