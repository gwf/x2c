// The IDE owns the draft. Keep one successful executable and the browser
// objects that cannot cross into its Wasm memory here.
const STAGE = 1, OUTPUT = 2, LAUNCH = 3, EXITED = 4, FAILED = 5, LOCATION = 6;

export function compiler() {
  const events = [];
  const host = new URL("./project.mjs", import.meta.url).href;
  let translator, runner, executable, helper, path;
  const stage = text => events.push([STAGE, text]);

  function stop() {
    for (const worker of [translator, runner]) {
      if (!worker) continue;
      worker.onmessage = worker.onerror = null;
      worker.terminate();
    }
    translator = runner = null;
    events.length = 0;
  }

  function run(input, source) {
    const start = performance.now();
    const elapsed = () => Math.round(performance.now() - start) + " ms";
    if (path !== input) {
      path = input;
      executable = helper = null;
    }
    function fail(error) {
      events.push([FAILED, error]);
      const line = error.split("\n").find(text => text.startsWith(input + ":"));
      const match = line?.slice(input.length).match(/^:(\d+):(\d+)/);
      if (match) events.push([LOCATION, match[1] + ":" + match[2]]);
    }
    function launch() {
      events.push([LAUNCH, "Running"]);
      runner.postMessage({module:executable.module});
    }
    runner ??= new Worker(new URL("./execute.mjs?console", import.meta.url), {type:"module"});
    runner.onerror = event => {
      runner.terminate();
      runner = null;
      fail(event.message || "Execution worker failed");
    };
    runner.onmessage = ({data}) => {
      if (data.error) return fail(data.error);
      if (data.stage) return stage(data.stage);
      if (data.stdout) return events.push([OUTPUT, data.stdout]);
      if (data.module) {
        executable = {source, module:data.module};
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
      runner.postMessage({name, c, h});
    };
    translator.postMessage({input, source, host, helper, packaged:true});
  }
  return {events, run, stop};
}
