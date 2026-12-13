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

  return async function open(helper, needTools) {
    const m = await Module({thisProgram:'/x2c', print, printErr:print,
      instantiateWasm:(imports, ready) => ready(new WebAssembly.Instance(code, imports))});
    if (host) {
      const {project} = await import(host);
      m.project = await project(m.FS, headers, helper, saveHelper, needTools);
    }
    m.ENV.X2C_HOME = '/x';
    // x2c reads its identity from the executable. Give MEMFS the existing bytes.
    m.FS.writeFile('/x2c', bytes, {canOwn:true});
    m.FS.chdir('/x');
    const options = headers ? headers.mount(m.FS) : [];
    if (files) {
      if (ui) m.FS.mkdirTree('packages/x2cui/builds');
      for (const [name, text] of Object.entries(files)) m.FS.writeFile(name, text);
    }
    return {m, options};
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

function run({m, options}, {input, source}) {
  m.FS.mkdirTree(input.slice(0, input.lastIndexOf('/')));
  m.FS.writeFile(input, source);
  const rc = m.callMain(['translate', '-q', '-j', '1', '--out-dir', '/out', ...options, input]);
  if (rc) throw Error('Translation failed');
  const name = input.split('/').pop().slice(0, -2);
  const read = ext => m.FS.readFile('/out/' + name + ext, {encoding:'utf8'});
  return {name, c:read('.c'), h:read('.h'), stats:m.project?.stats, helper:m.project?.helper};
}

export async function translate(request, saveHelper) {
  const log = [];
  try {
    const open = await loadCompiler(request, line => log.push(line), saveHelper);
    if (request.host && (request.packaged || request.helper)) {
      // A helper call is synchronous. Only a miss before the first call can
      // restart with fresh state and LLVM ready, exactly as Run All does.
      const needTools = {};
      try { return run(await open(request.helper, needTools), request); }
      catch (e) {
        if (e !== needTools) throw e;
        log.length = 0;
      }
    }
    return run(await open(), request);
  } catch (e) {
    return {error:log.join('\n') || String(e)};
  }
}

if (typeof self !== 'undefined')
  self.onmessage = async ({data}) => postMessage(await translate(data));
