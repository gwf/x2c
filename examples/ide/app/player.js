"use strict";

const params = new URLSearchParams(location.search);
const name = params.get("app");
const id = params.get("build");
const status = document.querySelector("#status");
const button = document.querySelector("#build");
const file = document.querySelector("#file");
const localSource = location.hash.startsWith("#src.");
const key = new URL("./saved/" + id, location.href);
const digest = async bytes => new Uint8Array(await crypto.subtle.digest("SHA-256", bytes))
  .toBase64({alphabet:"base64url", omitPadding:true});

const setup = document.querySelector("main");
const opening = document.querySelector("#opening");
function showSetup() {
  opening.hidden = true;
  setup.hidden = false;
}

function fail(error) {
  showSetup();
  status.textContent = error.message || String(error);
  if (button.onclick) button.hidden = false;
}

// The embedding page supplies a private return path for keyboard requests.
const embedded = parent !== window && params.get("embed") === "1";
let keys;
if (embedded) window.addEventListener("message", event => {
  if (event.source === parent && event.data === "embed-keys")
    keys = event.ports[0];
});

// Do not give a shared program the site's origin or access to stored builds.
async function run(bytes, saved = false) {
  if (await digest(bytes) !== id) throw Error("This build differs from the running app. Open Install in the IDE for a new link.");
  const {asm, offset} = await (await fetch("./bindings.json")).json();
  const host = await (await fetch("./host.mjs")).text();
  const frame = document.createElement("iframe");
  frame.title = document.title;
  frame.style.visibility = "hidden";
  frame.sandbox = "allow-scripts";
  frame.srcdoc = `<!doctype html><style>body{margin:0;overflow:hidden}
    canvas{display:block;width:100vw;height:100dvh;touch-action:none;outline:none}</style>
    <canvas tabindex="0" id="canvas"></canvas><script type="module">
    ${host.replaceAll(/<\/script/gi, "<\\/script")}
    window.onmessage = async ({data, source}) => {
      if (source !== parent) return;
      const report = ({ready, error, code, embedKey}) =>
        parent.postMessage({ready, error, code, embedKey}, "*");
      try { await window.launch({...data, module:await WebAssembly.compile(data.bytes)}, report); }
      catch (e) { report({error:String(e)}); }
    };</script>`;
  frame.onload = () => frame.contentWindow.postMessage({
    bytes, offset, asm:Uint8Array.fromBase64(asm), interruptible:true, embedded
  }, "*");
  window.onmessage = ({source, data}) => {
    if (source !== frame.contentWindow) return;
    if (data.embedKey === "focus" || data.embedKey === "restore") {
      keys?.postMessage(data.embedKey);
    } else if (data.ready) {
      setup.hidden = true;
      opening.hidden = true;
      frame.style.visibility = "visible";
      const offline = document.querySelector("#offline");
      offline.saveBuild = saved ? null : async () => {
        const cache = await caches.open("ide-builds");
        await cache.put(key, new Response(bytes));
      };
      offline.dispatchEvent(new Event("build-ready"));
    } else if (data.error || data.code !== undefined) {
      frame.remove();
      fail(Error(data.error || "Exit " + data.code));
    }
  };
  document.body.append(frame);
}

async function worker(path, data) {
  const w = new Worker(new URL(path, ide), {type:"module"});
  try {
    return await new Promise((resolve, reject) => {
      w.onerror = e => reject(Error(e.message));
      w.onmessage = ({data}) => {
        if (data.stage) status.textContent = data.stage;
        else if (data.error) reject(Error(data.error));
        else resolve(data);
      };
      w.postMessage(data);
    });
  } finally { w.terminate(); }
}

