// Extend a local --site directory with the x2cui package and its web SDK.
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync} from 'node:fs';
import {resolve, dirname, join} from 'node:path';
import {gzipSync} from 'node:zlib';
import {fileURLToPath, pathToFileURL} from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '../../..');
const pkg = join(root, 'packages/x2cui');
const dir = resolve(process.argv[2], 'ui');
const cc = process.env.WASM_CC || 'emcc';
const work = mkdtempSync('/tmp/x2cui-sdk.');
const read = path => readFileSync(path);
const pack = (name, data) => writeFileSync(join(dir, name), gzipSync(JSON.stringify(data)));
function files(path, pattern) {
  return Object.fromEntries(readdirSync(path).filter(f => pattern.test(f))
    .map(f => [f, read(join(path, f)).toString()]));
}

// Use the packaged compiler and the browser's virtual paths. This also
// gives the helper the same compiler identity and dependency manifest.
async function buildHelper() {
  const site = dirname(dir);
  const {translate} = await import(pathToFileURL(join(site, 'translate.mjs')));
  const input = 'packages/x2cui/examples/counter.x';
  const fetch = globalThis.fetch;
  globalThis.fetch = (url, ...args) => url.protocol === 'file:'
    ? Promise.resolve(new Response(read(url))) : fetch(url, ...args);
  try {
    let helper;
    const result = await translate({
      input, source:read(join(root, input)).toString(), ui:true,
      bytes:read(join(site, 'compiler.wasm')),
      host:pathToFileURL(join(site, 'project.mjs')).href
    }, item => { helper = item; });
    if (result.error || !helper) throw Error(result.error || 'No x2cui project helper');
    const {dir, stamp, manifest, binary} = helper;
    pack('helper.gz', {dir, stamp,
      manifest:Buffer.from(manifest).toString('base64'),
      binary:Buffer.from(binary).toString('base64')});
    console.log('Packaged x2cui helper', result.stats);
  } finally {
    globalThis.fetch = fetch;
  }
}

try {
  // Keep the package's own build flags and archive order. Use the stock
  // counter executable to generate the SDL, WebGL and JSPI bindings.
  execFileSync('make', ['wasm-runtime'], {cwd:root, stdio:'inherit'});
  execFileSync('make', ['builds/web/counter.rsp'], {cwd:pkg, stdio:'inherit'});
  const prefix = execFileSync('python3', ['-B', 'packages/tools/deps.py', 'path',
    'packages/x2cui/dependency-wasm.json', 'prefix'], {
    cwd:root, env:{...process.env, CC:cc, AR:'emar'}, encoding:'utf8'
  }).trim();
  const lib = dirname(execFileSync(cc, ['-m64', '--print-file-name=libc.a'], {encoding:'utf8'}).trim());
  execFileSync('tools/wasm-cc', ['-O0', '-g2', '@builds/web/counter.rsp', '-o', join(work, 'host.mjs'),
    '-sALLOW_MEMORY_GROWTH=1', '-sEXIT_RUNTIME=1', '-sINITIAL_MEMORY=64MB', '-sMAXIMUM_MEMORY=1GB',
    '-sSTACK_SIZE=8MB', '-sMODULARIZE=1', '-sEXPORT_ES6=1', '-sENVIRONMENT=web',
    '-sJSPI', '-sASYNCIFY_IGNORE_INDIRECT=1', '-sMIN_WEBGL_VERSION=2', '-sMAX_WEBGL_VERSION=2',
    '-sGL_ENABLE_GET_PROC_ADDRESS=1'], {cwd:pkg, stdio:'inherit'});

  const base = new WebAssembly.Module(read(join(work, 'host.wasm')));
  const imports = WebAssembly.Module.imports(base);
  const exports = WebAssembly.Module.exports(base);
  const stubs = {};
  for (const {module, name} of imports) (stubs[module] ??= {})[name] = () => {};
  const {exports:e} = new WebAssembly.Instance(base, stubs);
  const offset = Number(e.__start_em_asm.value);
  const asm = Buffer.from(e.memory.buffer, offset, Number(e.__stop_em_asm.value) - offset);
  const libraries = ['SDL2', 'GL-webgl2-getprocaddr', 'al', 'html5', 'stubs-debug',
    'c-debug', 'dlmalloc-debug', 'clang_rt.builtins', 'sockets'].map(s => 'lib' + s + '.a');
  const paths = {
    'libx2cui.a':join(pkg, 'builds/web/libx2cui.a'),
    'libx2c.a':join(root, 'builds/wasm/libx2c.a'),
    'libcui.a':join(prefix, 'lib/libcui.a'),
    ...Object.fromEntries(libraries.map(name => [name, join(lib, name)]))
  };
  const archives = Object.fromEntries(Object.entries(paths).map(([name, path]) =>
    [name, read(path).toString('base64')]));

  mkdirSync(dir, {recursive:true});
  const headers = {
    units:files(join(pkg, 'src'), /\.[xh]$/),
    headers:files(join(pkg, 'builds'), /\.h$/),
    cui:files(join(prefix, 'include/cui'), /\.h$/)
  };
  headers.stamp = createHash('sha256').update(read(join(here, 'toolchain.mjs')))
    .update(JSON.stringify(headers)).digest('hex');
  pack('headers.gz', headers);
  pack('libraries.gz', {
    imports:imports.map(i => i.name),
    exports:exports.filter(e => e.kind === 'function' || /^__(start|stop)_/.test(e.name)).map(e => e.name),
    archives, libraries, offset, asm:asm.toString('base64')
  });
  copyFileSync(join(work, 'host.mjs'), join(dir, 'host.mjs'));
  for (const name of ['toolchain.mjs', 'display.mjs']) copyFileSync(join(here, name), join(dir, name));
  await buildHelper();
} finally {
  rmSync(work, {recursive:true, force:true});
}
