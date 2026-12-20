const dialog = document.querySelector("#offline-tools");
const status = dialog.querySelector("#tools-state");
const prepare = dialog.querySelector("#prepare");
const workers = navigator.serviceWorker;
const scope = new URL("./", location.href).href;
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

async function inspect(download) {
  if (busy) return;
  busy = true;
  prepare.disabled = true;
  status.textContent = download ? "Preparing tools..." : "Checking saved tools...";
  try {
    if (!workers) throw Error();
    let registration = await workers.getRegistration(scope);
    if (download && registration?.scope !== scope)
      registration = await workers.register("./offline.js", {updateViaCache:"none"});
    else if (download && !registration.installing && !registration.waiting)
      await registration.update();
    if (registration?.scope !== scope) {
      status.textContent = "Tools have not been downloaded in this window.";
      prepare.textContent = "Prepare offline";
      return;
    }
    const next = registration.installing ?? registration.waiting ?? registration.active;
    if (next && !registration.waiting && next.state !== "activated")
      await new Promise(resolve => {
        next.onstatechange = () => {
          if (["activated", "redundant"].includes(next.state) ||
              (next.state === "installed" && registration.active)) resolve();
        };
      });
    const active = registration.active;
    if (!active || !await check(active, download)) throw Error();
    if (next?.state === "redundant") {
      status.textContent = "Update failed. Your previous tools are still ready offline.";
      prepare.textContent = "Retry update";
      return;
    }
    status.textContent = registration.waiting
      ? "Update downloaded. Close all IDE windows and reopen to use it."
      : "Ready offline. You can close and reopen the IDE in airplane mode.";
    prepare.textContent = "Check for updates";
  } catch {
    status.textContent = "Could not verify all tools. Check your connection and available storage, then retry.";
    prepare.textContent = "Retry";
  } finally {
    busy = false;
    prepare.disabled = false;
  }
}

prepare.onclick = () => inspect(true);
document.addEventListener("ide-offline", () => {
  dialog.showModal();
  inspect(false);
});
