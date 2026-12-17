// Appended only to the web app bindings. Restore before entering main.
async function restore({FS, IDBFS}) {
  // Emscripten uses the mount path as its IndexedDB database name.
  const directory = new URL('./', location.href);
  const path = '/x2c-' + encodeURIComponent(directory.pathname);
  FS.mkdir(path);
  IDBFS.onAutoPersistStateChanged = active => {
    document.getElementById('offline').hidden = active;
    document.getElementById('saving').hidden = !active;
  };
  FS.mount(IDBFS, {autoPersist:true}, path);
  FS.chdir(path);
  await new Promise((resolve, reject) => FS.syncfs(true, error =>
    error ? reject(Error('Cannot restore saved files. ' + error)) : resolve()));
}
