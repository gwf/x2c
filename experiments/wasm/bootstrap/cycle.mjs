import Module from './compiler.mjs';
import {runLLVM} from '../try/clang/bundle.js';

const begin = performance.now();
const log = message => postMessage({line:((performance.now()-begin)/1000).toFixed(1) + ' s  ' + message});
const bytes = new TextEncoder();
const same = (a, b) => a.length === b.length && a.every((v, i) => v === b[i]);

async function archive(path) {
  const r = await fetch(path);
  if (!r.ok) throw Error('Cannot load ' + path);
  return new Response(r.body.pipeThrough(new DecompressionStream('gzip'))).json();
}

async function translate(binary, {sources, links, batches, reference}) {
  const url = URL.createObjectURL(new Blob([binary], {type:'application/wasm'}));
  const generated = {};
  for (const [area, inputs] of Object.entries(batches)) {
    const m = await Module({thisProgram:'/x2c', locateFile:() => url, printErr:log});
    const {FS, ENV} = m;
    ENV.X2C_HOME = '/x';
    ENV.X2C_CC = 'false';
    FS.writeFile('/x2c', binary);
    FS.mkdirTree('/x/builds/1');
    FS.chdir('/x');
    for (const [name, source] of Object.entries(sources)) {
      FS.mkdirTree(name.slice(0, name.lastIndexOf('/')));
      FS.writeFile(name, source);
    }
    for (const [name, target] of Object.entries(links)) {
      FS.mkdirTree(name.slice(0, name.lastIndexOf('/')));
      if (target.includes('builds/0/')) FS.writeFile(name, reference[target.split('builds/0/')[1]]);
      else FS.symlink(target, name);
    }
    FS.chdir('builds/1');
    const rc = m.callMain(['translate', '-q', '-j', '1', '--fatal-warnings', '--out-dir', area, ...inputs]);
    if (rc) throw Error('Translation failed for ' + area);
    for (const file of FS.readdir(area)) {
      if (!/\.[ch]$/.test(file)) continue;
      const name = area + '/' + file;
      const data = FS.readFile(name);
      if (!same(data, bytes.encode(reference[name]))) throw Error('Bootstrap mismatch at ' + name);
      generated[name] = data;
    }
    for (const file of inputs) {
      const stem = area + '/' + file.split('/').pop().slice(0,-2);
      for (const ext of ['.c', '.h']) if (!generated[stem + ext]) throw Error('Missing ' + stem + ext);
    }
    log(area + ' matched for ' + inputs.length + ' units.');
  }
  URL.revokeObjectURL(url);
  // Make normally supplies the forwarding headers and four native files.
  for (const [name, value] of Object.entries(reference)) {
    if (name.split('/').length === 3 || /^lib\/(group-match.h|minicoro.h|task-native.c|digest-native.c)$/.test(name))
      generated[name] = value;
    if (!generated[name]) throw Error('Missing compiler input ' + name);
  }
  return generated;
}

async function compile(files, system, archives, abi) {
  // Remapping directories lets Clang resolve ../ inside generated headers.
  const tree = {sys:system.sys, builtin:system.builtin, lib:{}, src:{}};
  tree['vfs.json'] = JSON.stringify({version:0, roots:['lib','src'].map(name =>
    ({type:'directory-remap', name:'/x/'+name, 'external-contents':'/'+name}))});
  for (const [name, data] of Object.entries(files)) {
    if (!name.endsWith('.h')) continue;
    const parts = name.split('/');
    const leaf = parts.pop();
    let dir = tree;
    for (const part of parts) dir = dir[part] ??= {};
    dir[leaf] = data;
  }
  const options = {synchronously:true, decodeASCII:false, stderr:chunk => {
    if (chunk) log(new TextDecoder().decode(chunk));
  }};
  const objects = {};
  const units = Object.keys(files).filter(name => name.endsWith('.c')).sort();
  for (const [index, path] of units.entries()) {
    const name = path.split('/').pop();
    // End the JS job between invocations so the browser can release
    // Clang's previous instance and its linear memory.
    await new Promise(resolve => setTimeout(resolve, 0));
    if (name === 'linked-meta.c') log('Compiling ' + path + '.');
    // Clang patches a seekable object many times. The virtual filesystem
    // copies the whole file per write. Stream the final bytes instead.
    const chunks = [];
    runLLVM([
      'clang', '-cc1', '-triple', 'wasm64-unknown-emscripten', '-Os', '-emit-obj',
      '-target-feature', '+exception-handling', '-target-feature', '+multivalue',
      '-target-feature', '+reference-types', '-exception-model=wasm',
      '-mllvm', '-wasm-enable-sjlj', '-mllvm', '-wasm-use-legacy-eh=0',
      '-fgnuc-version=4.2.1', '-iquote', '/x/lib', '-iquote', '/x/src',
      '-isystem', 'builtin', '-isystem', 'sys', '-ivfsoverlay', 'vfs.json',
      '-o', '-', '-x', 'c', name
    ], {...tree, [name]:files[path]}, {...options, stdout:chunk => {
      if (chunk) chunks.push(chunk.slice());
    }});
    const object = new Uint8Array(chunks.reduce((size, chunk) => size + chunk.length, 0));
    let offset = 0;
    for (const chunk of chunks) {
      object.set(chunk, offset);
      offset += chunk.length;
    }
    objects[path.replace('/', '-') + '.o'] = object;
    if ((index + 1) % 25 === 0) log('Compiled ' + (index+1) + ' of ' + units.length + ' files.');
  }
  log('Linking ' + units.length + ' objects.');
  const imports = WebAssembly.Module.imports(abi).map(i => i.name);
  const exports = WebAssembly.Module.exports(abi).filter(e => e.kind === 'function');
  return runLLVM([
    'wasm-ld', '-mwasm64', '-o', 'compiler.wasm', '--allow-undefined-file=imports.txt',
    '--strip-debug', '--export-table', '-z', 'stack-size=16777216', '--max-memory=2147483648',
    '--initial-memory=134217728', '--no-entry', '--stack-first', '--table-base=1',
    '--extra-features=extended-const', '-mllvm', '-wasm-enable-sjlj',
    '-mllvm', '-wasm-use-legacy-eh=0', '-mllvm', '-exception-model=wasm',
    ...exports.map(e => '--export=' + e.name), ...Object.keys(objects), ...Object.keys(archives)
  ], {...objects, ...archives, 'imports.txt':imports.join('\n')}, options)['compiler.wasm'];
}

async function run() {
  const inputs = await archive('bootstrap.gz');
  const {includes} = await archive('../try/sysroot.gz');
  for (const [name, data] of Object.entries(inputs.archives))
    inputs.archives[name] = Uint8Array.fromBase64(data);
  await runLLVM(null, {}, {fetchProgress:()=>{}});
  let binary = new Uint8Array(await (await fetch('compiler.wasm')).arrayBuffer());
  const abi = new WebAssembly.Module(binary);
  for (const pass of [1,2]) {
    log('Generation ' + pass + '. Translating with Wasm x2c.');
    const generated = await translate(binary, inputs);
    const next = await compile(generated, includes, inputs.archives, abi);
    const hash = new Uint8Array(await crypto.subtle.digest('SHA-256', next));
    log(next.length + ' bytes. SHA-256 ' + hash.toHex());
    if (pass === 2 && !same(binary, next)) throw Error('The rebuilt compiler binaries differ.');
    binary = next;
  }
  postMessage({done:'Passed. Both translations matched and both new compilers are byte-identical.'});
}

run().catch(e => postMessage({done:'Failed. ' + (e.stack || e)}));
