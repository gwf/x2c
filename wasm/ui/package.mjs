// Extend a local --site directory or adapt an exported x2cui application.
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync} from 'node:fs';
import {resolve, dirname, join} from 'node:path';
import {gunzipSync, gzipSync} from 'node:zlib';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {deviceFileImports} from '../../packages/x2cui/web/file-picker.mjs';
import {microphoneImports} from './microphone.mjs';
import {cameraImports} from './camera.mjs';
import {photoImports} from './photo.mjs';
import {sensorImports} from './sensors.mjs';
import {generateWebMCP} from '../../packages/x2cui/tools/gen-webmcp.mjs';
import {application} from './export.mjs';
import {writeManifest} from './manifest.mjs';
import {writeApp} from '../../tools/app-package/home-screen/package.mjs';
import {packageInterfaces} from '../compiler/interfaces.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '../..');
const pkg = join(root, 'packages/x2cui');
const [target, input, output] = process.argv.slice(2);
const lower = target === '--lower';
if (!target || (lower ? !input || !output : input))
  throw Error('Usage: node package.mjs SITE_DIR | --lower INPUT.html OUTPUT.html | --lower APP_DIR NEW_DIR');
const cc = process.env.WASM_CC || 'emcc';
const work = mkdtempSync('/tmp/x2cui-sdk.');
const read = path => readFileSync(path);
const config = key => execFileSync('em-config', [key], {encoding:'utf8'}).trim();
function files(path, pattern) {
  return Object.fromEntries(readdirSync(path).filter(f => pattern.test(f))
    .map(f => [f, read(join(path, f)).toString()]));
}

// Include the same Emscripten notices as tools/app-package/app-package.
function notices() {
  const sdk = config('EMSCRIPTEN_ROOT');
  const licenses = existsSync(join(sdk, 'LICENSE')) ? sdk : dirname(sdk);
  const entries = {
    'x2c/LICENSE':read(join(root, 'LICENSE')),
    'x2c/NOTICE':read(join(root, 'NOTICE')),
    ...files(join(root, 'LICENSES'), /\.txt$/),
    ...files(join(pkg, 'LICENSES'), /\.txt$/),
    'emscripten/LICENSE':read(join(licenses, 'LICENSE')),
    'emscripten/AUTHORS':read(join(licenses, 'AUTHORS'))
  };
  for (const name of ['compiler-rt/LICENSE.TXT', 'libc/musl/COPYRIGHT', 'llvm-libc/LICENSE.TXT'])
    entries[name] = read(join(sdk, 'system/lib', name));
  return Object.entries(entries).map(([name, text]) => name + '\n' + text).join('\n\n');
}

// The site also serves the C toolchain. An exported application does not.
function siteNotices() {
  const compiler = files(join(root, 'wasm/compiler/LICENSES'), /\.txt$/);
  return Object.entries(compiler).map(([name, text]) => name + '\n' + text).join('\n\n') +
    '\n\n' + notices();
}

