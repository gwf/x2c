// Package an already built public directory. Application-specific adapters
// can instead pass exactly the assets they want to ship to writeApp.
import {mkdirSync, readdirSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {bundle} from './bundle.mjs';

export async function writeApp(output, assets, manifest, {singleDocument = false} = {}) {
  const files = await prepare(assets, manifest, singleDocument);
  mkdirSync(output);
  let size = 0;
  for (const [name, bytes] of Object.entries(files)) {
    const path = join(output, name);
    mkdirSync(dirname(path), {recursive:true});
    writeFileSync(path, bytes, {flag:'wx'});
    size += bytes.length;
  }
  console.log(Object.keys(files).length, 'files,', size, 'bytes');
}

function prepare(assets, manifest, singleDocument) {
  const source = name => readFileSync(new URL(name, import.meta.url), 'utf8');
  return bundle(assets, manifest, {
    install:source('install.js'), worker:source('worker.js'), singleDocument
  });
}

export function readPublic(input) {
  const files = Object.create(null);
  function collect(folder) {
    for (const entry of readdirSync(join(input, folder), {withFileTypes:true})) {
      if (entry.name.startsWith('.')) continue;
      const name = folder + entry.name;
      if (entry.isDirectory()) collect(name + '/');
      else if (entry.isFile()) files[name] = readFileSync(join(input, name));
      else throw Error('Expected a regular public file: ' + name);
    }
  }
  collect('');
  return files;
}

export function pack(input, output) {
  return packFiles(readPublic(input), output);
}

export function packFiles(files, output) {
  if (!files['app.webmanifest']) throw Error('Missing app.webmanifest in the public directory.');
  const manifest = JSON.parse(files['app.webmanifest']);
  delete files['app.webmanifest'];
  return output ? writeApp(output, files, manifest) : prepare(files, manifest, false);
}

if (import.meta.main) {
  const [input, output, extra] = process.argv.slice(2);
  if (!output || extra) throw Error('Usage: node package.mjs PUBLIC_DIR NEW_DIR');
  await pack(input, output);
}
