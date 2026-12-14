// Package the browser build made from the MDEdit offline experiment.
import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {offlineWorker} from '../ui/export.mjs';

const [site, output] = process.argv.slice(2);
if (!output) throw Error('Use package.mjs PUBLIC_DIR NEW_DIRECTORY');
const source = name => readFileSync(new URL(name, import.meta.url));
const files = {
  'index.html':source('index.html'), 'app.js':source('app.js')
};
for (const name of ['app-icon.png','app-support.js','app-identity.js','md-host.js',
    'mdedit.js','mdedit.wasm','notices.txt','spelling-NOTICE.txt'])
  files[name] = readFileSync(join(site, name));
if (!files['app-identity.js'].includes('org.flake.mdedit.offline'))
  throw Error('Use the experimental build with separate note storage.');
const manifest = JSON.parse(readFileSync(join(site, 'app.webmanifest')));
delete manifest.id;
manifest.scope = manifest.start_url = './';
manifest.background_color = '#f6f7fa';
files['app.webmanifest'] = Buffer.from(JSON.stringify(manifest, null, 2) + '\n');
files['worker.js'] = await offlineWorker(files, source('../ui/worker.js'), {singleDocument:false});
mkdirSync(output);
for (const [name, bytes] of Object.entries(files)) writeFileSync(join(output, name), bytes);
console.log(Object.keys(files).length, 'files,', Object.values(files).reduce((n, v) => n + v.length, 0), 'bytes');
