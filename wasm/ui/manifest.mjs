// Describe only SDK files. A host may stage the SDK in its own output
// directory alongside other content.
import {createHash} from 'node:crypto';
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {gzipSync} from 'node:zlib';

const digest = data => createHash('sha256').update(data).digest();

export function writeManifest(site, bindings) {
  const path = name => join(site, name);
  const core = 'clang/llvm.core.wasm';
  if (existsSync(path(core)))
    writeFileSync(path(core + '.gz'), gzipSync(readFileSync(path(core))));
  const assets = {};
  function add(name, file = name) {
    const bytes = readFileSync(path(file));
    const entry = {file, bytes:bytes.length, sha256:digest(bytes).toString('base64')};
    if (file !== name) entry.encoding = 'gzip';
    assets[name] = entry;
  }

  add(core, core + '.gz');
  for (const name of ['compiler.wasm', 'interfaces.gz', 'sysroot.gz',
    'clang/llvm.core2.wasm', 'clang/llvm.core3.wasm', 'clang/llvm.core4.wasm',
    'clang/llvm-resources.tar', 'ui/headers.gz', 'ui/interfaces.gz', 'ui/helper.gz',
    'ui/libraries.gz']) add(name);
  const loader = readFileSync(new URL('../editor/assets.mjs', import.meta.url), 'utf8');
  writeFileSync(path('assets.mjs'), loader + '\nObject.assign(assets, ' + JSON.stringify(assets) + ');\n');

  // The player can package the exact host pair without unpacking 6 MB of
  // archives, or deriving its own definition of a compatible runtime.
  const data = JSON.stringify(bindings);
  writeFileSync(path('ui/bindings.json'), data);
  const runtime = createHash('sha256').update(digest(readFileSync(path('ui/host.mjs'))))
    .update(digest(data)).digest('base64url');
  for (const name of ['assets.mjs', 'translate.mjs', 'execute.mjs', 'project.mjs',
    'engine.mjs', 'clang/bundle.js', 'ui/host.mjs', 'ui/camera.mjs', 'ui/sensors.mjs', 'ui/bindings.json', 'ui/inspect.mjs',
    'ui/toolchain.mjs', 'ui/examples.mjs', 'ui/export.mjs', 'ui/web-app.mjs', 'ui/web-host.mjs',
    'ui/notices.txt', 'ui/bundle.mjs', 'ui/install.js', 'ui/worker.js', 'ui/zip.mjs'])
    add(name);
  const revision = digest(JSON.stringify(assets)).toString('hex');
  writeFileSync(path('sdk.json'), JSON.stringify({version:1, revision, runtime, assets}, null, 2) + '\n');
}
