// Run with node site/tests/ide-planner.mjs <packaged SDK directory>.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {guest} from './ide-guest.mjs';

const folder = new URL('../../packages/x2cui/examples/planner/', import.meta.url);
const input = 'local/planner/main.x';
const files = Object.fromEntries(['main.x', 'model.x', 'view.x'].map(name =>
  ['local/planner/' + name, readFileSync(new URL(name, folder), 'utf8')]));

await guest(files[input], async page => {
  await page.waitForFunction(() => window.inspectUI?.()?.nodes.some(n => n.role === 'board'));
  const nodes = () => page.evaluate(() => window.inspectUI().nodes);
  const links = list => list.filter(n => n.role === 'board_link');
  const start = await nodes();
  const board = start.find(n => n.role === 'board');
  assert.equal(start.filter(n => n.role === 'board_item').length, 6);
  assert.equal(links(start).length, 5);
  const act = command => page.evaluate(request =>
    window.interactUI(request, () => true), command);
  const result = await act({id:board.id, action:'connect', value:[1, 3]});
  assert(result.delivered && result.retained, JSON.stringify(result));
  const after = await nodes();
  assert.equal(links(after).length, 6);
  assert(links(after).some(n => n.from === 1 && n.to === 3));
  assert(!after.some(n => n.label?.includes('Could not save')));
  const undo = after.find(n => n.label === 'Undo');
  assert((await act({id:undo.id, action:'press'})).delivered);
  assert.equal(links(await nodes()).length, 5);
}, {input, files, width:390, height:800});
console.log('PASS planner workspace, launch and retained board connection');
