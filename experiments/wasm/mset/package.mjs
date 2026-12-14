// Package the release viewer separately from its landing page and downloads.
import {existsSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {offlineWorker} from '../ui/export.mjs';

const [viewer, notices, output] = process.argv.slice(2);
if (!output) throw Error('Usage: node package.mjs VIEWER_DIR NOTICES_FILE NEW_DIR');
if (existsSync(join(viewer, 'render.wasm')) || existsSync(join(viewer, 'footer-ui.wasm')))
  throw Error('Build a fresh viewer with -sSINGLE_FILE=1.');

// WebKit fetched imports and Wasm from the network inside dedicated
// workers even when the page was controlled. Give each worker one URL.
const {build} = createRequire(new URL('../../../site/package.json', import.meta.url))('rolldown');
const bundle = await build({
  input:fileURLToPath(new URL('renderer.mjs', import.meta.url)),
  resolve:{alias:{viewer:resolve(viewer)}}, platform:'browser', write:false,
  output:{format:'esm', codeSplitting:false, minify:true}
});
const source = name => readFileSync(new URL(name, import.meta.url));
const files = {
  'index.html':source('index.html'),
  'app.js':source('app.js'),
  'shared-worker.js':Buffer.from(bundle.output[0].code),
  'render.js':Buffer.from("export {default} from './shared-worker.js';\n"),
  'notices.txt':readFileSync(notices)
};
for (const file of ['still.html', 'shared.js', 'footer.js', 'share.js', 'project.js', 'footer-ui.js',
    'default-palette.json', 'app-support.js', 'app-identity.js', 'app-icon.png'])
  files[file] = readFileSync(join(viewer, file));

// The release manifest uses a root-relative identity on some browsers.
// Let the resolved start URL identify this installation on each host.
const manifest = JSON.parse(readFileSync(join(viewer, 'app.webmanifest')));
delete manifest.id;
manifest.scope = manifest.start_url = './';
manifest.theme_color = manifest.background_color = '#101112';
files['app.webmanifest'] = Buffer.from(JSON.stringify(manifest, null, 2) + '\n');
files['worker.js'] = await offlineWorker(files, source('../ui/worker.js'), {singleDocument:false});

mkdirSync(output);
for (const [path, data] of Object.entries(files)) writeFileSync(join(output, path), data);
console.log(Object.keys(files).length, 'files,', Object.values(files).reduce((n,f) => n+f.length, 0), 'bytes');