// Use the packaged compiler and the browser's virtual paths. This also
// gives the helper the same compiler identity and dependency manifest.
async function buildHelper(site, pack) {
  const {translate} = await import(pathToFileURL(join(site, 'translate.mjs')));
  const input = 'packages/x2cui/examples/counter.x';
  const fetch = globalThis.fetch;
  globalThis.fetch = (url, ...args) => url.protocol === 'file:'
    ? Promise.resolve(new Response(read(url))) : fetch(url, ...args);
  try {
    await packageInterfaces(site, true);
    let helper;
    const result = await translate({
      input, source:read(join(root, input)).toString(), ui:true,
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

// Keep SDL 2.32.10's em_asm offsets. Route opt-in requests through the
// host, stop detached tracks and discard grants for closed devices.
function captureBindings(source) {
  const grant = 'var have_microphone = function(stream) {';
  const request = 'if ((navigator.mediaDevices !== undefined) && (navigator.mediaDevices.getUserMedia !== undefined))';
  const detach = 'SDL2.capture.stream.removeTrack(tracks[i]);';
  for (const hook of [grant, request, detach])
    if (source.split(hook).length !== 2) throw Error('Check the SDL microphone callbacks in the new host');
  return source.replace(grant, `var capture = SDL2.capture;
    ${grant}
      if (SDL2.capture !== capture) {
        for (const track of stream.getTracks()) track.stop();
        return;
      }`)
    .replace(request, `if (Module['x2cMic']) {
      Module['x2cMic'].open(capture, $0, have_microphone);
    } else ${request}`)
    .replace(detach, 'tracks[i].stop(); ' + detach);
}

function bindings(web = false) {
  // Keep the package's own build flags and archive order. Use the stock
  // counter executable to generate the SDL, WebGL and JSPI bindings.
  execFileSync('tools/wasm-cc', ['-O0', '-g2', '@builds/web/counter.rsp', '-o', join(work, 'host.mjs'),
    // Counter has no text field, calendar or AppMenu. Keep their browser
    // bindings, including the link in the menu's About dialog.
    '-sEXPORTED_FUNCTIONS=_main,_cui_cut_clipboard_text,_mktime,' +
      '_x2cui_menu_detach,_x2cui_menu_system_paste,_x2cui_menu_shortcut_label,_cui_app_open_url',
    // Emscripten includes the argument in its output. An absolute path
    // would leak the build directory and change the runtime ID.
    '--js-library', 'web/frame-wait.js', '--pre-js', '../../wasm/ui/invoke.js',
    ...(web ? ['-lidbfs.js', '-sEXPORTED_RUNTIME_METHODS=ENV,FS,IDBFS,callMain']
            : ['-sEXPORTED_RUNTIME_METHODS=ENV']),
    // Safari 27.3 on iPhone compiled the Memory64 program. Emscripten
    // 6.0.13 otherwise rejects every Safari version before startup.
    lower ? '-sMEMORY64=2' : '-sMIN_SAFARI_VERSION=270300',
    '-sALLOW_MEMORY_GROWTH=1', '-sEXIT_RUNTIME=1', '-sINITIAL_MEMORY=64MB', '-sMAXIMUM_MEMORY=1GB',
    '-sSTACK_SIZE=8MB', '-sMODULARIZE=1', '-sEXPORT_ES6=1', '-sENVIRONMENT=web',
    '-sJSPI', '-sASYNCIFY_IGNORE_INDIRECT=1', '-sMIN_WEBGL_VERSION=2', '-sMAX_WEBGL_VERSION=2',
    '-sGL_ENABLE_GET_PROC_ADDRESS=1'], {cwd:pkg, stdio:'inherit'});

  const host = [
    captureBindings(read(join(work, 'host.mjs')).toString()),
    read(join(pkg, 'web/file-picker.mjs')),
    read(join(here, 'microphone.mjs')),
    read(join(here, 'camera.mjs')),
    read(join(here, 'photo.mjs')),
    read(join(here, 'sensors.mjs')),
    read(join(here, 'display.mjs'))
  ].join('\n');
  const base = new WebAssembly.Module(read(join(work, 'host.wasm')));
  const imports = WebAssembly.Module.imports(base);
  const exports = WebAssembly.Module.exports(base);
  const stubs = {};
  for (const {module, name} of imports) (stubs[module] ??= {})[name] = () => {};
  const {exports:e} = new WebAssembly.Instance(base, stubs);
  const offset = Number(e.__start_em_asm.value);
  const asm = Buffer.from(e.memory.buffer, offset, Number(e.__stop_em_asm.value) - offset);
  return {host:web ? host + '\n' + read(join(here, 'web-runtime.mjs')) : host, offset, asm, imports, exports};
}

// Only change the final program. The 32-bit table and memory require
// matching Emscripten bindings for callbacks and memory growth.
async function lowerApplication() {
  const web = statSync(input).isDirectory();
  const source = read(web ? join(input, 'index.html') : input).toString();
  const data = source.match(/<script id="program" type="application\/gzip">([^<]+)<\/script>/);
  if (!data) throw Error('Expected an exported x2cui application');
  const wasm = gunzipSync(Buffer.from(data[1], 'base64'));
  const opt = join(config('BINARYEN_ROOT'), 'bin', 'wasm-opt');
  const binary = execFileSync(opt, ['-', '--memory64-lowering', '-o', '-'],
    {input:wasm, maxBuffer:Infinity});
  const {host, offset, asm} = bindings(web);
  const manifest = web && JSON.parse(read(join(input, 'app.webmanifest')));
  const html = await application({binary, offset, asm}, host, notices(), web && manifest.name);
  if (!web) return writeFileSync(output, await html.text(), {flag:'wx'});
  const files = {'index.html':Buffer.from(await html.arrayBuffer())};
  for (const src of ['icon-192.png', 'icon-512.png']) files[src] = read(join(input, src));
  await writeApp(output, files, manifest, {singleDocument:true});
}

function writeExamples(dir) {
  const root = join(pkg, 'examples/scenes');
  const source = name => read(join(root, name)).toString().replace(/^#pragma once\s*/, '');
  const common = source('scene.x');
  const families = {}, scenes = {};
  for (const file of readdirSync(root).sort()) {
    if (!file.endsWith('.x') || file === 'scene.x') continue;
    const family = file.slice(0, -2);
    const text = source(file);
    families[family] = text.replace('#include "scene.x"', () => common);
    const functions = new Map(Array.from(text.matchAll(
      /^static void (scene_\w+)\(Ui ui\) \{\n([\s\S]*?)^\}/gm),
      ([,name,body]) => [name, body.replace(/^  /gm, '').trim()]));
    for (const [,name,fn] of text.matchAll(/\{\s*"(\w+)",\s*(scene_\w+)\s*\}/g)) {
      if (!functions.has(fn) || scenes[name]) throw Error('Check the scene for ' + name);
      scenes[name] = {family, example:functions.get(fn)};
    }
  }
  writeFileSync(join(dir, 'examples.mjs'), read(join(here, 'examples.mjs')) +
    '\nObject.assign(families, ' + JSON.stringify(families) + ');\n' +
    'Object.assign(scenes, ' + JSON.stringify(scenes) + ');\n');
}

async function packageSDK(site) {
  const dir = join(site, 'ui');
  const pack = (name, data) => writeFileSync(join(dir, name), gzipSync(JSON.stringify(data)));
  const {host, offset, asm, imports, exports} = bindings();
  const prefix = execFileSync('python3', ['-B', 'packages/tools/deps.py', 'path',
    'packages/x2cui/dependency-wasm.json', 'prefix'], {
    cwd:root, env:{...process.env, CC:cc, AR:'emar'}, encoding:'utf8'
  }).trim();
  const lib = dirname(execFileSync(cc, ['-m64', '--print-file-name=libc.a'], {encoding:'utf8'}).trim());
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
  writeExamples(dir);
  const headers = {
    chrome:read(join(root, "examples/cbn/chrome.x")).toString(),
    units:files(join(pkg, 'src'), /\.[xh]$/),
    headers:files(join(pkg, 'builds'), /\.h$/),
    cui:files(join(prefix, 'include/cui'), /\.h$/)
  };
  const adapters = generateWebMCP(read(join(pkg, 'builds/x2cui.c')).toString(),
    headers.cui['cui.h'],
    headers.units['x2cui-generate.x']);
  headers.stamp = createHash('sha256').update(read(join(here, 'toolchain.mjs')))
    .update(JSON.stringify(adapters)).update(JSON.stringify(headers)).digest('hex');
  pack('headers.gz', headers);
  pack('libraries.gz', {
    imports:imports.map(i => i.name).concat(deviceFileImports, microphoneImports, cameraImports, photoImports, sensorImports),
    exports:exports.filter(e => e.kind === 'function' || /^__(start|stop)_/.test(e.name)).map(e => e.name),
    adapters, archives, libraries, offset, asm:asm.toString('base64')
  });
  writeFileSync(join(dir, 'host.mjs'), host);
  writeFileSync(join(dir, 'web-host.mjs'), bindings(true).host);
  writeFileSync(join(dir, 'notices.txt'), siteNotices());
  for (const name of ['camera.mjs', 'sensors.mjs', 'toolchain.mjs', 'inspect.mjs', 'export.mjs', 'web-app.mjs'])
    copyFileSync(join(here, name), join(dir, name));
  for (const name of ['bundle.mjs', 'install.js', 'worker.js'])
    copyFileSync(join(root, 'tools/app-package/home-screen', name), join(dir, name));
  // Only the editor needs the ZIP writer. Keep it out of exported apps.
  const archive = execFileSync('npm', ['pack', '--ignore-scripts', '--silent', 'https://registry.npmjs.org/fflate/-/fflate-0.8.2.tgz'],
    {cwd:work, encoding:'utf8'}).trim();
  execFileSync('tar', ['-xf', archive, 'package/LICENSE', 'package/esm/browser.js'], {cwd:work});
  const zip = join(work, 'package');
  writeFileSync(join(dir, 'zip.mjs'), '/*\n' + read(join(zip, 'LICENSE')) + '*/\n' +
    read(join(zip, 'esm/browser.js')));
  await buildHelper(site, pack);
  writeManifest(site, {asm:asm.toString('base64'), offset});
}

try {
  execFileSync('make', ['wasm-runtime'], {cwd:root, stdio:'inherit'});
  execFileSync('make', ['builds/web/counter.rsp'], {cwd:pkg, stdio:'inherit'});
  if (lower) await lowerApplication();
  else await packageSDK(resolve(target));
} finally {
  rmSync(work, {recursive:true, force:true});
}
