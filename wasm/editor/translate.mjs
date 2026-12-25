// The SDK packager uses the same compiler, virtual paths and include order.
export async function loadCompiler({bytes, host, ui, packaged}, print, saveHelper) {
  // The standalone HTML embeds the compiler and has no site interfaces.
  const pendingInterfaces = bytes ? null : interfaces(ui);
  if (!bytes) {
    const file = await fetch(new URL('./compiler.wasm', import.meta.url));
    if (!file.ok) throw Error('Cannot load the x2c compiler.');
    bytes = new Uint8Array(await file.arrayBuffer());
  }
  const code = await WebAssembly.compile(bytes);
  const sdk = ui && await import('./ui/toolchain.mjs');
  const headers = sdk ? await sdk.headers(packaged) : null;
  const files = await pendingInterfaces;

  async function create() {
    const m = await Module({thisProgram:'/x2c', print, printErr:print,
      instantiateWasm:(imports, ready) => ready(new WebAssembly.Instance(code, imports))});
    m.ENV.X2C_HOME = '/x';
    // x2c reads its identity from the executable. Give MEMFS the existing bytes.
    m.FS.writeFile('/x2c', bytes, {canOwn:true});
    m.FS.chdir('/x');
    const options = headers ? headers.mount(m.FS) : [];
    if (files) {
      if (ui) m.FS.mkdirTree('packages/x2cui/builds');
      const encoder = new TextEncoder();
      for (const [name, text] of Object.entries(files))
        m.FS.writeFile(name, encoder.encode(text), {canOwn:true});
    }
    return {m, options};
  }

  return async function open(helper, needTools, previous) {
    const unit = previous ?? await create();
    const {m} = unit;
    if (host) {
      const {project} = await import(host);
      m.project = await project(m.FS, headers, helper, saveHelper, needTools);
    }
    return unit;
  };
}

// An unavailable archive leaves the sources in place for a cold walk.
// x2c checks each .xi against the compiler, sources and include roots.
async function interfaces(ui) {
  const path = ui ? './ui/interfaces.gz' : './interfaces.gz';
  try {
    const response = await fetch(new URL(path, import.meta.url));
    if (!response.ok) return;
    return await new Response(response.body.pipeThrough(new DecompressionStream('gzip'))).json();
  } catch { return; }
}

// Separate the mutable workspace from the SDK, including /x/lib and
// /x/local/chrome.x. Preserve the paths the editor uses in diagnostics.
function mountWorkspace(fs, files) {
  for (const [path, text] of Object.entries(files)) {
    fs.mkdirTree('/workspace/' + path.slice(0, path.lastIndexOf('/')));
    fs.writeFile('/workspace/' + path, text);
  }
  // Keep the SDK include roots identical to those used when packaging
  // the interfaces. Quoted includes resolve beside the source first.
  const library = '/workspace/local/lib';
  if (fs.analyzePath(library).exists) {
    for (const path of Object.keys(files)) {
      const alias = '/workspace/' + path.slice(0, path.lastIndexOf('/')) + '/lib';
      if (!fs.analyzePath(alias).exists) fs.symlink(library, alias);
    }
  }
}

