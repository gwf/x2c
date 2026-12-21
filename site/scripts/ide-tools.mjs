const dialog = document.querySelector("#offline-tools");
const status = dialog.querySelector("#tools-state");
const prepare = dialog.querySelector("#prepare");
const workers = navigator.serviceWorker;
const scope = new URL("./", location.href).href;
const notice = document.querySelector("#offline");
let hide;
let busy = false;

function check(worker, repair) {
  return new Promise(resolve => {
    const channel = new MessageChannel();
    const timer = setTimeout(() => finish(false), repair ? 120000 : 10000);
    function finish(ready) {
      clearTimeout(timer);
      channel.port1.close();
      resolve(ready);
    }
    channel.port1.onmessage = event => finish(event.data);
    worker.postMessage(repair ? "repair" : "check", [channel.port2]);
  });
}

function show(message, action, duration = 5000) {
  status.textContent = message;
  prepare.hidden = !action;
  if (action) prepare.textContent = action;
  clearTimeout(hide);
  notice.hidden = dialog.open;
  notice.textContent = message;
  notice.toggleAttribute("data-busy", !duration);
  if (duration) hide = setTimeout(() => { notice.hidden = true; }, duration);
}

async function inspect(download) {
  if (busy) return;
  busy = true;
  let failure = "Could not check offline access.";
  try {
    if (!workers) throw Error();
    let registration = await workers.getRegistration(scope);
    const first = registration?.scope !== scope;
    if (first) {
      show("Preparing offline access...", null, 0);
      failure = "Download failed. Check your connection and available storage.";
      registration = await workers.register("./offline.js", {updateViaCache:"none"});
    } else if (download && !registration.installing && !registration.waiting) {
      show("Checking for updates...", null, 0);
      failure = "Could not check for updates. Try again when online.";
      await registration.update();
    }
    const next = registration.installing ?? registration.waiting ?? registration.active;
    if (registration.installing && registration.active)
      show("Downloading update...", null, 0);
    if (next && !registration.waiting && next.state !== "activated")
      await new Promise(resolve => {
        next.onstatechange = () => {
          if (["activated", "redundant"].includes(next.state) ||
              (next.state === "installed" && registration.active)) resolve();
        };
      });
    if (registration.waiting) {
      show("Update ready. Close all IDE windows and reopen.", null);
      return;
    }
    const active = registration.active;
    if (!active) throw Error();
    if (!await check(active, false)) {
      if (!download) {
        show("Offline files are missing.", "Repair offline access");
        return;
      }
      show("Restoring offline files...", null, 0);
      failure = "Could not restore offline files. Check your connection and available storage.";
      if (!await check(active, true)) throw Error();
      show("Offline files restored. Ready offline.", "Check for updates");
    } else if (next?.state === "redundant") {
      show("Update failed. The previous version is ready offline.", "Retry update");
    } else if (download && !first) {
      show("No update found. Ready offline.", "Check for updates", 2500);
    } else {
      show("Ready offline", "Check for updates", 2000);
    }
  } catch {
    show(failure, "Retry");
  } finally {
    busy = false;
  }
}

prepare.onclick = () => inspect(true);
document.addEventListener("ide-ready", () => inspect(navigator.onLine), {once:true});
document.addEventListener("ide-offline", () => {
  notice.hidden = true;
  dialog.showModal();
  inspect(false);
});
