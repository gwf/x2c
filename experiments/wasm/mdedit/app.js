import {startEditor} from './md-host.js';
import {showAppFailure, watchWasmFailures} from './app-support.js';
import {appIdentity} from './app-identity.js';

const byId = id => document.getElementById(id);
const canvas = byId('canvas'), notice = byId('notice'), dialog = byId('actions');
const keys = byId('keys'), keyboard = byId('keyboard'), draft = byId('draft');
const picker = byId('picker'), title = byId('title'), alert = byId('alert');
const sessionKey = appIdentity.id + '.last';
let session, source = '', download;
try { session = localStorage.getItem(sessionKey); } catch {}

function panel(id, heading) {
  for (const pane of ['menu', 'create', 'copy']) byId(pane).hidden = pane !== id;
  byId('heading').textContent = heading;
  alert.textContent = '';
  if (!dialog.open) dialog.showModal();
}
function prepare(name, text) {
  source = text;
  title.value = name;
  panel('create', name ? 'Import a copy' : 'New note');
  byId('details').textContent = 'Choose a new name. Existing notes will stay unchanged.';
  title.focus();
  title.select();
}
const mobile = {
  route(id) {
    try {
      if (id) localStorage.setItem(sessionKey, id);
      else localStorage.removeItem(sessionKey);
    } catch {}
  },
  status(state) {
    if (draft.dataset.state === String(state)) return;
    draft.dataset.state = state;
    draft.textContent = ['On device', 'Working...', 'Draft saved', 'Save manually'][state];
    byId('files').disabled = keyboard.disabled = false;
  },
  snapshot(name, text) {
    this.exporting = false;
    const file = new File([text], name, {type:'text/markdown'});
    download = URL.createObjectURL(file);
    byId('filename').textContent = name;
    byId('download').download = name;
    byId('download').href = download;
    const data = {files:[file]};
    byId('share').hidden = !navigator.canShare?.(data);
    byId('share').onclick = async () => {
      try { await navigator.share(data); dialog.close(); }
      catch (e) { if (e.name !== 'AbortError') alert.textContent = 'Use Download Markdown to save a copy.'; }
    };
    panel('copy', 'Export Markdown');
  }
};
byId('files').onclick = () => panel('menu', 'Files');
byId('done').onclick = () => dialog.close();
dialog.onclose = () => {
  if (download) URL.revokeObjectURL(download);
  download = undefined;
  byId('share').onclick = null;
  source = '';
  canvas.focus({preventScroll:true});
};
byId('new').onclick = () => prepare('', '');
byId('import').onclick = () => picker.click();
picker.onchange = async () => {
  const [file] = picker.files;
  picker.value = '';
  if (!file) return;
  try {
    if (file.size >= 16 * 1024 * 1024) throw Error('Choose a file smaller than 16 MiB.');
    const text = new TextDecoder('utf-8', {fatal:true}).decode(await file.arrayBuffer());
    if (text.includes('\0')) throw Error('Choose a plain text file without NUL characters.');
    prepare(file.name, text);
  } catch (e) { alert.textContent = e instanceof TypeError ? 'Choose a UTF-8 text file.' : e.message; }
};
byId('create').onsubmit = event => {
  event.preventDefault();
  const name = title.value.trim();
  if (!name || name.startsWith('.') || /[\\/]/.test(name)) {
    alert.textContent = 'Use a name without slashes or a leading dot.';
    return;
  }
  mobile.incoming = {name, text:source};
  dialog.close();
  mobile.input(0);
};
byId('export').onclick = () => { mobile.exporting = true; mobile.input(0); };
byId('save').onclick = () => {
  dialog.close();
  mobile.input(3);
};