function run({m, options}, {input, source, files}) {
  if (files) {
    m.editor = true;
    mountWorkspace(m.FS, files);
    input = '/workspace/' + input;
  } else {
    m.FS.mkdirTree(input.slice(0, input.lastIndexOf('/')));
    m.FS.writeFile(input, source);
  }
  const output = files ? ['--no-phony-deps', '--source-map'] : ['--no-deps'];
  const dir = files ? '/out/' + input.slice('/workspace/'.length, input.lastIndexOf('/')) : '/out';
  const rc = m.callMain(['translate', ...output, '-q', '-j', '1', '--out-dir', dir, ...options, input]);
  if (rc) throw Error('Translation failed');
  const name = input.split('/').pop().slice(0, -2);
  const read = ext => {
    const path = dir + '/' + name + ext;
    const text = m.FS.readFile(path, {encoding:'utf8'});
    m.FS.unlink(path);
    return text;
  };
  const result = {name, c:read('.c'), h:read('.h'), stats:m.project?.stats, helper:m.project?.helper};
  if (files) {
    for (const ext of ['c', 'h'])
      result[ext] = result[ext].replace(/^#line (\d+) "\/(?:workspace|out)\/local\//gm, '#line $1 "local/');
    // src/deps.x writes a single Make rule, followed by optional search data.
    const rule = read('.d').split('\n', 1)[0];
    result.dependencies = (rule.match(/(?:\\.|[^\s])+/g) ?? [])
      .map(path => path.replace(/\\(.)|\$(\$)/g, '$1$2').replace(/^\/workspace\//, ''))
      .filter(path => Object.hasOwn(files, path));
  }
  return result;
}

// Module members are already present in their owner's C. Only ordinary
// includes emit header references. Resolve those references against the
// compiler's actual workspace dependencies, in quoted include order.
function includedUnits(input, unit) {
  const paths = new Set(unit.dependencies);
  const direct = new Set();
  const pattern = /^[ \t]*#include "([^"\n]+)\.h"/gm;
  for (const [, target] of (unit.c + '\n' + unit.h).matchAll(pattern)) {
    for (const base of [input, 'local/']) {
      const parts = base.split('/').slice(0, -1);
      for (const part of (target + '.x').split('/')) {
        if (part === '..') parts.pop();
        else if (part && part !== '.') parts.push(part);
      }
      const key = parts.join('/');
      if (!paths.has(key)) continue;
      direct.add(key);
      break;
    }
  }
  return direct;
}

async function workspace(request, open, log) {
  const {files, input, source} = request;
  if (!Object.hasOwn(files, input) || files[input] !== source)
    throw Error('The build entry does not match the workspace snapshot.');
  const library = path => path.startsWith('local/lib/');
  if (library(input)) throw Error('Select an app to run the workspace library.');
  for (const [path, text] of Object.entries(files)) {
    if (!path.startsWith('local/') || !path.endsWith('.x') || /[\\\x00-\x1f]/.test(path) ||
        path.split('/').some(name => !name || name === '.' || name === '..') ||
        typeof text !== 'string' || text.includes('\0'))
      throw Error('Invalid workspace source: ' + path);
  }

  // Each unit gets a fresh compiler filesystem and project helper. Reuse
  // the compiled translator and SDK archives, never another unit's globals.
  const outputs = {}, units = new Set([input]), dependencies = new Set();
  let entry;
  async function emit(path) {
    log.length = 0;
    const unit = await translateOne({...request, input:path}, open, log);
    if (library(path)) {
      const app = unit.dependencies.find(name => !library(name));
      if (app) throw Error(path + ' cannot depend on app source ' + app);
      if (/^int main\(/m.test(unit.c)) throw Error(path + ' cannot define main in the workspace library');
    }
    const stem = path.slice(0, -2);
    outputs[stem + '.c'] = unit.c;
    outputs[stem + '.h'] = unit.h;
    return unit;
  }
  for (const path of units) {
    const unit = await emit(path);
    entry ??= unit;
    for (const dep of unit.dependencies) dependencies.add(dep);
    for (const next of includedUnits(path, unit)) units.add(next);
  }
  // Check the rest of the shared library without linking unused objects.
  // An unreferenced module may own other library files. Defer standalone
  // failures until the compiler has established their membership.
  const checks = [], included = new Set(), prerequisites = new Set(), errors = new Map();
  const extra = Object.keys(files).filter(path => library(path) && !dependencies.has(path)).sort();
  for (const path of extra) {
    try {
      const unit = await emit(path);
      for (const dep of unit.dependencies) if (dep !== path) prerequisites.add(dep);
      for (const next of includedUnits(path, unit)) included.add(next);
    } catch (e) {
      errors.set(path, log.join('\n') || String(e));
    }
  }
  log.length = 0;
  for (const path of extra) {
    const stem = path.slice(0, -2);
    if (prerequisites.has(path) && !included.has(path)) {
      delete outputs[stem + '.c'];
      delete outputs[stem + '.h'];
      continue;
    }
    if (errors.has(path)) {
      log.push(errors.get(path));
      throw Error('Library translation failed');
    }
    checks.push(stem + '.c');
  }
  return {...entry, files:outputs, sources:[...units].map(path => path.slice(0, -2) + '.c'),
    checks, dependencies:[...dependencies]};
}

export async function translate(request, saveHelper, session) {
  const log = session?.log ?? [];
  log.length = 0;
  try {
    const open = session?.open ?? await loadCompiler(request, line => log.push(line), saveHelper);
    if (request.files) return await workspace(request, open, log);
    return await translateOne(request, open, log, session);
  } catch (e) {
    const message = log.join('\n') || String(e);
    return {error:request.files ? message.replaceAll('/workspace/local/', 'local/') : message};
  }
}

async function translateOne(request, open, log, session) {
  if (request.host && (request.packaged || request.helper)) {
    // A helper call is synchronous. Only a miss before the first call can
    // restart with fresh state and LLVM ready, exactly as Run All does.
    const needTools = {primed:session?.unit?.m.project.helper};
    try {
      const unit = await open(request.helper, needTools, session?.unit);
      if (session) {
        unit.m.editor = true;
        session.open = open;
        session.unit = unit;
      }
      return run(unit, request);
    }
    catch (e) {
      if (e !== needTools) throw e;
      log.length = 0;
    }
  }
  return run(await open(), request);
}

// Collect only the fixed SDK import. Never execute the user's edits here.
async function warm(request, session) {
  const open = await loadCompiler(request, line => session.log.push(line));
  session.open = open;
  // An immediate Run can use the loader directly without a second pass.
  if (!session.pending) return;
  const unit = await open(null, {warm:true});
  const {m, options} = unit;
  m.FS.writeFile('prime.x', 'import "x2cui";');
  const rc = m.callMain(['translate', '-q', '-j', '1', '--out-dir', '/out',
    '--dump-tokens', ...options, 'prime.x']);
  m.FS.unlink('prime.x');
  if (!rc) session.unit = unit;
}

if (typeof self !== 'undefined') {
  // Only the site has a fixed SDK and a single mutable input. Console
  // helpers can belong to that input. Restore them in a fresh filesystem.
  let session;
  self.onmessage = async ({data}) => {
    if (!data.files && data.packaged && data.host && !data.bytes && (data.ui || !data.helper)) {
      if (session?.input !== data.input || session.ui !== data.ui)
        session = {input:data.input, ui:data.ui, log:[], uses:0};
    } else session = null;
    if (data.warm && session) {
      // A failed speculative load leaves the normal request to retry.
      session.pending = warm(data, session).catch(() => {});
      return;
    }
    if (session?.pending) {
      const pending = session.pending;
      session.pending = null;
      await pending;
    }
    const result = await translate(data, undefined, session);
    // Removing a collection entry leaves its backing rows in the process
    // scope. Bound their lifetime while keeping the compiled Wasm module.
    if (result.error || (data.ui ? !result.stats?.reused : result.stats?.bytes)) session = null;
    else if (session && ++session.uses === 32) {
      session.unit = null;
      session.uses = 0;
    }
    postMessage({...result, reusable:!!session});
  };
}
