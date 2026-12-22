// The IDE owns the active draft. This adapter keeps the browser objects
// that cannot cross into Wasm memory and the local copies of named apps.
import {sizeButton} from "./expand.mjs";

// Only named local programs persist. Example edits stay in this session.
const prefix = "x2c:ide:draft:";
export function drafts() {
  try {
    return Object.keys(localStorage).filter(key => key.startsWith(prefix)).sort()
      .flatMap(key => [key.slice(prefix.length), localStorage.getItem(key)]);
  } catch { return []; }
}

// Compare the live draft with storage before an agent writes a local file.
// Preserve one recovery point per tab across tool sessions and reloads.
const recoveryPrefix = "x2c:ide:before-agent:";
function hasRecovery() {
  try { return Object.keys(sessionStorage).some(key=>key.startsWith(recoveryPrefix)); }
  catch { return false; }
}
function recovery(input) {
  return sessionStorage.getItem(recoveryPrefix + input);
}
function backup(input, source) {
  try {
    if (localStorage.getItem(prefix + input) !== source) return false;
    if (recovery(input) === null) sessionStorage.setItem(recoveryPrefix + input, source);
    return true;
  } catch { return false; }
}

function save(input, source, creating) {
  try {
    if (creating && localStorage.getItem(prefix + input) !== null) return 0;
    localStorage.setItem(prefix + input, source);
    return 1;
  } catch { return 0; }
}

// One atomic record per program. Never persist the compiled JS module or
// overwrite the last successful build with an untested replacement.
async function localBuild(input, value) {
  const db = await new Promise((resolve, reject) => {
    const open = indexedDB.open("x2c-ide", 1);
    open.onupgradeneeded = () => open.result.createObjectStore("builds");
    open.onerror = () => reject(open.error);
    open.onsuccess = () => resolve(open.result);
  });
  try {
    return await new Promise((resolve, reject) => {
      const transaction = db.transaction("builds", value ? "readwrite" : "readonly");
      const store = transaction.objectStore("builds");
      const request = value ? store.put(value, input) : store.get(input);
      transaction.oncomplete = () => resolve(request.result);
      transaction.onabort = () => reject(transaction.error);
    });
  } finally {
    db.close();
  }
}

const STAGE = 1, OUTPUT = 2, LAUNCH = 3, EXITED = 4, FAILED = 5, LOCATION = 6,
  READY = 7, CLOSED = 8, INPUT = 9, TOGGLE_SIZE = 10, FOOTER_READY = 11, PHASE = 12, TRANSLATED = 13,
  APP_NAME = 14;

