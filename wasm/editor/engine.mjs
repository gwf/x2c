// Shared by the execution worker and the optional project helper host.
import {loadAsset} from './assets.mjs';

const compile = [
  'clang', '-cc1', '-triple', 'wasm64-unknown-emscripten', '-Os', '-emit-obj',
  '-target-feature', '+exception-handling', '-target-feature', '+multivalue',
  '-target-feature', '+reference-types', '-exception-model=wasm',
  '-mllvm', '-wasm-enable-sjlj', '-mllvm', '-wasm-use-legacy-eh=0',
  '-fgnuc-version=4.2.1', '-iquote', 'runtime', '-isystem', 'builtin',
  '-isystem', 'sys', '-ferror-limit', '6', '-x', 'c'
];
const link = [
  'wasm-ld', '-mwasm64', '--strip-debug', '-z', 'stack-size=8388608',
  '--initial-memory=67108864', '--no-stack-first', '--extra-features=extended-const',
  '--allow-undefined-file=unsupported.txt', '-o', 'main.wasm'
];

// The Lisp bindings pull these Emscripten libc references into even a
// pure expression. Trap on use. Keep link errors for unknown symbols.
const unsupported = [
  'faccessat', 'chdir', 'chmod', 'dup3', 'getcwd', 'pipe2', 'getdents64',
  'readlinkat', 'renameat', 'symlinkat', 'unlinkat'
].map(name => '__syscall_' + name);

export async function archive(path) {
  const response = await loadAsset(path);
  const stream = response.body.pipeThrough(new DecompressionStream('gzip'));
  return new Response(stream).json();
}

export const decode = data => Uint8Array.fromBase64 ? Uint8Array.fromBase64(data) :
  Uint8Array.from(atob(data), c => c.charCodeAt(0));

export async function sysroot(extend) {
  const {runLLVM} = await import('./clang/bundle.js');
  const sdk = await archive('sysroot.gz');
  extend?.(sdk.includes);
  // YoWASP encodes string files on every invocation. Encode the fixed
  // header tree once, including any package headers added above.
  const encoder = new TextEncoder();
  function encodeHeaders(dir) {
    for (const [name, entry] of Object.entries(dir)) {
      if (typeof entry === 'string') dir[name] = encoder.encode(entry);
      else encodeHeaders(entry);
    }
  }
  encodeHeaders(sdk.includes);
  await runLLVM(null, {}, {fetchProgress:() => {}});
  return {...sdk, runLLVM};
}

// Project helpers must answer synchronously. YoWASP supports synchronous
// calls after loading its resources. Collect diagnostics for one build.
export function tools(runLLVM) {
  let diagnostics = '';
  const decoder = new TextDecoder();
  function llvm(args, tree, stdout) {
    try {
      return runLLVM(args, tree, {synchronously:true, decodeASCII:false, stdout,
        stderr:chunk => { diagnostics += decoder.decode(chunk || undefined, {stream:!!chunk}); }});
    } catch (e) {
      throw Error(diagnostics || String(e));
    }
  }
  function executable(program) {
    return {module:new WebAssembly.Module(program), diagnostics, bytes:program.length};
  }
  return {llvm, executable};
}

// YoWASP copies the entire virtual file on every append. Wasm objects
// include the bytes of zero-filled arrays, so stream Clang's binary output
// and join the chunks once. A null chunk signals a flush.
function compileObject(llvm, args, tree) {
  const chunks = [];
  let size = 0;
  llvm(args, tree, chunk => {
    if (chunk) {
      chunks.push(chunk);
      size += chunk.length;
    }
  });
  if (chunks.length === 1) return chunks[0];
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.length;
  }
  return bytes;
}

// YoWASP expects nested directories. Keep generated headers beside their
// owners, including units in different directories with the same stem.
export function compileUnits(llvm, flags, includes, files, sources, checks = [], library) {
  const tree = Object.create(null);
  for (const [path, text] of Object.entries(files)) {
    const parts = path.split('/');
    const name = parts.pop();
    let dir = tree;
    for (const part of parts) dir = dir[part] ??= Object.create(null);
    dir[name] = text;
  }
  const args = sources[0].startsWith('local/') ? [...flags, '-iquote', 'local'] : flags;
  // One compatible library per loaded backend. A changed header, source,
  // target flag or inspection setting invalidates the complete object set.
  const shared = name => name.startsWith('local/lib/');
  const names = Object.keys(files).filter(shared).sort();
  const key = names.length && JSON.stringify([flags, names.map(name => [name, files[name]])]);
  const previous = key && library.key === key ? library.objects : {};
  const inputs = {}, objects = {};
  for (const name of [...sources, ...checks]) {
    const mount = shared(name) ? {local:{lib:tree.local.lib}} : tree;
    const object = previous[name] ??
      compileObject(llvm, [...args, '-o', '-', name], {...includes, ...mount});
    if (shared(name)) objects[name] = object;
    if (sources.includes(name)) inputs[encodeURIComponent(name) + '.o'] = object;
  }
  if (key) Object.assign(library, {key, objects});
  return inputs;
}

