// The package worker verifies integrity before committing a complete set.
// Check for eviction on demand and repair only against the same digests.
self.onmessage = event => {
  if (event.data !== "check" && event.data !== "repair") return;
  const [port] = event.ports;
  event.waitUntil((async () => {
    const cache = await caches.open(cacheName);
    const present = new Set((await cache.keys()).map(request => request.url));
    const missing = [];
    for (const [url, integrity] of resources)
      if (!present.has(url)) missing.push(new Request(url, {cache:"reload", integrity}));
    if (missing.length && event.data === "repair") await cache.addAll(missing);
    port.postMessage(!missing.length || event.data === "repair");
  })().catch(() => port.postMessage(false)));
};