// Keep desktop SDL handling on the canvas. Send committed mobile input
// to the same CUI input queue as clipboard and desktop commands.
for (const type of ['keydown','keypress','keyup']) {
  dialog.addEventListener(type, event => event.stopPropagation());
  keys.addEventListener(type, event => event.stopPropagation());
}
// Keep one character before the caret so the software keyboard has
// something to delete even after the preceding input was committed.
const anchor = '\u200b';
function commit() {
  const value = keys.value.startsWith(anchor) ? keys.value.slice(1) : keys.value;
  keys.value = anchor;
  if (value) mobile.input(0, value);
}
keys.onbeforeinput = event => {
  if (event.isComposing) return;
  if (event.inputType === 'deleteContentBackward') {
    event.preventDefault();
    mobile.input(2);
  } else if (event.inputType === 'insertLineBreak' || event.inputType === 'insertParagraph') {
    event.preventDefault();
    mobile.input(1);
  }
};
keys.oninput = event => { if (!event.isComposing) commit(); };
keys.oncompositionend = commit;
keyboard.onpointerdown = event => event.preventDefault();
keyboard.onclick = () => {
  if (document.activeElement === keys) canvas.focus();
  else keys.focus({preventScroll:true});
};
const paste = byId('paste');
keys.onfocus = () => {
  keys.value = anchor;
  keyboard.setAttribute('aria-pressed', 'true');
  paste.hidden = !navigator.clipboard?.readText;
};
keys.onblur = () => {
  keyboard.setAttribute('aria-pressed', 'false');
  paste.hidden = true;
};
paste.onpointerdown = event => event.preventDefault();
paste.onclick = async () => {
  try {
    const text = await navigator.clipboard.readText();
    if (text) mobile.input(0, text);
  } catch {
    panel('menu', 'Files');
    alert.textContent = 'Clipboard unavailable. Allow paste or import a file instead.';
  }
};

const main = document.querySelector('main');
function resize() {
  main.style.height = visualViewport.height + 'px';
  main.style.top = visualViewport.offsetTop + 'px';
  window.dispatchEvent(new Event('resize'));
}
if (window.visualViewport) {
  visualViewport.addEventListener('resize', resize);
  visualViewport.addEventListener('scroll', resize);
  resize();
}
watchWasmFailures(notice, appIdentity);
canvas.addEventListener('keydown', event => {
  if (event.altKey || event.metaKey === event.ctrlKey) return;
  if (['KeyA','KeyS','KeyN','KeyO','KeyW','KeyQ'].includes(event.code) ||
      (event.code === 'KeyB' && event.shiftKey)) event.preventDefault();
}, true);
// x2cui queues clipboard commands during capture. Wake the editor even
// when the browser supplies no subsequent hardware key event.
for (const type of ['copy','paste','cut'])
  canvas.addEventListener(type, () => mobile.input?.(0));
startEditor('./mdedit.js', {
  canvas, notice, mobile, name:appIdentity.name,
  arguments:[...(session ? ['--session', session] : []),
    ...(matchMedia('(prefers-color-scheme:dark)').matches ? ['--dark'] : [])],
  onFailure(message, cause) { showAppFailure(notice, appIdentity, message, cause); },
  onExit() {
    byId('files').disabled = keyboard.disabled = keys.disabled = true;
    mobile.input = null;
    notice.hidden = false;
    notice.textContent = 'Reload to reopen MDEdit.';
  }
});

async function install() {
  const registration = await navigator.serviceWorker.register('./worker.js', {updateViaCache:'none'});
  const status = byId('offline');
  function report() {
    if (registration.waiting && registration.active)
      status.textContent = 'Update ready. Close all MDEdit windows and reopen.';
    else if (registration.active) status.textContent = 'Ready offline';
    else if (!registration.installing) status.textContent = 'Offline setup failed. Reopen while online.';
  }
  registration.onupdatefound = () => {
    if (registration.installing) registration.installing.onstatechange = report;
    report();
  };
  registration.onupdatefound();
  await navigator.serviceWorker.ready;
  report();
}
install().catch(() => { byId('offline').textContent = 'Offline access unavailable.'; });
