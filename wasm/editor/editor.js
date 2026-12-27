function openEditor({sources, canRun, meta, lispPath, assets = './'}) {
  const get = id => document.getElementById(id);
  const host = meta ? new URL(assets + 'project.mjs', location.href).href : null;
  const editor = get('source'), go = get('go'), run = get('run'), output = get('output');
  const statusLine = get('status'), actions = get('actions'), cancel = get('stop');
  const sample = get('sample'), edits = {}, form = get('repl'), line = get('expression');
  const isLisp = () => sample.value === lispPath;
  const screen = get('screen'), save = get('export'), web = get('export-web');
  const isUI = () => !!sample.selectedOptions[0]?.hasAttribute('data-ui');
  const tabs = screen ? ['app','c','h','console'] : ['c','h','console'];
  const embedded = get('binary');
  let url = assets + 'translate.mjs', bytes;
  if (embedded) {
    for (const path of Object.keys(sources)) sample.add(new Option(path, path));
    url = URL.createObjectURL(new Blob([get('worker').textContent], {type:'text/javascript'}));
    const encoded = embedded.textContent;
    bytes = Uint8Array.fromBase64 ? Uint8Array.fromBase64(encoded) :
      Uint8Array.from(atob(encoded), c => c.charCodeAt(0));
    if (canRun) {
      get('title').textContent = meta ? 'Meta playground' : 'Local playground';
      document.title = 'x2c | ' + get('title').textContent;
      get('kind').textContent = 'Memory64 / Clang + LLD / Local';
      get('console').hidden = false;
    } else {
      actions.replaceChildren(go);
      sample.replaceWith(document.createTextNode(sample.selectedOptions[0].text));
    }
  }

  let tab, result = {}, translator, runner, helper, helperUI, session = false;
  const commands = [];
  let position = 0, draft = '';
  function show(ext) {
    tab = ext;
    for (const key of tabs) get(key).setAttribute('aria-pressed', String(tab === key));
    if (screen) {
      screen.hidden = tab !== 'app';
      output.hidden = !screen.hidden;
    }
    const error = result.error || (tab === 'console' && result.runError);
    output.className = error ? 'error' : tab === 'console' ? 'console' : '';
    output.textContent = error || result[tab] || '';
    output.scrollTop = tab === 'console' ? output.scrollHeight : 0;
    output.scrollLeft = 0;
  }
  function append(text) {
    result.console = ((result.console || '') + text).slice(-1024 * 1024);
    if (tab === 'console') show(tab);
  }
  function busy(active) {
    actions.hidden = active;
    cancel.hidden = !active && !session;
    if (screen) get('app').hidden = !isUI() || !session;
    if (save) {
      save.hidden = web.hidden = !isUI();
      save.disabled = web.disabled = active || !result.binary;
    }
    if (form) {
      form.hidden = !isLisp();
      line.disabled = get('send').disabled = !session || active;
      run.textContent = session ? 'Restart' : 'Run';
    }
  }
  function finish(message) {
    busy(false);
    statusLine.textContent = message;
    show(tab);
  }
  function closeApp() {
    screen?.replaceChildren();
    if (tab === 'app') show('console');
  }
  function startApp(report) {
    const frame = document.createElement('iframe');
    frame.title = 'x2cui application';
    frame.srcdoc = '<!doctype html><style>body{margin:0}canvas{display:block;max-width:100%;max-height:100vh;margin:auto}</style>' +
      '<canvas id="canvas" tabindex="0"></canvas><script type="module" src="' + assets + 'ui/host.mjs"><\/script>';
    const send = data => {
      if (frame.isConnected) report({data});
    };
    frame.onload = async () => {
      if (!frame.isConnected) return;
      try {
        await frame.contentWindow.launch(result, send);
      } catch (e) {
        send({error:String(e)});
      }
    };
    screen.replaceChildren(frame);
    show('app');
  }
  function discardTranslator() {
    translator?.terminate();
    translator = null;
  }
  // The UI runs in the frame. Both compiler workers are idle after launch.
  function endSession() {
    if (!screen?.firstChild) return stop();
    closeApp();
    session = false;
  }
  function stop() {
    closeApp();
    discardTranslator();
    runner?.terminate();
    runner = null;
    session = false;
    finish('Stopped');
  }

  // Keep generated C and the executable only while the input is unchanged.
  function start(action, expression) {
    if (actions.hidden) return;
    const evaluating = expression !== undefined;
    if (session && !evaluating) endSession();
    busy(true);
    const times = [];
    let since = performance.now();
    function record(label) {
      const now = performance.now();
      times.push(label + ' ' + (now - since).toFixed(1) + ' ms');
      since = now;
    }
    function done(message) {
      finish([message, ...times].join(' / '));
    }
    function fail(message) {
      closeApp();
      session = false;
      result.runError = (result.console || '') + message;
      show('console');
      done(message.split('\n')[0]);
    }
    function buildOrRun() {
      show('console');
      if (!runner) runner = new Worker(assets + 'execute.mjs', {type:'module'});
      runner.onerror = e => {
        runner.terminate();
        runner = null;
        fail(e.message || 'Unable to start the playground worker.');
      };
      function runProgram() {
        result.console = result.diagnostics;
        statusLine.textContent = 'Running...';
        if (isUI()) return startApp(runner.onmessage);
        runner.postMessage({module:result.module, lisp:isLisp()});
      }
      runner.onmessage = ({data}) => {
        if (data.error) return fail(data.error);
        if (data.stdout) return append(data.stdout);
        if (data.stage) {
          if (data.stage === 'Linking') record('Compile');
          statusLine.textContent = data.stage + '...';
        } else if (data.module) {
          record(data.reused ? 'Reused executable' : 'Link');
          Object.assign(result, data);
          result.console = data.diagnostics + (data.reused ? 'Reused ' : 'Compiled and linked ') +
            data.bytes.toLocaleString() + ' bytes. Press Run to execute.';
          if (action === 'compile') return done('Ready to run');
          runProgram();
        } else if (data.ready || evaluating) {
          session = true;
          record(evaluating ? 'Evaluate' : 'Run');
          if (isUI()) {
            show('app');
            return done('x2cui running');
          }
          append(data.ready ? 'Lisp is ready. Enter an expression below.\n' : data.value + '\n');
          done('Lisp session');
          line.focus({preventScroll:true});
        } else {
          record('Run');
          closeApp();
          session = false;
          result.console ||= '(no output)';
          done('Exit ' + data.code + ' / ' + result.bytes.toLocaleString() + ' bytes');
        }
      };
      if (evaluating) {
        append('> ' + expression + '\n');
        statusLine.textContent = 'Evaluating...';
        return runner.postMessage({expression});
      }
      if (result.module && action === 'run') {
        times.push('Reused executable');
        return runProgram();
      }
      delete result.module;
      delete result.binary;
      statusLine.textContent = 'Loading Clang...';
      runner.postMessage({name:result.name, c:result.c, h:result.h, ui:isUI(),
                          lisp:isLisp(), fresh:action !== 'run'});
    }
    if (evaluating) return buildOrRun();
    if (result.c && (action === 'compile' || action === 'run')) {
      delete result.runError;
      delete result.console;
      if (!result.module || action === 'compile') times.push('Reused C');
      return buildOrRun();
    }
    result = {};
    show('c');
    statusLine.textContent = 'Translating...';
    if (action === 'all') {
      discardTranslator();
      helper = null;
    }
    if (!runner && (action === 'run' || action === 'compile')) {
      runner = new Worker(assets + (isUI() ? 'execute.mjs?ui' : 'execute.mjs?console'), {type:'module'});
      runner.onerror = () => { runner = null; };
    }
    translator ??= new Worker(url, {type:'module'});
    function translated({helper:next, reusable, ...data}) {
      if (!reusable) discardTranslator();
      record('Translate');
      helper = next;
      helperUI = isUI();
      result = data;
      if (data.stats?.bytes) {
        const label = data.stats.packaged ? 'Packaged helper' :
          data.stats.reused ? 'Reused helper' : 'Built helper';
        times.push(label + ' ' + data.stats.bytes.toLocaleString() + ' bytes');
        times.push('Compiler queries ' + data.stats.queries);
      }
      if (data.error) return done('Translation failed');
      if (action === 'translate') return done('Generated C and header');
      buildOrRun();
    }
    translator.onmessage = e => translated(e.data);
    translator.onerror = e => translated({error:e.message || 'The translator worker could not start.'});
    translator.postMessage({input:sample.value, source:editor.value, bytes, host,
      ui:isUI(), helper, packaged:action !== 'all'});
  }
  for (const key of tabs) get(key).onclick = () => show(key);
  async function download(name) {
    const app = result;
    const binary = app.binary;
    save.disabled = web.disabled = true;
    try {
      const file = name ? await (await import('./ui/web-app.mjs')).webApp(app, name) :
        await (await import('./ui/export.mjs')).application(app);
      if (app !== result || app.binary !== binary) return;
      const link = document.createElement('a');
      link.download = app.name + (name ? '.zip' : '.html');
      link.href = URL.createObjectURL(file);
      link.click();
      setTimeout(() => URL.revokeObjectURL(link.href), 1000);
      if (name) statusLine.textContent = 'Exported ' + link.download + '. Serve the unzipped folder over HTTPS.';
    } catch (error) {
      if (app === result) statusLine.textContent = 'Export failed. ' + error.message;
    } finally {
      if (app === result) save.disabled = web.disabled = actions.hidden || !app.binary;
    }
  }
  if (save) {
    save.onclick = () => download();
    const dialog = get('web-dialog'), name = get('web-name');
    web.onclick = () => {
      name.value = result.name.replaceAll('-', ' ').replace(/\b\w/g, c => c.toUpperCase());
      dialog.showModal();
      name.select();
    };
    get('web-cancel').onclick = () => dialog.close();
    get('web-form').onsubmit = event => {
      event.preventDefault();
      dialog.close();
      download(name.value.trim());
    };
  }
  function clearResult() {
    if (actions.hidden) stop();
    else if (session) endSession();
    result = {};
    show(canRun ? 'console' : 'c');
    busy(false);
    statusLine.textContent = helper && sample.value in edits ?
      'Run checks for reusable helper code. Run All rebuilds everything.' :
      isUI() ? 'Ready. Run builds and opens the application.' :
      isLisp() ? 'Run All starts a new Lisp session.' :
      canRun ? 'Ready. Run All builds and runs from scratch.' : 'Ready to translate.';
  }
  function loadExample() {
    discardTranslator();
    // Console and UI helpers use different SDKs. A console helper must
    // not suppress the first UI edit's import warmup.
    if (helperUI !== isUI()) helper = null;
    editor.value = edits[sample.value] ?? sources[sample.value];
    editor.scrollTo(0, 0);
    if (line) {
      line.value = draft = '';
      commands.length = position = 0;
    }
    clearResult();
  }
  sample.onchange = loadExample;
  get('reset').onclick = () => { helper = null; delete edits[sample.value]; loadExample(); };
  editor.oninput = () => {
    edits[sample.value] = editor.value;
    clearResult();
    if (isUI() && host && !translator && !helper) {
      translator = new Worker(url, {type:'module'});
      translator.onerror = discardTranslator;
      translator.postMessage({warm:true, input:sample.value, host, ui:true, packaged:true});
    }
  };
  editor.onkeydown = e => {
    if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') {
      e.preventDefault();
      start(canRun ? 'run' : 'translate');
    }
  };
  if (form) {
    line.onkeydown = e => {
      if (!['ArrowUp', 'ArrowDown'].includes(e.key)) return;
      e.preventDefault();
      if (position === commands.length) draft = line.value;
      position = Math.min(commands.length, Math.max(0, position + (e.key === 'ArrowUp' ? -1 : 1)));
      line.value = commands[position] ?? draft;
    };
    form.onsubmit = e => {
      e.preventDefault();
      if (!session || !line.value.trim()) return;
      commands.push(line.value);
      if (commands.length > 100) commands.shift();
      position = commands.length;
      start('evaluate', line.value);
      line.value = draft = '';
    };
  }
  cancel.onclick = stop;
  go.onclick = () => start('translate');
  if (canRun) {
    get('compile').onclick = () => start('compile');
    run.onclick = () => start('run');
    get('all').onclick = () => start('all');
  }
  loadExample();
  if (!canRun) start('translate');
}
