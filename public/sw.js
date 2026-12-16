/* ============================================================
   lento.cafe — retired root service worker

   Until December 2026 the tools' front door lived at "/" and this worker
   cached it, with the whole origin as its scope. The front door moved to
   /herramientas/ (with its own worker there) and "/" became the
   coffee-cart page, which is served straight from the network.

   A browser that already installed this worker keeps checking this URL
   for updates, so this file stays: it deletes the old front-door caches,
   unregisters itself and reloads the pages it controlled, so nobody is
   left looking at the old home from cache. It answers no requests.
   ============================================================ */
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    const names = await caches.keys();
    await Promise.all(names.filter(n => n.startsWith('lento-home-')).map(n => caches.delete(n)));
    await self.registration.unregister();
    // Reload only the pages this worker used to serve: the old home ("/")
    // and the tools' front door. An app (/cupping/, /espresso/, /filter/)
    // that happens to be controlled by it is left alone mid-session.
    const clients = await self.clients.matchAll({ type: 'window' });
    const ours = c => { const p = new URL(c.url).pathname; return p === '/' || p.startsWith('/herramientas/'); };
    await Promise.all(clients.filter(ours).map(c => Promise.resolve().then(() => c.navigate(c.url)).catch(() => {})));
  })());
});
