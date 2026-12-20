// The IDE owns the draft. Keep one successful executable and the browser
// objects that cannot cross into its Wasm memory here.
import {sizeButton} from "./expand.mjs";

const STAGE = 1, OUTPUT = 2, LAUNCH = 3, EXITED = 4, FAILED = 5, LOCATION = 6,
  READY = 7, CLOSED = 8, INPUT = 9, TOGGLE_SIZE = 10, FOOTER_READY = 11;

export function compiler() {
  const events = [];
  const host = new URL("./project.mjs", import.meta.url).href;
  let translator, runner, executable, helper, path;
  const stage = text => events.push([STAGE, text]);

  // Keep the previous app visible until its replacement initializes.
  let frame, pending, submitted, terminalSource;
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
    const next = document.createElement("iframe");
    pending = next;
    next.title = "Program output";
    next.style.cssText = "position:fixed;border:0;visibility:hidden";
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
        pending = null;
        if (program.embedded)
          frame.size = sizeButton(frame.contentDocument.body, () => events.push([TOGGLE_SIZE, ""]));
        events.push([frame.size ? FOOTER_READY : READY, "Application running"]);
      } else if (data.stdout) {
        stage(data.stdout.trimEnd());
      } else {
        next.remove();
        const detail = data.error || "Exit " + data.code;
        if (pending === next) {
          pending = null;
          events.push([FAILED, detail]);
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
    document.body.append(next);
  }

  // An in-flight compiler or hidden guest never owns the live frame.
  function cancel() {
    pending?.remove();
    pending = submitted = null;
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

  function run(input, source, ui) {
    submitted = source;
    const start = performance.now();
    const elapsed = () => Math.round(performance.now() - start) + " ms";
    if (path !== input) {
      path = input;
      executable = helper = terminalSource = null;
    }
    function fail(error) {
      events.push([FAILED, error]);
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
      if (ui) return openApp({...executable, interruptible:true, embedded:true});
      terminalSource = source;
      events.push([LAUNCH, "Running"]);
      runner.postMessage({module:executable.module, interactive:true});
    }
    runner ??= new Worker(new URL(ui ? "./execute.mjs?ui" : "./execute.mjs?console", import.meta.url), {type:"module"});
    runner.onerror = event => {
      runner.terminate();
      runner = null;
      fail(event.message || "Execution worker failed");
    };
    runner.onmessage = ({data}) => {
      if (data.error) return fail(data.error);
      if (data.stage) return stage(data.stage);
      if (data.input) return events.push([INPUT, ""]);
      if (data.stdout) return events.push([OUTPUT, data.stdout]);
      if (data.module) {
        executable = {input, source, binary:data.binary, module:data.module, offset:data.offset, asm:data.asm};
        stage("Built in " + elapsed());
        return launch();
      }
      events.push([data.code ? FAILED : EXITED, "Exit " + data.code + "  /  " + elapsed() + " total"]);
    };
    if (executable?.source === source) {
      stage("Reused executable");
      return launch();
    }
    stage("Translating");
    translator ??= new Worker(new URL("./translate.mjs", import.meta.url), {type:"module"});
    translator.onerror = event => {
      translator.terminate();
      translator = null;
      fail(event.message || "Translation worker failed");
    };
    translator.onmessage = ({data}) => {
      if (!data.reusable) {
        translator.terminate();
        translator = null;
      }
      if (data.error) return fail(data.error);
      helper = data.helper;
      const {name, c, h} = data;
      runner.postMessage({name, c, h, ui, interactive:true});
    };
    translator.postMessage({input, source, host, helper, ui, packaged:true});
  }
  function hostApp() {
    // A failed build can leave an older program running.
    if (frame) document.dispatchEvent(new CustomEvent("host-app", {detail:frame.program}));
  }
  return {events, run, cancel, stop, matches, place, hostApp, send:line => runner.postMessage({line})};
}
