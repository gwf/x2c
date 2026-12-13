// The SDK packager runs this same translation under Node.
export async function translate({input, source, bytes, host, ui, helper, packaged}, saveHelper) {
  const log = [];
  try {
    if (!bytes) {
      const file = await fetch(new URL('./compiler.wasm', import.meta.url));
      if (!file.ok) throw Error('Cannot load the x2c compiler.');
      bytes = new Uint8Array(await file.arrayBuffer());
    }
    const print = line => log.push(line);
    const wasm = URL.createObjectURL(new Blob([bytes], {type:'application/wasm'}));
    const m = await Module({thisProgram:'/x2c', print, printErr:print, locateFile:() => wasm});
    const sdk = ui && await import('./ui/toolchain.mjs');
    const headers = sdk ? await sdk.headers(packaged) : null;
    if (host) {
      const {project} = await import(host);
      m.project = await project(m.FS, headers, helper, saveHelper);
    }
    m.ENV.X2C_HOME = '/x';
    m.FS.writeFile('/x2c', bytes);
    m.FS.chdir('/x');
    const options = headers ? headers.mount(m.FS) : [];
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
