// Appended only to the web app bindings. Restore before entering main.
const offline = document.getElementById('offline');
const directory = new URL('./', location.href);
let message = offline.textContent, saving = false;
function show(text = message) {
  message = text;
  offline.textContent = saving ? 'Saving files...' : message;
}

async function restore({FS, IDBFS}) {
  // Emscripten uses the mount path as its IndexedDB database name.
  const path = '/x2c-' + encodeURIComponent(directory.pathname);
  FS.mkdir(path);
  IDBFS.onAutoPersistStateChanged = active => {
    saving = active;
    show();
  };
  FS.mount(IDBFS, {autoPersist:true}, path);
  FS.chdir(path);
  await new Promise((resolve, reject) => FS.syncfs(true, error =>
    error ? reject(Error('Cannot restore saved files. ' + error)) : resolve()));
}

async function install() {
  if (!navigator.serviceWorker || !/^https?:$/.test(directory.protocol))
    throw Error('Open this folder over HTTPS to enable offline use.');
  const registration = await navigator.serviceWorker.register('./worker.js', {updateViaCache:'none'});
  function watch() {
    const worker = registration.installing;
    if (!worker) return;
    const updating = !!registration.active;
    worker.onstatechange = () => {
      if (worker.state === 'activated' && updating) show('Update ready. Reopen the app to use it.');
      if (worker.state === 'redundant' && !registration.active)
        show('Offline setup failed. Reopen while connected to try again.');
    };
  }
  registration.onupdatefound = watch;
  watch();
  await navigator.serviceWorker.ready;
  show('Ready offline');
}
install().catch(error => show('Offline access unavailable. ' + error.message));
