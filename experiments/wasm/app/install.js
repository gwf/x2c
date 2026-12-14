// Inline module in the app document. Only the optional status text belongs
// to the installer. The application owns its input, data and startup.
const status = document.getElementById('offline');
function show(message) {
  if (status) status.textContent = message;
}
async function install() {
  if (!navigator.serviceWorker) throw Error('Use HTTPS or localhost.');
  const registration = await navigator.serviceWorker.register('./worker.js', {updateViaCache:'none'});
  function watch() {
    const next = registration.installing;
    const updating = !!registration.active;
    function report() {
      if (updating && next?.state === 'activated')
        show('Update ready. Reopen the app to use it.');
      else if (updating && registration.waiting)
        show('Update ready. Close all app windows and reopen.');
      else if (registration.active?.state === 'activated') show('Ready offline');
      else if (next?.state === 'redundant') show('Offline setup failed. Reopen while online.');
    }
    next?.addEventListener('statechange', report);
    registration.active?.addEventListener('statechange', report);
    report();
  }
  registration.onupdatefound = watch;
  watch();
}
install().catch(error => show('Offline access unavailable. ' + error.message));
