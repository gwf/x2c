import {viewerURL} from './share.js';

const viewer = document.getElementById('viewer');
const snapshot = document.getElementById('snapshot');
const options = document.getElementById('options');
const offline = document.getElementById('offline');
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
  if (hash !== location.hash) history.replaceState(null, '', hash);
  if (hash !== saved) {
    try { localStorage.setItem(key, hash); saved = hash; }
    catch { warning.textContent = 'This browser cannot save your view.'; }
  }
}
window.addEventListener('message', event => {
  if (event.source !== viewer.contentWindow || event.origin !== location.origin) return;
  if (event.data?.snapshotReady) snapshot.disabled = false;
  else if (!event.data?.view) return;
  clearTimeout(timer);
  timer = setTimeout(save, 200);
});
document.addEventListener('visibilitychange', () => { if (document.hidden && timer) save(); });
window.addEventListener('pagehide', () => { if (timer) save(); });
window.addEventListener('hashchange', () => {
  if (location.hash.startsWith('#view=') && location.hash !== viewer.contentWindow.location.hash)
    location.reload();
});
viewer.onload = () => viewer.contentDocument.addEventListener('pointerdown', () => options.hidePopover());
viewer.src = viewerURL(location.hash.startsWith('#view=') ? location.hash : saved);

document.getElementById('home').onclick = () => {
  clearTimeout(timer);
  timer = undefined;
  options.hidePopover();
  snapshot.disabled = true;
  history.replaceState(null, '', location.pathname);
  viewer.contentWindow.location.replace(viewerURL(''));
};
snapshot.onclick = () => {
  options.hidePopover();
  viewer.contentDocument.getElementById('download-image').click();
};

async function install() {
  if (!navigator.serviceWorker) throw Error('Use HTTPS or localhost.');
  const registration = await navigator.serviceWorker.register('./worker.js', {updateViaCache:'none'});
  function report() {
    if (registration.waiting && registration.active)
      offline.textContent = 'Update ready. Close all MSet windows and reopen.';
    else if (registration.active) offline.textContent = 'Ready offline';
    else if (!registration.installing) offline.textContent = 'Offline setup failed. Reopen while online.';
  }
  function watch() {
    if (registration.installing) registration.installing.onstatechange = report;
    report();
  }
  registration.onupdatefound = watch;
  watch();
  await navigator.serviceWorker.ready;
  report();
}
install().catch(error => { offline.textContent = 'Offline access unavailable. ' + error.message; });
