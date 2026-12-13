// Node hosts the Wave 6 web compiler. Only the prebuilt SDK, including
// Emscripten's JS bindings for the original counter, comes from native tools.
import assert from 'node:assert/strict';
import {readFileSync as read, readdirSync, writeFileSync as write} from 'node:fs';
import {resolve} from 'node:path';
import {gunzipSync, gzipSync} from 'node:zlib';

const [site, out, prefix, lib] = process.argv.slice(2).map(p => resolve(p));
const ui = 'packages/x2cui';
const text = path => read(path, 'utf8');
function files(path, pattern) {
  return Object.fromEntries(readdirSync(path).filter(f => pattern.test(f))
    .map(f => [f, text(path + '/' + f)]));
}

// Extend the helper and app C headers without changing the playground.
const sysroot = JSON.parse(gunzipSync(read(site + '/sysroot.gz')));
const {includes} = sysroot;
includes.sys.cui = files(prefix + '/include/cui', /\.h$/);
Object.assign(includes.runtime, files(ui + '/src', /\.h$/), files(ui + '/builds', /\.h$/));
const fetchDefault = globalThis.fetch;
globalThis.fetch = (url, ...args) => String(url).endsWith('/sysroot.gz')
  ? Promise.resolve(new Response(gzipSync(JSON.stringify(sysroot))))
  : fetchDefault(url, ...args);

const html = text(site + '/index.html');
const bytes = Buffer.from(html.split('id="binary">')[1].split('</script>')[0], 'base64');
const loader = html.split('id="worker">')[1].split('onmessage = async')[0];
write(out + '/loader.mjs', loader);
const {default: Module} = await import(out + '/loader.mjs');
const wasm = URL.createObjectURL(new Blob([bytes], {type:'application/wasm'}));
const m = await Module({thisProgram:'/x2c', locateFile:() => wasm});
const {project} = await import(site + '/project.mjs');
m.project = await project();
m.ENV.X2C_HOME = '/x';
m.FS.writeFile('/x2c', bytes);
function stage(dir, entries) {
  m.FS.mkdirTree(dir);
  for (const [name, data] of Object.entries(entries)) m.FS.writeFile(dir + '/' + name, data);
}
stage('/include/cui', includes.sys.cui);
const units = files(ui + '/src', /\.[xh]$/);
if (!process.env.FULL_UI) {
  // Only expose the counter's interface. All implementations are in the SDK.
  for (const name of ['menu', 'view', 'view-generate']) delete units['x2cui-' + name + '.x'];
  units['x2cui-exit.x'] = units['x2cui-exit.x'].match(/macro Expression \$App\.open[^;]*;/)[0];
}
stage('/x/packages/x2cui/src', units);
const source = text(ui + '/examples/counter.x')
  .replace('A tiny counter', 'Edited in Wasm');
stage('/x/packages/x2cui/examples', {'counter.x':source});
m.FS.chdir('/x/packages/x2cui');
assert.equal(m.callMain(['translate', '-q', '-j', '1', '--out-dir', '/out',
  '--package-dir', '..', '--x-include-dir', 'src', '-I', '/include',
  '--x-include-dir', 'examples', 'examples/counter.x']), 0);
console.log('Project helper', m.project.stats);
const c = m.FS.readFile('/out/counter.c');
assert.ok(Buffer.from(c).includes('Edited in Wasm'));
write(out + '/counter.x', source);
write(out + '/counter.c', c);

// Use the package's Emscripten longjmp ABI instead of the standalone ABI.
const {runLLVM} = await import(site + '/clang/bundle.js');
const llvm = (args, tree) => runLLVM(args, tree, {synchronously:true, decodeASCII:false});
const object = llvm([
  'clang', '-cc1', '-triple', 'wasm64-unknown-emscripten', '-Os', '-emit-obj',
  '-target-feature', '+multivalue', '-target-feature', '+reference-types',
  '-mllvm', '-enable-emscripten-sjlj', '-fgnuc-version=4.2.1',
  '-iquote', 'runtime', '-isystem', 'builtin', '-isystem', 'sys',
  '-o', 'counter.o', '-x', 'c', 'counter.c'
], {...includes, 'counter.c':c})['counter.o'];

const base = new WebAssembly.Module(read(out + '/base.wasm'));
const imports = WebAssembly.Module.imports(base);
const exports = WebAssembly.Module.exports(base);
const libraries = ['SDL2', 'GL-webgl2-getprocaddr', 'al', 'html5', 'stubs-debug',
  'c-debug', 'dlmalloc-debug', 'clang_rt.builtins', 'sockets'].map(s => 'lib' + s + '.a');
const tree = {
  'imports.txt':imports.map(i => i.name).join('\n'), 'counter.o':object,
  'libx2cui.a':read(ui + '/builds/web/libx2cui.a'),
  'libx2c.a':read('builds/wasm/libx2c.a'), 'libcui.a':read(prefix + '/lib/libcui.a')
};
for (const name of libraries) tree[name] = read(lib + '/' + name);
const linked = llvm([
  'wasm-ld', '-mwasm64', '-o', 'edited.wasm', '--allow-undefined-file=imports.txt',
  '--strip-debug', '--export-table', '-z', 'stack-size=8388608', '--max-memory=1073741824',
  '--initial-memory=67108864', '--no-entry', '--stack-first', '--table-base=1',
  '--extra-features=extended-const', '-mllvm', '-enable-emscripten-sjlj',
  ...exports.filter(e => e.kind === 'function' || /^__(start|stop)_/.test(e.name))
    .map(e => '--export=' + e.name),
  'counter.o', 'libx2cui.a', '--whole-archive', 'libx2c.a', '--no-whole-archive',
  'libcui.a', ...libraries
], tree)['edited.wasm'];
const edited = new WebAssembly.Module(linked);
const names = entries => entries.map(e => [e.module, e.name, e.kind].join('.')).sort();
assert.deepEqual(names(WebAssembly.Module.imports(edited)), names(imports));
assert.deepEqual(names(WebAssembly.Module.exports(edited)), names(exports));
console.log({object:object.length, linked:linked.length, imports:imports.length, exports:exports.length});
write(out + '/edited.wasm', linked);
