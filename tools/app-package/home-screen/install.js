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
      display: flex; align-items: center; gap: 8px; width: max-content; max-width: calc(100% - 64px);
      padding: 8px 12px; border-radius: 12px; background: #202020f7; color: white;
      box-shadow: 0 4px 14px #0003; font: 500 clamp(12px, 3.6vw, 14px)/1.25 system-ui, sans-serif;
    }
    #offline button {pointer-events:auto;font:inherit;color:#142132;background:#acd4ff;border:0;border-radius:9px;padding:12px;cursor:pointer}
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
  if (state === 'ready' || state === 'notice')
    hide = setTimeout(() => { status.hidden = true; }, state === 'ready' ? 2000 : 5000);
}
function failure(message, retry) {
  show(message, 'error');
  if (!status) return;
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = 'Retry';
  button.onclick = retry;
  status.append(' ', button);
}

// A player packages its shell and saves the selected executable separately.
let active = false;
let preparing = !navigator.serviceWorker?.controller;
async function ready() {
  if (!active) return;
  if (status?.hasAttribute('data-await-build')) {
    // Undefined until launch, null on a verified cache hit, otherwise a retryable write.
    const save = status.saveBuild;
    if (save === undefined) return;
    delete status.saveBuild;
    if (save) {
      preparing = true;
      show('Saving build...', 'preparing');
      try {
        await save();
      } catch {
        status.saveBuild = save;
        failure('Could not save this build.', ready);
        return;
      }
    }
    status.removeAttribute('data-await-build');
  }
  if (transient && control && !standalone()) {
    status.hidden = true;
    status.dataset.state = 'saved';
  } else if (!transient || preparing) show('Ready offline', 'ready');
  preparing = false;
}
status?.addEventListener('build-ready', ready, {once:true});

function start() {
  if (status?.dataset.state === 'error' || (transient && preparing && !status.hasAttribute('data-await-build')))
    show('Preparing offline access', 'preparing');
  install().catch(error => failure('Offline access unavailable. ' + error.message, start));
}

async function install() {
  const workers = navigator.serviceWorker;
  if (!workers) throw Error('Use HTTPS or localhost.');
  const registration = await workers.register('./worker.js', {updateViaCache:'none'});
  function watch() {
    const next = registration.installing;
    const updating = !!next && !!registration.active;
    function report() {
      if (status?.dataset.state === 'error' && active) return;
      if (updating && next?.state === 'activated')
        show('Update ready. Reopen the app to use it.');
      else if (registration.waiting && registration.active)
        show('Update ready. Close all app windows and reopen.');
      else if (registration.active?.state === 'activated') {
        active = true;
        ready();
      } else if (next?.state === 'redundant') failure('Could not save the app. Check your connection.', start);
    }
    next?.addEventListener('statechange', report);
    registration.active?.addEventListener('statechange', report);
    report();
  }
  registration.onupdatefound = watch;
  watch();
}
// The page chooses placement. Embedded guests leave installation to their host.
const control = document.querySelector('[data-x2c-install]');
const mode = matchMedia('(display-mode: standalone)');
const standalone = () => navigator.standalone || mode.matches;
start();
if (control && window.top === window) {
  const title = document.title;
  const visible = () => { control.hidden = standalone(); };
  visible();
  mode.addEventListener?.('change', visible);
  let prompt;
  window.addEventListener('beforeinstallprompt', event => {
    event.preventDefault();
    prompt = event;
    if (control.textContent === 'Install on iPhone') control.textContent = 'Install';
  });
  window.addEventListener('appinstalled', () => { control.hidden = true; });
  control.addEventListener('click', () => {
    if (prompt) {
      prompt.prompt();
      prompt = null;
      return;
    }
    const sheet = document.createElement('dialog');
    sheet.id = 'x2c-install-sheet';
    sheet.setAttribute('aria-labelledby', 'x2c-install-title');
    sheet.innerHTML = `
      <style>
        #x2c-install-sheet {color-scheme:light dark;box-sizing:border-box;width:min(100%,26rem);
          max-width:100%;max-height:95dvh;padding:22px;border:0;border-radius:22px;
          color:CanvasText;background:Canvas;font:1rem/1.45 system-ui,sans-serif;text-align:left}
        #x2c-install-sheet::backdrop {background:#080b1266}
        #x2c-install-sheet header {display:flex;align-items:center;gap:12px;font-weight:600;overflow-wrap:anywhere}
        #x2c-install-sheet img {width:48px;height:48px;border-radius:11px}
        #x2c-install-sheet h2 {font:700 1.25rem/1.3 system-ui;margin:22px 0 10px}
        #x2c-install-sheet p {margin:0;padding:12px 0;border-top:1px solid #8884}
        #x2c-install-sheet svg {width:1.2em;height:1.2em;vertical-align:-.22em;stroke:currentColor;
          fill:none;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
        #x2c-install-sheet button {width:100%;border:0;border-radius:12px;margin-top:16px;
          background:#1462cb;color:white;padding:13px;font:600 1rem system-ui;cursor:pointer}
        @media(max-width:600px) {
          #x2c-install-sheet {margin:auto auto 0;border-radius:22px 22px 0 0;
            padding-bottom:max(22px,env(safe-area-inset-bottom))}
        }
      </style>
      <header><img alt=""><span></span></header>
      <h2 id="x2c-install-title">Add to your iPhone Home Screen</h2>
      <p>In Safari, tap <svg aria-hidden="true" viewBox="0 0 24 24"><path d="M8 9H4v13h16V9h-4M12 15V2m-5 5 5-5 5 5"/></svg>
        <b>Share</b>. If hidden, open the Page Menu first.</p>
      <p>Choose <svg aria-hidden="true" viewBox="0 0 24 24"><rect x="3" y="3" width="18" height="18" rx="4"/><path d="M7 12h10m-5-5v10"/></svg>
        <b>Add to Home Screen</b>. If missing, use <b>Edit Actions</b> at the bottom of the list.</p>
      <p>Turn on <b>Open as Web App</b> and tap <b>Add</b>.</p>
      <p>Open the new icon while online to finish setup.</p>
      <small>Inside another app? Open this page in Safari first.</small>
      <form method="dialog"><button>Done</button></form>`;
    sheet.querySelector('img').src = document.querySelector('link[rel="apple-touch-icon"]').href;
    sheet.querySelector('span').textContent = title;
    document.body.append(sheet);
    sheet.onclose = () => sheet.remove();
    sheet.showModal();
  });
}
