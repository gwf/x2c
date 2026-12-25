// Optional integration check. Run with node wasm/ui/check-sdk.mjs SDK_DIR.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, readdirSync} from 'node:fs';
import {join} from 'node:path';
import {gunzipSync} from 'node:zlib';
import {build, sdk} from './test-app.mjs';

const root = process.argv[2];
const read = name => readFileSync(join(root, name));
const manifest = JSON.parse(read('sdk.json'));
assert.equal(manifest.version, 1);
for (const {file, bytes, sha256} of Object.values(manifest.assets)) {
  const content = read(file);
  assert.equal(content.length, bytes, file);
  assert.equal(createHash('sha256').update(content).digest('base64'), sha256, file);
}
const {assets} = await import(sdk('assets.mjs'));
for (const [key, entry] of Object.entries(assets)) assert.deepEqual(entry, manifest.assets[key]);
assert.equal(assets['clang/llvm.core.wasm'].encoding, 'gzip');
const bindings = JSON.parse(read('ui/bindings.json'));
for (const host of ['ui/host.mjs', 'ui/web-host.mjs'])
  assert.doesNotMatch(read(host).toString(), /^\/\/ (?:end )?include: (?:\/|[A-Za-z]:[\\/]).*invoke\.js$/m);
const {imports} = JSON.parse(gunzipSync(read('ui/libraries.gz')));
const digest = path => createHash('sha256').update(read(path)).digest();
assert.equal(manifest.runtime, createHash('sha256').update(digest('ui/host.mjs'))
  .update(digest('ui/bindings.json')).digest('base64url'));
const {componentProgram, families, scenes} = await import(sdk('ui/examples.mjs'));
assert.throws(() => componentProgram('missing'), /Unknown x2cui scene/);
const representatives = new Map();
for (const [name, {family}] of Object.entries(scenes)) {
  const source = componentProgram(name);
  assert(Buffer.byteLength(source) <= 65535);
  assert(source.includes('"' + name + '"'));
  representatives.set(family, name);
}
assert.equal(representatives.size, Object.keys(families).length);
console.log(Object.keys(scenes).length, 'runnable scene entries');
async function check(input, source, files, inspect = false) {
  const out = await build(input, source, files, inspect);
  assert.equal(out.inspect, inspect);
  assert.equal(out.offset, bindings.offset);
  assert.equal(Buffer.from(out.asm).toString('base64'), bindings.asm);
  for (const {name} of WebAssembly.Module.imports(out.module))
    assert(imports.includes(name) || /^invoke_[vijfd][ijfd]*$/.test(name) ||
      name.startsWith('__ide_'), input + ': missing host import ' + name);
  console.log('Linked', input, out.binary.length, 'bytes');
}
const examples = new URL('../../packages/x2cui/examples/', import.meta.url);
const directory = new URL('planner/', examples);
const files = Object.fromEntries(readdirSync(directory).filter(n => n.endsWith('.x')).map(n =>
  ['local/planner/' + n, readFileSync(new URL(n, directory), 'utf8')]));
await check('local/planner/main.x', files['local/planner/main.x'], files, true);
await check('local/file-sizes.x', readFileSync(new URL('file-sizes.x', examples), 'utf8'));
// Opening, drawing and closing AppMenu need browser imports absent from Counter.
await check('local/field.x', readFileSync(new URL('../tests/browser-cut/field.x', examples), 'utf8'));
// Each family is one translation unit with one table of function pointers.
// Changing the selection only changes the name looked up in that table.
for (const [family, name] of representatives)
  await check('local/' + family + '.x', componentProgram(name));
