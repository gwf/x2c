import {instantiate, prepare} from './engine.mjs';

let build, buildUI, session;
const prepareUI = () => import('./ui/toolchain.mjs').then(m => m.prepareUI());
const preload = new URL(import.meta.url).search;
if (preload === '?ui')
  buildUI = prepareUI().catch(() => null);
if (preload === '?console')
  build = prepare().catch(() => null);
const limit = 1024 * 1024;
const decoder = new TextDecoder();
let pending = '', sent = 0, size = 0;

// A guest can keep running after it prints. Batch rapid writes so they
// cannot fill the browser's event queue with one message per character.
function flush() {
  if (pending) postMessage({stdout:pending});
  pending = '';
  sent = performance.now();
}
function write(bytes) {
  size += bytes.length;
  if (size > limit) throw Error('Output exceeded 1 MiB.');
  pending += decoder.decode(bytes, {stream:true});
  if (!sent || performance.now() - sent >= 40) flush();
}

function evaluate(source) {
  const bytes = new TextEncoder().encode(source + '\0');
  const ptr = session.malloc(BigInt(bytes.length));
  if (!ptr) throw Error('Out of memory.');
  new Uint8Array(session.memory.buffer, Number(ptr), bytes.length).set(bytes);
  const answer = session.lisp_eval(ptr);
  session.free(ptr);
  if (!answer) throw Error('Missing Lisp result.');
  const text = new Uint8Array(session.memory.buffer, Number(answer));
  const end = text.indexOf(0);
  if (end < 0 || end > limit) throw Error('Invalid or oversized Lisp result.');
  const value = new TextDecoder().decode(text.subarray(0, end));
  session.free(answer);
  return {value};
}

self.onmessage = async ({data:{name, c, h, module, lisp, ui, expression}}) => {
  let stage = 'Execution';
  size = sent = 0;
  try {
    if (expression !== undefined || module) {
      let result;
      if (expression !== undefined) result = evaluate(expression);
      else if (lisp) {
        session = instantiate(module, {}, write);
        result = {ready:true};
      } else result = instantiate(module, {}, write);
      pending += decoder.decode();
      flush();
      postMessage(result);
      return;
    }
    stage = 'Loading Clang';
    if (ui) buildUI = await buildUI ?? await prepareUI();
    else build = await build ?? await prepare();
    const files = {[name + '.c']:c, [name + '.h']:h};
    const compile = ui ? buildUI : build;
    postMessage(compile(files, [name + '.c'], lisp && 'lisp', name => {
      stage = name;
      postMessage({stage});
    }));
  } catch (e) {
    session = null;
    pending += decoder.decode();
    flush();
    postMessage({error:stage + ' failed\n' + (e.message || String(e))});
  }
};
