// The inline installer runs independently of the application runtime.
const status = document.getElementById('offline');
const transient = status?.hasAttribute('data-transient');
let hide;
if (transient) {
  const style = document.createElement('style');
  style.textContent = `
    #offline[data-transient]:not([hidden]) {
      position: fixed; z-index: 1; top: calc(env(safe-area-inset-top, 0px) + 4px);
      left: 50%; transform: translateX(-50%); pointer-events: none;
      display: flex; align-items: center; gap: 8px; width: max-content; max-width: calc(100% - 120px);
      padding: 8px 12px; border-radius: 12px; background: #202020f7; color: white;
      box-shadow: 0 4px 14px #0003; font: 500 clamp(12px, 3.6vw, 14px)/1.25 system-ui, sans-serif;
    }
    #offline[data-state="notice"] { padding-block: 3px; font-size: 12px; text-align: center; }
    #offline[data-state="preparing"]::before {
      content: ""; flex-shrink: 0; width: 13px; height: 13px; border: 2px solid #ffffff50;
      border-top-color: white; border-radius: 50%; animation: offline-spin .85s linear infinite;
    }
    @keyframes offline-spin { to { transform: rotate(1turn); } }
    @media (prefers-reduced-motion: reduce) { #offline[data-state]::before { animation: none; } }
    #offline[data-state="ready"]::before {
      content: ""; width: 5px; height: 11px; margin: 0 3px 3px; color: #83e5af;
      border: solid; border-width: 0 2px 2px 0; transform: rotate(35deg);
    }
  `;
  document.head.append(style);
}
function show(message, state = 'notice') {
  if (!status) return;
  status.textContent = message;
  if (!transient) return;
  clearTimeout(hide);
  status.dataset.state = state;
  status.hidden = false;
  if (state !== 'preparing')
    hide = setTimeout(() => { status.hidden = true; }, state === 'ready' ? 2000 : 5000);
}
async function install() {
  const workers = navigator.serviceWorker;
  if (!workers) throw Error('Use HTTPS or localhost.');
  const first = !workers.controller;
  if (transient && first) show('Preparing offline access', 'preparing');
  const registration = await workers.register('./worker.js', {updateViaCache:'none'});
  function watch() {
    const next = registration.installing;
    const updating = !!next && !!registration.active;
    function report() {
      if (updating && next?.state === 'activated')
        show('Update ready. Reopen the app to use it.');
      else if (registration.waiting && registration.active)
        show('Update ready. Close all app windows and reopen.');
      else if (registration.active?.state === 'activated') {
        if (!transient || (first && status.dataset.state === 'preparing')) show('Ready offline', 'ready');
      } else if (next?.state === 'redundant') show('Offline setup failed. Reopen while online.');
    }
    next?.addEventListener('statechange', report);
    registration.active?.addEventListener('statechange', report);
    report();
  }
  registration.onupdatefound = watch;
  watch();
}
install().catch(error => show('Offline access unavailable. ' + error.message));
