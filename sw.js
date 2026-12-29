/* Pakdaan offline support.
   The game is one page, so once it has loaded on a device it can be played with no connection.
   - The page itself: fetched fresh when online (so updates arrive), the saved copy when offline or slow.
   - Fonts and the Supabase library: kept after the first load.
   - The Supabase API (Story board, backup, Daily 5 streaks) is never cached: those calls go to the
     network and the game already copes when they fail. */
const VERSION = 'pakdaan-v1';
const CORE = ['./', './index.html', './manifest.webmanifest', './icon-192.png', './icon-512.png', './apple-touch-icon.png', './privacy.html'];
const KEEP = /^https:\/\/(fonts\.googleapis\.com|fonts\.gstatic\.com|cdn\.jsdelivr\.net)\//;

self.addEventListener('install', e => {
  e.waitUntil(caches.open(VERSION).then(c => c.addAll(CORE)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys()
    .then(keys => Promise.all(keys.filter(k => k.startsWith('pakdaan-') && k !== VERSION).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

// fresh from the network, but give up after a few seconds on a weak signal and use the saved copy
function networkFirst(req, key) {
  return caches.open(VERSION).then(cache => new Promise(resolve => {
    let done = false;
    const fallback = () => cache.match(key || req, { ignoreSearch: true }).then(r => r || cache.match('./index.html'));
    const timer = setTimeout(() => fallback().then(r => { if (r && !done) { done = true; resolve(r) } }), 4000);
    fetch(req).then(res => {
      if (res && res.ok) cache.put(key || req, res.clone());
      if (!done) { done = true; clearTimeout(timer); resolve(res) }
    }).catch(() => fallback().then(r => {
      if (!done) { done = true; clearTimeout(timer); resolve(r || new Response('Pakdaan is offline and has not been saved on this device yet.', { status: 503, headers: { 'Content-Type': 'text/plain' } })) }
    }));
  }));
}

function cacheFirst(req) {
  return caches.open(VERSION).then(cache => cache.match(req).then(hit => hit || fetch(req).then(res => {
    if (res && (res.ok || res.type === 'opaque')) cache.put(req, res.clone());
    return res;
  })));
}

self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin === location.origin) {
    if (req.mode === 'navigate') {
      // the game page and the privacy page are each kept under their own name
      const key = /privacy\.html$/.test(url.pathname) ? './privacy.html' : './index.html';
      e.respondWith(networkFirst(req, key));
    } else if (url.pathname.endsWith('/sw.js')) {
      return;
    } else {
      e.respondWith(networkFirst(req));
    }
    return;
  }
  if (KEEP.test(req.url)) e.respondWith(cacheFirst(req));
  // anything else (the Supabase API, share links) goes straight to the network
});
