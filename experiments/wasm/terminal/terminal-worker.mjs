// One worker per run. Keep synchronous terminal operations next to Wasm.
import {openpty} from './xterm-pty.mjs';

const {master, slave} = openpty();
let acknowledge, exit;
const handlers = {};
function listen(name) {
  return callback => {
    handlers[name] = callback;
    return {dispose() { delete handlers[name]; }};
  };
}

// Forward the xterm addon interface across the worker boundary. The PTY
// releases the next batch only after xterm has parsed the previous one.
master.activate({
  onData: listen('input'),
  onBinary: listen('binary'),
  onResize: listen('resize'),
  write(bytes, done) {
    acknowledge = done;
    postMessage({bytes});
  }
});

function finish() {
  if (exit && !acknowledge) postMessage(exit);
}

async function start({src, args, size}) {
  try {
    if (!WebAssembly.Suspending) throw Error('This program requires WebAssembly JSPI.');
    handlers.resize(size);
    const {default: create} = await import(src);
    await create({
      pty: slave,
      arguments: args,
      preRun: [module => { module.ENV.TERM = 'xterm-256color'; }],
      onRuntimeInitialized: () => postMessage({running: true}),
      onAbort: reason => postMessage({error: String(reason)}),
      onExit(code) {
        exit = {code};
        finish();
      }
    });
  } catch (error) {
    if (!exit) postMessage({error: String(error)});
  }
}

self.onmessage = ({data}) => {
  if (data.src) return start(data);
  if (data.ack) {
    const done = acknowledge;
    acknowledge = null;
    done();
    finish();
  } else if (!exit) handlers[data.type](data.value);
};
