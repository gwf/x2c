// Build ordinary .xi files with the exact Wasm image that will read them.
import {execFileSync} from 'node:child_process';
import {readFileSync, writeFileSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {gzipSync} from 'node:zlib';

const root = fileURLToPath(new URL('../../../', import.meta.url));

export async function packageInterfaces(site, ui = false) {
  const {loadCompiler} = await import(pathToFileURL(join(site, 'translate.mjs')));
  const bytes = readFileSync(join(site, 'compiler.wasm'));
  const files = {};

  async function collect(dir, inputs, host) {
    const open = await loadCompiler({bytes, ui, host}, console.error);
    const {m, options} = await open();
    const fs = m.FS;
    fs.writeFile('etc/init.xlisp', readFileSync(join(root, 'etc/init.xlisp')));
    for (const [path, text] of Object.entries(files)) fs.writeFile(path, text);
    const rc = m.callMain(['translate', '-q', '-j', '1', '--fatal-warnings',
      '--out-dir', '/out', ...options, ...inputs]);
    if (rc) throw Error('Cannot build interfaces for ' + dir);
    for (const name of fs.readdir('/out')) {
      if (name.endsWith('.xi')) files[dir + '/' + name] = fs.readFile('/out/' + name, {encoding:'utf8'});
    }
  }

  // The UI has additional include roots, so it needs its own runtime batch.
  const sources = (area, path = '.') => execFileSync('tools/sources.sh', ['--area', area, '--root', path],
    {cwd:root, encoding:'utf8'}).trim().split('\n');
  await collect('lib', sources('lib'));
  if (ui) await collect('packages/x2cui/builds', sources('src', 'packages/x2cui'),
    pathToFileURL(join(site, 'project.mjs')).href);
  const archive = gzipSync(JSON.stringify(files));
  writeFileSync(join(site, ui ? 'ui' : '', 'interfaces.gz'), archive);
  console.log('Packaged', Object.keys(files).length, 'interfaces in', archive.length, 'bytes');
}

if (process.argv[1] === fileURLToPath(import.meta.url))
  await packageInterfaces(resolve(process.argv[2]));