async function rebuild() {
  button.hidden = true;
  status.textContent = "Downloading compiler and building...";
  const encoded = location.hash.slice(localSource ? 5 : 1);
  if (encoded.length > 1200) throw Error("This link is too long. Create a new link in the IDE.");
  const packed = Uint8Array.fromBase64(encoded, {alphabet:"base64url"});
  const stream = new Blob([packed]).stream().pipeThrough(new DecompressionStream("gzip"));
  const payload = await new Response(stream).text();
  let input = "local/" + name + ".x", source = payload;
  if (!localSource) {
    const base = await (await fetch(new URL("app/" + name + ".json", ide))).json();
    const [start, end, edit] = JSON.parse(payload);
    input = base.input;
    source = base.source.slice(0, start) + edit + base.source.slice(end);
  }
  const app = await worker("translate.mjs", {
    input, source, host:new URL("project.mjs", ide).href, ui:true, packaged:true
  });
  const result = await worker("execute.mjs", {name:app.name, c:app.c, h:app.h, ui:true, interactive:true});
  await run(result.binary);
}

function validBuild(app, build) {
  return /^[a-z0-9_-]+$/.test(app || "") && /^[\w-]{43}$/.test(build || "");
}

async function openBuild(experiment = false) {
  if (!validBuild(name, id)) {
    showSetup();
    status.textContent = "This link is missing a valid app or build ID. Run the app in the IDE and open a new Install link. Add it to your Home Screen again.";
    document.querySelector("#install").hidden = true;
    return;
  }
  const label = !localSource && Object.hasOwn(labels, name) ? labels[name] : name;
  const title = !localSource && (experiment || location.hash) ? label + " " + id.slice(0, 4) : label;
  document.title = title;
  document.querySelector("h1").textContent = label;
  document.querySelector("#identity").textContent = "Build " + id.slice(0, 8);
  document.querySelector('meta[name="apple-mobile-web-app-title"]').content = title;
  // WebKit keeps the first manifest. Include the exact build and any edit.
  const icon = document.querySelector('link[rel="apple-touch-icon"]').href;
  const manifest = {name:title, short_name:title, display:"standalone", start_url:location.href,
    scope:new URL("./", location.href).href, background_color:"#17181c", theme_color:"#17181c",
    icons:[{src:icon, sizes:"180x180", type:"image/png"}]};
  if (experiment) manifest.id = location.href;
  const link = document.createElement("link");
  link.rel = "manifest";
  link.href = "data:application/manifest+json," + encodeURIComponent(JSON.stringify(manifest));
  document.head.append(link);
  if (!WebAssembly.Suspending) throw Error("This app requires WebAssembly JSPI. Update Safari and iOS.");
  const sourceLink = !experiment && location.hash && location.hash !== "#file";
  const homeScreen = navigator.standalone || matchMedia("(display-mode: standalone)").matches;
  if (!experiment && !sourceLink) document.querySelector("#install").setAttribute("data-x2c-install", "");
  const saved = await caches.match(key).catch(() => null);
  if (saved) return run(await saved.arrayBuffer(), true);
  if (!experiment && !location.hash) {
    const response = await fetch(new URL("app/" + name + ".wasm.gz", ide));
    if (!response.ok) throw Error("The original build is unavailable.");
    return run(await new Response(response.body.pipeThrough(new DecompressionStream("gzip"))).arrayBuffer());
  }
  showSetup();
  if (experiment || location.hash === "#file") {
    file.hidden = false;
    status.textContent = experiment
      ? "Choose the saved build from On My iPhone in Files."
      : "Select the build from Files after opening the Home Screen icon.";
    return;
  }
  document.querySelector("#identity").hidden = true;
  if (!homeScreen && !embedded && matchMedia("(pointer:coarse)").matches) {
    status.textContent = "This link contains source code. Only install apps you trust.";
    document.querySelector("#add").hidden = false;
    return;
  }
  status.textContent = "Only build source code you trust. Stay online until you see Ready offline.";
  button.hidden = false;
  button.onclick = () => rebuild().catch(fail);
}

file.querySelector("input").onchange = async event => {
  const chosen = event.target.files[0];
  if (chosen) chosen.arrayBuffer().then(run).catch(fail);
};
