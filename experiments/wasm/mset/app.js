import {replaceViewURL, viewerURL} from './share.js';

const viewer = document.getElementById('viewer');
const warning = document.getElementById('warning');
const key = 'mset:' + new URL('./', location.href).pathname;
let saved = '', timer;
try { saved = localStorage.getItem(key) || ''; }
catch { warning.textContent = 'This browser cannot read saved views.'; }

// Keep MSet's own representation for both saved views and shared links.
// A gesture can produce many messages. Save on pause and before suspension.
function save() {
  clearTimeout(timer);
  timer = undefined;
  const hash = viewer.contentWindow.location.hash;
  if (!hash.startsWith('#view=')) return;
  if (hash !== saved) {
    try { localStorage.setItem(key, hash); saved = hash; }
    catch { warning.textContent = 'This browser cannot save your view.'; }
  }
  replaceViewURL(hash);
}
window.addEventListener('message', event => {
  if (event.source !== viewer.contentWindow || event.origin !== location.origin) return;
  if (!event.data?.view && !event.data?.snapshotReady) return;
  clearTimeout(timer);
  timer = setTimeout(save, 200);
});
document.addEventListener('visibilitychange', () => { if (document.hidden && timer) save(); });
window.addEventListener('pagehide', () => { if (timer) save(); });
window.addEventListener('hashchange', () => {
  if (location.hash.startsWith('#view=') && location.hash !== viewer.contentWindow.location.hash)
    location.reload();
});
viewer.src = viewerURL(location.hash.startsWith('#view=') ? location.hash : saved);
