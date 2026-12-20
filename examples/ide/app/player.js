"use strict";

const params = new URLSearchParams(location.search);
const name = params.get("app");
const id = params.get("build");
const status = document.querySelector("#status");
const button = document.querySelector("#build");
const file = document.querySelector("#file");
const key = new URL("./saved/" + id, location.href);
// Keep Home Screen labels short. The source stem still selects the build.
const labels = {
  assoc:"Recall", bifur1d:"Bifurcation", boids:"Boids", ca:"Automata",
  counter:"Counter", diffuse:"DLA", eipd:"IPD Ecology", gabump:"Peak",
  gaipd:"IPD Genes", gastring:"Evolve Text", gasurf:"Nine Peaks",
  gatask:"GA Tasks", gen1d:"1D Map", gsw:"Sheep & Wolf", henbif:"Henon Bif.",
  hencon:"Henon Ctrl", henon:"Henon", henwarp:"Henon Warp",
  hopfield:"Hopfield", hp:"Hodgepodge", ifs:"IFS", julia:"Julia",
  life:"Life", lorenz:"Lorenz", lotka:"Lotka", lsys:"L-systems",
  mail:"Mail", mandel:"Mandelbrot", mg:"Mackey-Glass", mlp:"Backprop",
  mrcm:"MRCM", orders:"Orders", phase1d:"Cobweb", predprey:"Predators",
  rossler:"Rossler", sipd:"Spatial IPD", spider:"Spider", stutter:"Stutter",
  termites:"Termites", todo:"To Do", vants:"Virtual Ants",
  zcs:"ZCS Woods", zcscup:"ZCS Cups"
};
const digest = async bytes => new Uint8Array(await crypto.subtle.digest("SHA-256", bytes))
  .toBase64({alphabet:"base64url", omitPadding:true});

function fail(error) {
  status.textContent = error.message || String(error);
  file.hidden = false;
}

// The embedding page supplies a private return path for keyboard requests.
const embedded = parent !== window && params.get("embed") === "1";
let keys;
if (embedded) window.addEventListener("message", event => {
  if (event.source === parent && event.data === "embed-keys")
    keys = event.ports[0];
});

// Do not give a shared program the site's origin or access to stored builds.
async function run(bytes) {
  if (await digest(bytes) !== id) throw Error("This build differs from the running app. Use the original file.");
  const {asm, offset} = await (await fetch("./bindings.json")).json();
  const host = await (await fetch("./host.mjs")).text();
  const frame = document.createElement("iframe");
  frame.title = document.title;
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
      document.querySelector("main").hidden = true;
      caches.open("ide-builds").then(cache => cache.put(key, new Response(bytes)))
        .catch(() => {
          document.querySelector("#offline").hidden = false;
          document.querySelector("#offline").textContent = "Could not save this build.";
        });
    } else if (data.error || data.code !== undefined) {
      frame.remove();
      document.querySelector("main").hidden = false;
      fail(Error(data.error || "Exit " + data.code));
    }
  };
  document.body.append(frame);
}

async function worker(path, data) {
  const w = new Worker(new URL(path, location.href), {type:"module"});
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
  const {input, source} = await (await fetch(name + ".json")).json();
  if (location.hash.length > 1201) throw Error("This link is too long. Use the saved file.");
  const packed = Uint8Array.fromBase64(location.hash.slice(1), {alphabet:"base64url"});
  const stream = new Blob([packed]).stream().pipeThrough(new DecompressionStream("gzip"));
  const [start, end, edit] = JSON.parse(await new Response(stream).text());
  const app = await worker("../translate.mjs", {
    input, source:source.slice(0, start) + edit + source.slice(end),
    host:new URL("../project.mjs", location.href).href, ui:true, packaged:true
  });
  const result = await worker("../execute.mjs", {name:app.name, c:app.c, h:app.h, ui:true, interactive:true});
  await run(result.binary);
}

async function openBuild() {
  if (!/^[a-z0-9_-]+$/.test(name || "") || !/^[\w-]{43}$/.test(id || "")) {
    status.textContent = "This link is missing a valid app or build ID. Run the app in the IDE, select Install and scan the new code. Add it to your Home Screen again.";
    document.querySelector("#install").hidden = true;
    return;
  }
  const label = Object.hasOwn(labels, name) ? labels[name] : name;
  const title = location.hash ? label + " " + id.slice(0, 4) : label;
  document.title = document.querySelector("h1").textContent = title;
  document.querySelector('meta[name="apple-mobile-web-app-title"]').content = title;
  // WebKit keeps the first manifest. Include the exact build and any edit.
  const icon = document.querySelector('link[rel="apple-touch-icon"]').href;
  const manifest = {name:title, short_name:title, display:"standalone", start_url:location.href,
    scope:new URL("./", location.href).href,
    icons:[{src:icon, sizes:"180x180", type:"image/png"}]};
  const link = document.createElement("link");
  link.rel = "manifest";
  link.href = "data:application/manifest+json," + encodeURIComponent(JSON.stringify(manifest));
  document.head.append(link);
  if (!WebAssembly.Suspending) throw Error("This app requires WebAssembly JSPI. Update Safari and iOS.");
  const saved = await caches.match(key).catch(() => null);
  if (saved) return run(await saved.arrayBuffer());
  if (!location.hash) {
    const response = await fetch(name + ".wasm.gz");
    if (!response.ok) throw Error("The original build is unavailable.");
    return run(await new Response(response.body.pipeThrough(new DecompressionStream("gzip"))).arrayBuffer());
  }
  file.hidden = false;
  if (location.hash === "#file") {
    status.textContent = "Select the build from Files after opening the Home Screen icon.";
    return;
  }
  status.textContent = "Only build edits from someone you trust. The first build downloads the compiler and checks the result against the original.";
  button.hidden = false;
  button.onclick = () => rebuild().catch(fail);
}

file.querySelector("input").onchange = async event => {
  const chosen = event.target.files[0];
  if (chosen) chosen.arrayBuffer().then(run).catch(fail);
};
openBuild().catch(fail);
