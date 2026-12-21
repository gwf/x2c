// Staging only. The setup page has no app identity. Navigate to the build's
// own URL before creating the first manifest, even with the radio off.
const standalone = navigator.standalone || matchMedia("(display-mode: standalone)").matches;
const heading = document.querySelector("h1");
const offline = document.querySelector("#offline");
const action = document.querySelector("#install");

function prepareFlight() {
  document.title = heading.textContent = "Airplane mode test";
  if (standalone) {
    status.textContent = "Open this setup page in Safari. Only add the compiled app to your Home Screen.";
    return;
  }
  status.textContent = "Preparing the player in Safari...";
  const form = document.createElement("form");
  form.hidden = true;
  form.style.marginBottom = "1.5rem";
  form.innerHTML = `
    <ol style="padding-left:1.25em;line-height:1.45">
      <li>Prepare Offline tools in the installed IDE. Keep this tab open for the offline preview. You will need internet for the first Home Screen launch.</li>
      <li>Turn on airplane mode and turn off Wi-Fi. In the IDE, create a new app and run it.</li>
      <li>Tap Install. Save the build to On My iPhone, then tap Copy link.</li>
    </ol>
    <label>Paste the link here
      <input type="url" required autocomplete="off" autocapitalize="off" placeholder="https://..."
        style="box-sizing:border-box;width:100%;padding:.7em;border-radius:.6em;border:1px solid #646875">
    </label>
    <p role="alert"></p>
    <button>Continue to file</button>`;
  status.after(form);
  form.onsubmit = event => {
    event.preventDefault();
    const link = new URL(form.querySelector("input").value);
    const app = link.searchParams.get("app"), build = link.searchParams.get("build");
    if (link.origin !== location.origin || link.pathname !== new URL("../app/", location.href).pathname ||
        link.hash !== "#file" || !validBuild(app, build)) {
      form.querySelector("[role=alert]").textContent = "Copy the Install link from a new local app on this staging site.";
      return;
    }
    const target = new URL("./", location.href);
    target.search = new URLSearchParams({app, build});
    location.assign(target);
  };
  const workers = navigator.serviceWorker;
  if (!workers) {
    status.textContent = "Safari cannot prepare offline storage here.";
    return;
  }
  async function ready() {
    if (workers.controller?.scriptURL !== new URL("worker.js", location.href).href) return;
    workers.removeEventListener("controllerchange", ready);
    const assets = ["index.html", "player.js", "bindings.json", "host.mjs", "app-icon.png"];
    const saved = await Promise.all(assets.map(path => caches.match(new URL(path, location.href)).catch(() => null)));
    if (!saved.every(Boolean)) {
      status.textContent = "Safari is missing player files. Stay online and reload this page. Do not clear your IDE data.";
      return;
    }
    status.textContent = "Safari player ready. Keep this tab for the test.";
    form.hidden = false;
  }
  workers.addEventListener("controllerchange", ready);
  ready();
}

function testFlight() {
  // A successful Safari preview proves only that Safari has the file.
  // The next launch must independently recover the same verified bytes.
  offline.addEventListener("build-ready", () => {
    const short = id.slice(0, 8);
    const cached = offline.saveBuild === null;
    action.hidden = false;
    action.style.cssText = "font-size:14px;padding:11px 13px";
    if (!cached) {
      const save = offline.saveBuild;
      action.disabled = true;
      action.textContent = "Saving " + short + "...";
      offline.saveBuild = async () => {
        await save();
        action.textContent = "Test offline reload · " + short;
        action.disabled = false;
        action.onclick = () => location.reload();
      };
    } else if (standalone) {
      action.textContent = "Home Screen · " + short + " · Dismiss";
      action.onclick = () => { action.hidden = true; };
    } else {
      action.textContent = "Add to Home Screen · " + short;
      action.onclick = () => {
        const sheet = document.createElement("dialog");
        sheet.style.cssText = "max-width:min(80vw,24rem);border:0;border-radius:16px;line-height:1.45";
        sheet.innerHTML = `<h2>Connect for the first launch</h2>
          <p>Build <code></code> works offline in Safari. The Home Screen app needs its own setup.</p>
          <p>Reconnect to the internet. In Safari, tap Share, then Add to Home Screen. Leave Open as Web App on and tap Add.</p>
          <p>Open the new icon online. If you already added it, reopen the same icon.
          Choose the saved file if prompted, then tap Test offline reload.</p>
          <p>When you see Home Screen and the same build number, close the app and reopen it in airplane mode.</p>
          <form method="dialog"><button>Done</button></form>`;
        sheet.querySelector("code").textContent = short;
        sheet.onclose = () => sheet.remove();
        document.body.append(sheet);
        sheet.showModal();
      };
    }
  }, {once:true});
  openBuild(true).catch(fail);
}

if (!location.search) prepareFlight();
else testFlight();
