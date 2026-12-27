// Run with node wasm/editor/check-workspace.mjs /path/to/browser-sdk.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';

const sdk = name => pathToFileURL(join(process.argv[2], name)).href;
const {translate} = await import(sdk('translate.mjs'));
const {instantiate} = await import(sdk('engine.mjs'));
globalThis.fetch = async url => new Response(readFileSync(url));
globalThis.self = {};
await import(sdk('execute.mjs'));

const host = sdk('project.mjs');
const build = (input, files, ui = false) =>
  translate({input, source:files[input], files, host, ui, packaged:true});

async function compile(unit, ui = false) {
  assert.ifError(unit.error);
  const stages = [];
  let result;
  globalThis.postMessage = data => {
    if (data.stage) stages.push(data.stage);
    else result = structuredClone(data);
  };
  await self.onmessage({data:{...unit, ui, interactive:true, inspect:ui}});
  assert.ifError(result.error);
  assert.deepEqual(stages, result.reused ? [] : ['Compiling C', 'Linking']);
  assert(result.module instanceof WebAssembly.Module);
  return result;
}

const input = 'local/Sketch/main.x';
const files = {
  [input]:'#include "drawing/value.x"\nmodule { "offset.x" }\nint main(void) { printf("%d\\n", value()+offset()); return 0; }',
  'local/Sketch/offset.x':'module int offset(void) => 2;',
  'local/Sketch/drawing/value.x':'#include "lib/value.x"\nint value(void);\nint value(void) => color();',
  'local/lib/value.x':'int color(void);\nint color(void) => 40;',
  'local/lib/unused.x':'int unused(void) => 0;',
};
const unit = await build(input, files);
assert.ifError(unit.error);
assert.deepEqual(unit.sources, ['local/Sketch/main.c', 'local/Sketch/drawing/value.c', 'local/lib/value.c']);
assert.deepEqual(unit.checks, ['local/lib/unused.c']);
assert(unit.dependencies.includes('local/Sketch/offset.x'));
assert(!unit.dependencies.includes('local/lib/unused.x'));
assert.equal(unit.files[unit.sources[0]], unit.c);
assert.equal(instantiate((await compile(unit)).module).output, '42\n');
const edit = await build(input, {...files, [input]:files[input].replace('printf', ' printf')});
assert.deepEqual(edit.files, unit.files);
const hit = await compile(edit);
assert.equal(hit.reused, true);
assert.equal(instantiate(hit.module).output, '42\n');
assert(!(await compile({...edit, fresh:true})).reused);
const header = 'local/Sketch/main.h';
const changed = {...edit.files, [header]:edit.files[header] + '\n'};
assert(!(await compile({...edit, files:changed})).reused);
assert(!(await compile(edit)).reused); // The older match was evicted.
files['local/lib/value.x'] = 'int color(void);\nint color(void) => 50;';
assert.equal(instantiate((await compile(await build(input, files))).module).output, '52\n');
const broken = await build(input, {...files, 'local/lib/unused.x':'int unused( {'});
assert.match(broken.error, /local\/lib\/unused\.x/);
const invalid = await build(input, {...files, 'local/../lib/x2c.x':''});
assert.match(invalid.error, /Invalid workspace source/);
const single = await translate({input:'local/hello.x', source:'int main(void) { puts("hello"); return 0; }', host, packaged:true});
assert.equal(instantiate((await compile(single)).module).output, 'hello\n');
console.log('Workspace console checks passed');
const palette = `import "x2cui" with App, Ui;
#include "drawing/value.x"
int main(void) {
  App app = auto App.open(title: "Palette", width: 360, height: 240);
  while (app.frame()) {
    Ui ui = app.ui();
    ui.text(%"Color $(value())");
  }
  return 0;
}`;
// A separate runtime unit still emits C without replacing the UI helper.
const sibling = await build(input, {
  [input]:palette, 'local/Sketch/drawing/value.x':'int value(void) => 42;'
}, true);
assert.ifError(sibling.error);
assert.equal(sibling.stats.packaged, true);
assert.deepEqual(sibling.sources, ['local/Sketch/main.c', 'local/Sketch/drawing/value.c']);
const app = await build(input, {...files, [input]:palette}, true);
const graphical = await compile(app, true);
assert(WebAssembly.Module.exports(graphical.module).some(({name}) => name === 'ide_snapshot'));
const replay = await compile(app, true);
assert.equal(replay.reused, true);
assert.deepEqual(replay.binary, graphical.binary);
console.log('Workspace graphical link and inspection checks passed');
