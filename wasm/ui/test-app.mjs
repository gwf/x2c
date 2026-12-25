// Exercise the packaged translator and linker directly from Node.
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';

export const sdk = name => pathToFileURL(join(process.argv[2], name)).href;
const fetch = globalThis.fetch;
globalThis.fetch = (url, ...args) => url.protocol === 'file:' ?
  Promise.resolve(new Response(readFileSync(url))) : fetch(url, ...args);

const {translate} = await import(sdk('translate.mjs'));
const {prepareUI} = await import(sdk('ui/toolchain.mjs'));
let compile;

export async function build(input, source, files, inspect = false) {
  compile ??= await prepareUI();
  const app = await translate({host:sdk('project.mjs'), input, source, files, ui:true, packaged:true});
  if (app.error) throw Error(input + ': ' + app.error);
  const main = app.name + '.c';
  return compile(app.files ?? {[main]:app.c, [app.name + '.h']:app.h},
    app.sources ?? [main], false, () => {}, true, inspect, app.checks);
}
