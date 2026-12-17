const get = id => document.getElementById(id);
const editor = get('source'), button = get('run'), app = get('app');
let current, worker, original, stage, since;
let run = 0;

function record(event, ...numbers) {
  // Never send source, diagnostics or keyboard contents back to the Mac.
  fetch('./result', {method:'POST', body:JSON.stringify([run, event, ...numbers])})
    .then(r => { if (!r.ok) throw Error(); })
    .catch(() => get('report').textContent = 'Mac disconnected. Read the results on this page.');
}
function metric(label, value) {
  const name = document.createElement('dt'), item = document.createElement('dd');
  name.textContent = label;
  item.textContent = value;
  get('metrics').append(name, item);
}
function mark(state, label) {
  get(stage).className = state;
  get(stage).querySelector('output').value = label;
}
function begin(next) {
  stage = next;
  since = performance.now();
  mark('busy', 'Working');
  record('begin-' + stage);
}
function finish({memory = [], stats}) {
  const ms = Math.round(performance.now() - since);
  mark('done', ms.toLocaleString() + ' ms');
  const labels = {probe:['x2c check'], translate:['x2c', ...(stats?.packaged ? ['Project helper'] : [])],
    compile:['Clang'], link:['LLD'], start:['Application']};
  memory.forEach((bytes, i) => {
    metric(labels[stage][i] || 'Helper build ' + i, (bytes / 1048576).toFixed(2) + ' MiB');
  });
  record(stage, ms, ...memory);
}
function clear() {
  current = null;
  worker?.terminate();
  worker = null;
  app.replaceChildren();
  get('metrics').replaceChildren();
  get('error').textContent = get('result').textContent = '';
  for (const li of document.querySelectorAll('li')) {
    li.className = '';
    li.querySelector('output').value = '';
  }
  button.textContent = 'Build and run';
}
function request(data) {
  return new Promise((resolve, reject) => {
    worker = new Worker('./worker.mjs', {type:'module'});
    worker.onerror = e => reject(Error(e.message || 'Worker failed to start.'));
    worker.onmessage = ({data}) => {
      if (data.error) return reject(Error(data.error));
      if (data.stage === 'Linking') {
        finish(data);
        begin('link');
      } else if (!data.stage) {
        worker.terminate();
        worker = null;
        finish(data);
        resolve(data);
      }
    };
    worker.postMessage(data);
  });
}
function launch(program) {
  const frame = document.createElement('iframe');
  frame.title = 'Your counter';
  frame.src = './app.html';
  return new Promise((resolve, reject) => {
    frame.onload = async () => {
      if (!frame.isConnected) return;
      let taps = 0, matched = false;
      try {
        await frame.contentWindow.start(program, data => {
          if (!frame.isConnected) return;
          if (data.error) {
            get('error').textContent = data.error;
            reject(Error(data.error));
          }
          if (data.ready) {
            finish(data);
            resolve();
          }
          if (data.stdout) {
            const text = data.stdout.trim();
            if (/^Count -?\d+$/.test(text)) {
              record('count', ++taps);
            }
            if (text === 'Matched' || text === 'Try again') {
              matched = text === 'Matched';
              record(matched ? 'matched' : 'mismatch');
            }
            get('result').textContent = text === 'Matched' ? 'Keyboard passed' :
              [text, matched && 'Keyboard passed'].filter(Boolean).join(' / ');
          }
        });
      } catch (error) { reject(error); }
    };
    app.replaceChildren(frame);
  });
}
async function build() {
  clear();
  const token = current = {};
  run++;
  button.textContent = 'Stop';
  record('edited', Number(editor.value !== original));
  begin('probe');
  try {
    const test = await request({input:'examples/check.x', source:'int main(void) { List a = %(1 2); return 0; }'});
    metric('Check C', test.c.length + ' chars');
    begin('translate');
    const {name, c, h, stats} = await request({
      input:'packages/x2cui/examples/counter.x', source:editor.value, ui:true, packaged:true,
      host:new URL('./try/project.mjs', location.href).href
    });
    metric('Helper queries', stats.queries.toLocaleString());
    record('queries', stats.queries, Number(!!stats.packaged));
    begin('compile');
    const program = await request({name, c, h, ui:true});
    metric('Linked Wasm', program.bytes.toLocaleString() + ' B');
    record('bytes', program.bytes);
    begin('start');
    await launch(program);
    if (current !== token) return;
    get('result').textContent = 'Tap Add twice. Then try the text field.';
    app.scrollIntoView({block:'start'});
  } catch (error) {
    if (current !== token) return;
    record('failed-' + stage);
    mark('failed', 'Failed');
    app.replaceChildren();
    get('error').textContent = error.message;
    worker?.terminate();
    worker = current = null;
    button.textContent = 'Try again';
  }
}

button.onclick = () => {
  if (current) { record('stop'); clear(); }
  else build();
};
editor.oninput = clear;
get('reset').onclick = () => { editor.value = original; editor.scrollTo(0, 0); clear(); };
document.onvisibilitychange = () => {
  if (current) record('visible', Number(!document.hidden));
};
try {
  const response = await fetch('./counter.x');
  if (!response.ok) throw Error('Could not load counter.x.');
  original = editor.value = await response.text();
  get('reset').disabled = false;
  editor.disabled = false;
  const features = [
    WebAssembly.validate(new Uint8Array([0,97,115,109,1,0,0,0,5,3,1,4,1])),
    !!WebAssembly.Suspending, !!document.createElement('canvas').getContext('webgl2'),
    !!window.DecompressionStream, !!Uint8Array.fromBase64
  ];
  record('browser', ...features.map(Number));
  const missing = ['Memory64','JSPI','WebGL 2','gzip','base64 decoding'].filter((_, i) => !features[i]);
  if (missing.length) throw Error('This browser lacks ' + missing.join(', ') + '.');
  button.disabled = false;
} catch (error) { get('error').textContent = error.message; }