export async function prepare(extend) {
  const {includes, objects, runLLVM} = await sysroot(extend);
  for (const [name, data] of Object.entries(objects)) objects[name] = decode(data);
  const {'loop.o':loop, 'guest.o':guest, 'crt1_reactor.o':crt, 'crt1.o':start, ...libs} = objects;

  const library = {};
  return function build(files, sources, reactor, progress = () => {}, interactive, inspect, checks) {
    const {llvm, executable} = tools(runLLVM);
    progress('Compiling C');
    const inputs = compileUnits(llvm, compile, includes, files, sources, checks, library);
    if (reactor === 'project') Object.assign(inputs, {'loop.o':loop, 'guest.o':guest});
    if (reactor) inputs['crt1_reactor.o'] = crt;
    else inputs['crt1.o'] = start;
    Object.assign(inputs, libs);
    progress('Linking');
    const flags = reactor ? ['--no-entry', '--export=_initialize'] : [];
    if (reactor === 'project') flags.push('--export=run');
    if (reactor === 'lisp') flags.push('--export=malloc', '--export=free', '--export=lisp_eval');
    const linked = llvm([...link, ...flags, ...Object.keys(inputs)],
      {...inputs, 'unsupported.txt':unsupported.join('\n')});
    const binary = linked['main.wasm'];
    return reactor === 'project' ? binary : executable(binary);
  };
}

// Standalone Emscripten passes 64-bit addresses and sizes, including the
// two fields of each iovec. These programs have no files or environment.
export function instantiate(module, env = {}, write, read) {
  let instance, code = 0, size = 0;
  const exit = {};
  const output = write ? null : new Uint8Array(1024 * 1024);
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
        const bytes = new Uint8Array(view.buffer, offset, length);
        if (write) write(bytes);
        else {
          if (length > output.length - size) throw Error('Output exceeded 1 MiB.');
          output.set(bytes, size);
        }
        size += length;
      }
      put(n, size - start);
      return 0;
    }
  };
  if (read) {
    // A short read into the first nonempty vector is sufficient. Leave the
    // synchronous EOF implementation in place for helpers and classic runs.
    wasi.fd_read = new WebAssembly.Suspending(async (fd, iov, count, n) => {
      if (fd !== 0) return 8;
      const view = memory();
      for (let i = 0, p = Number(iov); i < count; i++, p += 16) {
        const length = Number(view.getBigUint64(p + 8, true));
        if (!length) continue;
        const offset = Number(view.getBigUint64(p, true));
        put(n, await read(new Uint8Array(view.buffer, offset, length)));
        return 0;
      }
      put(n, 0);
      return 0;
    });
  }
  for (const name of unsupported) {
    env[name] = () => { throw Error('Unsupported in the playground: ' + name); };
  }
  // A program may call only the functions provided here. An ordinary
  // lookup would also find names that these objects inherit.
  const imports = {env, wasi_snapshot_preview1: wasi};
  for (const {module:from, name} of WebAssembly.Module.imports(module))
    if (!Object.hasOwn(imports, from) || !Object.hasOwn(imports[from], name))
      throw Error('Unavailable import: ' + from + '.' + name);
  instance = new WebAssembly.Instance(module, imports);
  const text = () => output ? new TextDecoder().decode(output.subarray(0, size)) : '';
  if (instance.exports._initialize) {
    instance.exports._initialize();
    return instance.exports;
  }
  if (read) {
    return WebAssembly.promising(instance.exports._start)().catch(e => {
      if (e !== exit) throw e;
    }).then(() => ({code, output:text()}));
  }
  try { instance.exports._start(); }
  catch (e) {
    if (e !== exit) throw Error(text() + String(e));
  }
  return {code, output:text()};
}
