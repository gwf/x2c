// The SDK packager uses the same compiler, virtual paths and include order.
export async function openCompiler({bytes, host, ui, helper, packaged}, print, saveHelper) {
  if (!bytes) {
    const file = await fetch(new URL('./compiler.wasm', import.meta.url));
    if (!file.ok) throw Error('Cannot load the x2c compiler.');
    bytes = new Uint8Array(await file.arrayBuffer());
  }
  const code = await WebAssembly.compile(bytes);
  const m = await Module({thisProgram:'/x2c', print, printErr:print,
    instantiateWasm:(imports, ready) => ready(new WebAssembly.Instance(code, imports))});
  const sdk = ui && await import('./ui/toolchain.mjs');
  const headers = sdk ? await sdk.headers(packaged) : null;
  if (host) {
    const {project} = await import(host);
    m.project = await project(m.FS, headers, helper, saveHelper);
  }
  m.ENV.X2C_HOME = '/x';
  // x2c reads its identity from the executable. Give MEMFS the existing bytes.
  m.FS.writeFile('/x2c', bytes, {canOwn:true});
  m.FS.chdir('/x');
  return {m, options:headers ? headers.mount(m.FS) : []};
}

// An unavailable archive leaves the sources in place for a cold walk.
// x2c checks each .xi against the compiler, sources and include roots.
async function mountInterfaces(fs, ui) {
  const path = ui ? './ui/interfaces.gz' : './interfaces.gz';
  let files;
  try {
    const response = await fetch(new URL(path, import.meta.url));
    if (!response.ok) return;
    files = await new Response(response.body.pipeThrough(new DecompressionStream('gzip'))).json();
  } catch { return; }
  if (ui) fs.mkdirTree('packages/x2cui/builds');
  for (const [name, text] of Object.entries(files)) fs.writeFile(name, text);
}

export async function translate(request, saveHelper) {
  const log = [];
  try {
    const {input, source, bytes, ui} = request;
    const {m, options} = await openCompiler(request, line => log.push(line), saveHelper);
    // The standalone HTML embeds the compiler and has no site assets.
    if (!bytes) await mountInterfaces(m.FS, ui);
    m.FS.mkdirTree(input.slice(0, input.lastIndexOf('/')));
    m.FS.writeFile(input, source);
    const rc = m.callMain(['translate', '-q', '-j', '1', '--out-dir', '/out', ...options, input]);
    if (rc) throw Error('Translation failed');
    const name = input.split('/').pop().slice(0, -2);
    const read = ext => m.FS.readFile('/out/' + name + ext, {encoding:'utf8'});
    return {name, c:read('.c'), h:read('.h'), stats:m.project?.stats, helper:m.project?.helper};
  } catch (e) {
    return {error:log.join('\n') || String(e)};
  }
}

if (typeof self !== 'undefined')
  self.onmessage = async ({data}) => postMessage(await translate(data));
