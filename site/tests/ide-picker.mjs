// Optional. Run with node site/tests/ide-picker.mjs <packaged SDK directory>.
import assert from 'node:assert/strict';
import {
  mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync
} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {guest} from './ide-guest.mjs';

const example = new URL(
  '../../packages/x2cui/examples/file-sizes.x', import.meta.url);
await guest(readFileSync(example, 'utf8'), async page => {
  const dialog = page.getByRole('dialog', {name:'Device files'});
  async function open(label) {
    const button = await page.waitForFunction(label =>
      window.inspectUI?.()?.nodes.find(n =>
        n.role === 'button' && n.label === label && !n.disabled), label);
    const result = await button.evaluate(({id}) =>
      window.interactUI({id, action:'press'}, () => true));
    assert(result.delivered, result.error);
    await dialog.waitFor();
  }
  async function choose(label, files) {
    await open(label);
    const [picker] = await Promise.all([
      page.waitForEvent('filechooser'),
      dialog.getByRole('button', {name:/Choose/}).click()
    ]);
    await picker.setFiles(files);
  }
  async function check(label, counts) {
    await page.waitForFunction(label => window.inspectUI().nodes.some(
      n => n.label === label), label);
    const values = await page.evaluate(() => window.inspectUI().nodes.find(
      n => n.role === 'bar_chart').data.series[0].values);
    assert.deepEqual(values, counts);
  }
  const file = (bytes, i) => ({
    name:'sample' + i, mimeType:'text/plain', buffer:Buffer.alloc(bytes)
  });
  await choose('Choose files', [999, 1000, 100000, 1000000].map(file));
  await check('4 files', [1, 1, 1, 1]);
  await open('Choose folder');
  await dialog.getByRole('button', {name:'Cancel'}).click();
  await check('Selection cancelled.', [1, 1, 1, 1]);

  // The browser returns at most 256 entries per batch.
  await choose('Choose files', Array.from({length:257}, (_, i) => file(1, i)));
  await check('257 files', [257, 0, 0, 0]);

  const folder = mkdtempSync(join(tmpdir(), 'x2c-picker-'));
  try {
    mkdirSync(join(folder, 'nested'));
    writeFileSync(join(folder, 'a'), 'a');
    writeFileSync(join(folder, 'nested', 'b'), Buffer.alloc(12345));
    await choose('Choose folder', folder);
    await check('2 files', [1, 1, 0, 0]);
  } finally {
    rmSync(folder, {recursive:true, force:true});
  }
}, {input:'local/file-sizes.x'});
console.log('PASS file sizes, cancellation, batches and nested folders');
