// Service worker del cliente web: que la app abra también sin conexión (los datos ya están en el navegador).
// Primero la red (así siempre llega la versión que sirve el servidor); si no hay red, lo último guardado. La API nunca
// se guarda: solo los ficheros de la web, que no llevan datos de nadie.
'use strict';
const CACHE = 'tupucash-web-v1';

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil((async () => {
  for (const k of await caches.keys()) if (k !== CACHE) await caches.delete(k);
  await self.clients.claim();
})()));

self.addEventListener('fetch', (e) => {
  const rq = e.request;
  const url = new URL(rq.url);
  if (rq.method !== 'GET' || url.origin !== self.location.origin || url.pathname.startsWith('/api/')) return;
  e.respondWith((async () => {
    const cache = await caches.open(CACHE);
    try {
      const r = await fetch(rq);
      if (r.ok && r.type === 'basic') cache.put(rq, r.clone());
      return r;
    } catch (err) {
      const hit = await cache.match(rq, { ignoreSearch: true });
      if (hit) return hit;
      // Sin red y sin copia de esa página: la app (las rutas son de la propia app).
      if (rq.mode === 'navigate') { const index = await cache.match('./'); if (index) return index; }
      throw err;
    }
  })());
});