export function compiler() {
  const events = [];
  const host = new URL("./project.mjs", import.meta.url).href;
  let translator, runner, executable, helper, path;
  let failure;
  function failed(stage,message) {
    failure={stage,message};
    events.push([FAILED,message]);
  }
  const stage = text => events.push([STAGE, text]);
  const phase = text => events.push([PHASE, text]);

  // Keep keyboard composition, text selection and paste in a real browser
  // input. The IDE still owns filename checks and document creation.
  const dialog = document.querySelector("#new-app");
  const field = dialog.querySelector("input");
  const error = dialog.querySelector("[role=alert]");
  dialog.onsubmit = event => {
    event.preventDefault();
    events.push([APP_NAME, field.value]);
  };
  dialog.querySelector("button[type=button]").onclick = () => dialog.requestClose();
  dialog.oncancel = () => events.push([APP_NAME, ""]);
  field.oninput = () => { error.textContent = ""; };
  // Keep SDL's global keyboard handlers out of native text editing.
  for (const type of ["keydown", "keypress", "keyup", "paste", "copy", "cut"])
    window.addEventListener(type, event => {
      if (dialog.contains(event.target)) event.stopImmediatePropagation();
    }, true);
  function nameApp(open, problem) {
    if (!open) {
      dialog.close();
      return;
    }
    if (!dialog.open) {
      field.value = "";
      dialog.showModal();
    }
    error.textContent = problem;
    field.focus();
  }

  // The translator can collect the fixed SDK import without draft text.
  // Run sends the actual source to this same worker, even mid-preparation.
  let warmTimer;
  const newTranslator = () => new Worker(new URL("./translate.mjs", import.meta.url), {type:"module"});
  function prepare(input, edited) {
    if (translator || submitted != null) return;
    function warm() {
      const connection = navigator.connection;
      if (document.hidden || connection?.saveData ||
          (connection?.effectiveType && connection.effectiveType !== "4g")) return;
      try {
        translator = newTranslator();
        translator.onerror = discardTranslator;
        translator.postMessage({warm:true, input, host, ui:true, packaged:true});
      } catch {
        discardTranslator();
      }
    }
    if (edited) {
      clearTimeout(warmTimer);
      warm();
    } else if (!navigator.maxTouchPoints && (!navigator.deviceMemory || navigator.deviceMemory > 4)) {
      warmTimer = setTimeout(warm, 500);
    }
  }

  function discardTranslator() {
    translator?.terminate();
    translator = null;
  }

  // Keep the previous app visible until its replacement initializes.
  let frame, pending, submitted, terminalSource, generated, loading;
  function forget() { generated = executable = null; }
  function generatedText(header) { return header ? generated.h : generated.c; }
  function current(source) { return generated?.source === source; }
  function matches(source, attempt) {
    return source === (attempt ? submitted : frame?.program.source ?? terminalSource);
  }

  function place(x, y, width, height, footer) {
    if (!frame) return;
    if (width <= 0 || height <= 0) {
      frame.style.visibility = "hidden";
      return;
    }
    if (footer >= 0) frame.size.show(!!footer);
    Object.assign(frame.style, {
      left:x * 100 + "%", top:y * 100 + "%",
      width:width * 100 + "%", height:height * 100 + "%", visibility:"visible"
    });
  }

  function openApp(program) {
    const start = performance.now();
    phase("Starting app");
    const next = document.createElement("iframe");
    pending = next;
    next.title = "Program output";
    next.style.cssText = "position:absolute;border:0;visibility:hidden";
    next.srcdoc = `<!doctype html><style>
      body {margin:0; overflow:hidden}
      canvas {display:block; width:100vw; height:100vh; outline:none}
      </style><canvas tabindex="0" id="canvas"></canvas>
      <script type="module" src="./ui/host.mjs"></script>`;
    function report(data) {
      if (!next.isConnected) return;
      if (data.embedKey) {
        if (next === frame) frame.size?.key(data.embedKey);
      } else if (data.ready) {
        frame?.remove();
        frame = next;
        frame.program = program;
        document.dispatchEvent(new CustomEvent("ide-running", {detail:program}));
        pending = null;
        if (program.embedded)
          frame.size = sizeButton(frame.contentDocument.body, () => events.push([TOGGLE_SIZE, ""]));
        const startup = Math.round(performance.now() - start);
        events.push([frame.size ? FOOTER_READY : READY, "App ready in " + startup + " ms"]);
        if (program.input.startsWith("local/") && !program.saved && !program.inspect) {
          const {input, source, binary, offset, asm} = program;
          localBuild(input, {input, source, binary, offset, asm}).then(
            () => { if (frame === next) stage("Saved last build on this device"); },
            () => { if (frame === next) stage("Could not save build. Check device storage."); });
        }
      } else if (data.stdout) {
        stage(data.stdout.trimEnd());
      } else {
        next.remove();
        const detail = data.error || "Exit " + data.code;
        if (pending === next) {
          pending = null;
          failed("launch",detail);
        } else {
          frame = null;
          events.push([CLOSED, detail]);
        }
      }
    }
    next.onload = async () => {
      if (!next.isConnected) return;
      try {
        await next.contentWindow.launch(program, report);
      } catch (error) {
        report({error:String(error)});
      }
    };
    document.querySelector("#workspace").append(next);
  }

  // An in-flight compiler or hidden guest never owns the live frame.
  function cancel() {
    clearTimeout(warmTimer);
    pending?.remove();
    pending = submitted = loading = null;
    for (const worker of [translator, runner]) {
      if (!worker) continue;
      worker.onmessage = worker.onerror = null;
      worker.terminate();
    }
    translator = runner = null;
    events.length = 0;
  }

  function stop() {
    cancel();
    frame?.remove();
    frame = null;
  }

  function run(input, source, ui, saved) {
    const inspect = ui && !!this.inspect;
    clearTimeout(warmTimer);
    failure = undefined;
    submitted = source;
    const start = performance.now();
    const elapsed = (since = start) => Math.round(performance.now() - since) + " ms";
    let compiling, linking;
    if (path !== input) {
      path = input;
      executable = helper = terminalSource = null;
    }
    let step=saved?"load":"translate";
    function fail(error) {
      failed(step,error);
      for (const row of error.split("\n")) {
        const match = /^(.+?):(\d+):(\d+):\s*(?:(fatal error|error|warning|note):\s*)?(.*)$/.exec(row);
        if (!match) continue;
        const [, file, line, column, kind, text] = match;
        if (file !== input && !kind) continue;
        // A diagnostic comes from one line, so each field is newline-free.
        events.push([LOCATION, [file, line, column, kind || "error", text].join("\n")]);
      }
    }
    function launch() {
      step="execute";
      if (ui) return openApp({...executable, interruptible:true, embedded:true});
      terminalSource = source;
      events.push([LAUNCH, "Running"]);
      runner.postMessage({module:executable.module, interactive:true});
    }
    if (saved) {
      phase("Opening last build");
      const read = loading = localBuild(input);
      read.then(async program => {
        if (loading !== read) return;
        if (!program) return fail("No saved build yet. Run the app successfully first.");
        const module = await WebAssembly.compile(program.binary);
        if (loading !== read) return;
        stage("Opened last successful build");
        openApp({...program, module, saved:true, interruptible:true, embedded:true});
      }).catch(() => {
        if (loading === read) fail("Cannot open saved build. Run the source to rebuild.");
      });
      return;
    }
    const reuse = executable?.source === source && executable.inspect === inspect;
    if (reuse) {
      stage("Reused executable");
      if (ui) return launch();
    }
    // An unchanged console program needs stdin and stdout but no C tools.
    const preload = reuse ? "" : ui ? "?ui" : "?console";
    runner ??= new Worker(new URL("./execute.mjs" + preload, import.meta.url), {type:"module"});
    runner.onerror = event => {
      runner.terminate();
      runner = null;
      fail(event.message || "Execution worker failed");
    };
    runner.onmessage = ({data}) => {
      if (data.error) return fail(data.error);
      if (data.stage) {
        if (data.stage === "Compiling C") {
          step="compile";
          compiling = performance.now();
        }
        if (data.stage === "Linking") {
          step="link";
          stage("Compiled C in " + elapsed(compiling));
          linking = performance.now();
        }
        return phase(data.stage);
      }
      if (data.input) return events.push([INPUT, ""]);
      if (data.stdout) return events.push([OUTPUT, data.stdout]);
      if (data.module) {
        executable = {input, source, inspect, binary:data.binary, module:data.module, offset:data.offset, asm:data.asm};
        stage("Linked in " + elapsed(linking));
        stage("Built in " + elapsed());
        return launch();
      }
      const exit="Exit " + data.code + "  /  " + elapsed() + " total";
      if (data.code) failed("execute",exit);
      else events.push([EXITED,exit]);
    };
    if (reuse) return launch();
    phase("Translating");
    translator ??= newTranslator();
    translator.onerror = event => {
      discardTranslator();
      fail(event.message || "Translation worker failed");
    };
    translator.onmessage = ({data}) => {
      if (!data.reusable) discardTranslator();
      if (data.error) return fail(data.error);
      stage("Translated in " + elapsed());
      step="compile";
      phase("Preparing C compiler");
      helper = data.helper;
      const {name, c, h} = data;
      generated = {source, c, h};
      events.push([TRANSLATED, name]);
      runner.postMessage({name, c, h, ui, inspect, interactive:true});
    };
    translator.postMessage({input, source, host, helper, ui, packaged:true});
  }
  function hostApp(draftDiffers, buildFailed) {
    if (!frame) return;
    // The editor state describes this request. The running program stays unchanged.
    const event = new CustomEvent("host-app", {detail:frame.program});
    document.dispatchEvent(Object.assign(event, {draftDiffers, buildFailed}));
  }
  return {get failure() { return failure; }, activeGuest:() => frame, backup, recovery, hasRecovery,
    events, forget, generatedText, current, prepare, run, cancel, stop, matches, place, hostApp, save, nameApp,
    offline:() => document.dispatchEvent(new Event("ide-offline")), send:line => runner.postMessage({line})};
}
