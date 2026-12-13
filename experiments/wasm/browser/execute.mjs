// This worker gets the translated files. All compiler inputs stay in memory.
import {runLLVM} from './clang/bundle.js';

const compile = [
  'clang', '-cc1', '-triple', 'wasm64-unknown-emscripten', '-Os', '-emit-obj',
  '-target-feature', '+exception-handling', '-target-feature', '+multivalue',
  '-target-feature', '+reference-types', '-exception-model=wasm',
  '-mllvm', '-wasm-enable-sjlj', '-mllvm', '-wasm-use-legacy-eh=0',
  '-fgnuc-version=4.2.1', '-iquote', 'runtime', '-isystem', 'builtin',
  '-isystem', 'sys', '-ferror-limit', '6', '-o', 'main.o', '-x', 'c'
];
const link = [
  'wasm-ld', '-mwasm64', '--strip-debug', '-z', 'stack-size=8388608',
  '--initial-memory=67108864', '--no-stack-first', '--extra-features=extended-const',
  '--allow-undefined-file=unsupported.txt', '-o', 'main.wasm', 'main.o'
];

// The Lisp bindings pull these Emscripten libc references into even a
// pure expression. Trap on use. Keep link errors for unknown symbols.
const unsupported = [
  'faccessat', 'chdir', 'chmod', 'dup3', 'getcwd', 'pipe2', 'getdents64',
  'readlinkat', 'renameat', 'symlinkat', 'unlinkat'
].map(name => '__syscall_' + name);

async function load() {
  const response = await fetch(new URL('sysroot.gz', import.meta.url));
  if (!response.ok) throw Error('Unable to load the C headers and runtime.');
  const stream = response.body.pipeThrough(new DecompressionStream('gzip'));
  const {includes, objects} = await new Response(stream).json();
  for (const [name, data] of Object.entries(objects)) {
    objects[name] = Uint8Array.fromBase64 ? Uint8Array.fromBase64(data) :
      Uint8Array.from(atob(data), c => c.charCodeAt(0));
  }
  return {includes, objects};
}

// Standalone Emscripten passes 64-bit addresses and sizes, including the
// two fields of each iovec. These programs have no files or environment.
async function execute(module) {
  let instance, code = 0, size = 0;
  const exit = {};
  const output = new Uint8Array(1024 * 1024);
  const memory = () => new DataView(instance.exports.memory.buffer);
  const put = (p, value) => memory().setBigUint64(Number(p), BigInt(value), true);
  const wasi = {
    proc_exit(status) { code = status; throw exit; },
    environ_sizes_get(count, length) { put(count, 0); put(length, 0); return 0; },
    environ_get() { return 0; },
    args_sizes_get(count, length) { put(count, 0); put(length, 0); return 0; },
    args_get() { return 0; },
    random_get(address, length) {
      const bytes = new Uint8Array(memory().buffer, Number(address), Number(length));
      for (let i = 0; i < bytes.length; i += 65536)
        crypto.getRandomValues(bytes.subarray(i, i + 65536));
      return 0;
    },
    clock_time_get(id, precision, address) {
      const ns = id === 0 ? BigInt(Date.now()) * 1000000n : BigInt(Math.floor(performance.now() * 1e6));
      put(address, ns);
      return 0;
    },
    fd_close() { return 8; },
    fd_fdstat_get() { return 8; },
    fd_seek() { return 8; },
    fd_read(fd, iov, count, n) {
      if (fd !== 0) return 8;
      put(n, 0);
      return 0;
    },
    fd_write(fd, iov, count, n) {
      if (fd !== 1 && fd !== 2) return 8;
      const view = memory(), start = size;
      for (let i = 0, p = Number(iov); i < count; i++, p += 16) {
        const offset = Number(view.getBigUint64(p, true));
        const length = Number(view.getBigUint64(p + 8, true));
        if (length > output.length - size) throw Error('Output exceeded 1 MiB.');
        output.set(new Uint8Array(view.buffer, offset, length), size);
        size += length;
      }
      put(n, size - start);
      return 0;
    }
  };
  const env = {};
  for (const name of unsupported) {
    env[name] = () => { throw Error('Unsupported in the playground: ' + name); };
  }
  instance = await WebAssembly.instantiate(module, {env, wasi_snapshot_preview1: wasi});
  const text = () => new TextDecoder().decode(output.subarray(0, size));
  try { instance.exports._start(); }
  catch (e) {
    if (e !== exit) throw Error(text() + String(e));
  }
  return {code, output:text()};
}

let tools;
self.onmessage = async ({data:{name, c, h, module}}) => {
  if (module) {
    try { postMessage(await execute(module)); }
    catch (e) { postMessage({error:'Execution failed\n' + String(e)}); }
    return;
  }
  let diagnostics = '';
  const decoder = new TextDecoder();
  const options = {decodeASCII:false, fetchProgress:() => {},
    stderr:chunk => { diagnostics += decoder.decode(chunk || undefined, {stream:!!chunk}); }};
  let stage = 'Loading Clang';
  function progress(name) {
    stage = name;
    postMessage({stage});
  }
  try {
    tools ??= await load();
    const {includes, objects} = tools;
    progress('Compiling C');
    const files = {...includes, [name + '.c']:c, [name + '.h']:h};
    const compiled = await runLLVM([...compile, name + '.c'], files, options);
    progress('Linking');
    const linked = await runLLVM([...link, ...Object.keys(objects)],
      {...objects, 'main.o':compiled['main.o'], 'unsupported.txt':unsupported.join('\n')}, options);
    const program = linked['main.wasm'];
    postMessage({module:await WebAssembly.compile(program), diagnostics, bytes:program.length});
  } catch (e) {
    postMessage({error:stage + ' failed\n' + diagnostics + (e.message || String(e))});
  }
};
