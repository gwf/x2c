// bundle.mjs prepends the file digests and revision. Keep installations
// independent even when an origin hosts several apps in adjacent folders.
const prefix = 'x2c:' + encodeURIComponent(self.registration.scope) + ':';
const cacheName = prefix + revision;
const resources = new Map(files.map(([name, digest]) =>
  [new URL(name, self.registration.scope).href, digest]));

async function reuse(previous, cache, url, integrity) {
  const response = await previous.match(url);
  if (!response || !response.ok) return false;
  const bytes = await response.clone().arrayBuffer();
  const sha = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
  if ('sha256-' + btoa(String.fromCharCode(...sha)) !== integrity) return false;
  await cache.put(url, response);
  return true;
}

self.oninstall = event => event.waitUntil((async () => {
  const old = (await caches.keys()).find(name => name.startsWith(prefix) && name !== cacheName);
  const previous = old && await caches.open(old);
  const cache = await caches.open(cacheName);
  // Reuse verified bytes in a separate cache. Keep the active worker and
  // its complete version intact if any new file is missing or corrupt.
  try {
    const missing = [];
    for (const [url, integrity] of resources) {
      if (previous && await reuse(previous, cache, url, integrity)) continue;
      missing.push(new Request(url, {cache:'reload', integrity}));
    }
    if (missing.length) await cache.addAll(missing);
  } catch (error) {
    await caches.delete(cacheName);
    throw error;
  }
  // An embedded program needs no more files. A multi-file viewer can
  // still start workers, so keep its matching files until it closes.
  if (singleDocument) await self.skipWaiting();
})());

self.onactivate = event => event.waitUntil((async () => {
  for (const name of await caches.keys())
    if (name.startsWith(prefix) && name !== cacheName) await caches.delete(name);
  await self.clients.claim();
})());

self.onfetch = event => {
  if (event.request.method !== 'GET') return;
  const target = new URL(event.request.url);
  target.search = '';
  target.hash = '';
  if (target.href === self.registration.scope) target.pathname += 'index.html';
  if (!resources.has(target.href)) return;
  event.respondWith((async () => {
    const cache = await caches.open(cacheName);
    return await cache.match(target.href) || fetch(event.request);
  })());
};
