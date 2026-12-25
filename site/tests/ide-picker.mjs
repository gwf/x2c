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
  const canvas = page.locator('canvas');
  async function press(label, action) {
    const button = await page.waitForFunction(label => window.inspectApp?.().items.find(
      n => n.label === label && !n.disabled && n.width > 0 && n.height > 0), label);
    const {x, y, width, height} = await button.jsonValue();
    await canvas[action]({position:{x:x + width / 2, y:y + height / 2}});
  }
  async function choose(label, files, action = 'click') {
    const [picker] = await Promise.all([
      page.waitForEvent('filechooser'),
      press(label, action)
    ]);
    assert.equal(await dialog.isVisible(), false);
    assert.equal(await picker.element().inputValue(), '');
    await page.waitForFunction(() => window.inspectUI().nodes.some(
      n => n.label === 'Choose files' && n.disabled));
    if (files) await picker.setFiles(files);
    else await picker.element().dispatchEvent('cancel');
  }
  async function check(label, counts) {
    await page.waitForFunction(label => {
      const {nodes} = window.inspectUI();
      return nodes.some(n => n.label === 'Choose files' && !n.disabled) &&
        nodes.some(n => n.label === label);
    }, label);
    const values = await page.evaluate(() => window.inspectUI().nodes.find(
      n => n.role === 'bar_chart').data.series[0].values);
    assert.deepEqual(values, counts);
  }
  const file = (bytes, i) => ({
    name:'sample' + i, mimeType:'text/plain', buffer:Buffer.alloc(bytes)
  });
  const files = [999, 1000, 100000, 1000000].map(file);
  for (const action of ['click', 'tap']) {
    await choose('Choose files', files, action);
    await check('4 files', [1, 1, 1, 1]);
  }
  await choose('Choose folder', null);
  await check('Selection cancelled.', [1, 1, 1, 1]);

  // Model a frame that starts after the gesture expired.
  await page.evaluate(() => {
    Object.defineProperty(navigator, 'userActivation', {value:{isActive:false}, configurable:true});
  });
  await press('Choose folder', 'tap');
  await dialog.waitFor();
  await page.evaluate(() => delete navigator.userActivation);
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
    await choose('Choose folder', folder, 'tap');
    await check('2 files', [1, 1, 0, 0]);
  } finally {
    rmSync(folder, {recursive:true, force:true});
  }
}, {input:'local/file-sizes.x', width:540, height:532, hasTouch:true});
console.log('PASS direct click and tap, reselection, cancellation, retry, batches and nested folders');
