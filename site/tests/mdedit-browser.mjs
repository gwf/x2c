// Optional check of an installed MDEdit build. Use only fresh browser data.
import assert from 'node:assert/strict';
import {mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {chromium} from 'playwright';

const url = new URL(process.argv[2]).href;
const profile = mkdtempSync('/tmp/mdedit-browser.');
const errors = [];
let context, page;
const tap = id => page.locator('#' + id).tap();
const files = async action => { await tap('files'); await tap(action); };
const waitForTitle = name => page.waitForFunction(value => document.title === value + ' - MDEdit', name);
const waitForDraft = () => page.waitForFunction(() => document.querySelector('#draft').textContent === 'Draft saved');

async function start(offline) {
  context = await chromium.launchPersistentContext(profile, {
    isMobile:true, hasTouch:true, viewport:{width:390,height:844}, deviceScaleFactor:2, offline
  });
  page = context.pages()[0];
  page.on('pageerror', e => errors.push(e.message));
  // Do not read the machine clipboard.
  await page.addInitScript(() => {
    Object.defineProperty(navigator, 'clipboard', {value:{
      readText:async () => ' pasted',
      writeText:async text => { window.copied = text; }
    }});
  });
  const response = await page.goto(url);
  assert.ok(response.ok());
  if (offline) assert.ok(response.fromServiceWorker());
  await page.waitForFunction(() => document.querySelector('#offline').textContent === 'Ready offline');
  assert.equal(await page.locator('#notice').isHidden(), true);
}

async function open(name, buffer) {
  if (buffer) {
    await tap('files');
    await page.locator('#picker').setInputFiles({name, mimeType:'text/markdown', buffer});
  } else {
    await files('new');
    await page.locator('#title').fill(name);
  }
  await page.locator('button[type=submit]').tap();
  await waitForTitle(name);
}

async function download(name) {
  await files('export');
  const [file] = await Promise.all([page.waitForEvent('download'), tap('download')]);
  assert.equal(file.suggestedFilename(), name);
  const result = readFileSync(await file.path(), 'utf8');
  await tap('done');
  assert.equal(page.url(), url);
  return result;
}

try {
  await start(false);
  await waitForTitle('Welcome.md');
  const client = await context.newCDPSession(page);
  assert.deepEqual((await client.send('Page.getInstallabilityErrors')).installabilityErrors, []);
  const original = Buffer.from('# Field notes\n\nA quiet morning.\n');
  await open('Field.md', original);
  assert.equal(await download('Field.md'), original.toString());
  // The canvas updates its selection during the next editor frame.
  await page.keyboard.press('ControlOrMeta+a', {delay:150});
  await page.evaluate(() => {
    const data = new DataTransfer();
    document.querySelector('canvas').dispatchEvent(new ClipboardEvent('copy',
      {clipboardData:data, bubbles:true, cancelable:true}));
    if (data.types.includes('text/plain')) window.copied = data.getData('text/plain');
  });
  await page.waitForFunction(expected => window.copied === expected, original.toString());
  await page.evaluate(() => {
    const data = new DataTransfer();
    data.setData('text/plain', 'Edited');
    document.querySelector('canvas').dispatchEvent(new ClipboardEvent('paste',
      {clipboardData:data, bubbles:true, cancelable:true}));
  });
  await waitForTitle('Field.md *');
  assert.equal((await download('Field.md')).trim(), 'Edited');
  await page.keyboard.press('ControlOrMeta+z');
  await waitForTitle('Field.md');
  assert.equal(await download('Field.md'), original.toString());
  await page.keyboard.press('ControlOrMeta+Shift+z');
  await waitForTitle('Field.md *');
  assert.equal((await download('Field.md')).trim(), 'Edited');
  await open('Mobile.md');
  await tap('keyboard');
  await page.keyboard.insertText('Caf\u00e9!');
  await page.keyboard.press('Backspace');
  await page.keyboard.press('Enter');
  await page.keyboard.insertText('Two');
  await tap('paste');
  await waitForDraft();
  const draft = await download('Mobile.md');
  assert.equal(draft, 'Caf\u00e9\n\nTwo pasted\n');
  const names = await page.evaluate(async () => (await indexedDB.databases()).map(db => db.name));
  assert.ok(names.includes('MDEdit.offline.sessions.v1'));
  assert.ok(names.includes('MDEdit.offline.documents.v1'));
  assert.ok(names.every(name => name.startsWith('MDEdit.offline.') || name === 'org.flake.mdedit.offline'));
  await context.close();

  await start(true);
  await waitForTitle('Mobile.md *');
  await waitForDraft();
  assert.equal(await download('Mobile.md'), draft);
  await files('save');
  await waitForTitle('Mobile.md');
  await page.waitForFunction(() => document.querySelector('#draft').textContent === 'On device');
  await page.reload();
  await waitForTitle('Mobile.md');
  assert.equal(await download('Mobile.md'), draft);
  await tap('files');
  await page.locator('#picker').setInputFiles({name:'Bad.md', mimeType:'text/markdown', buffer:Buffer.of(255)});
  await page.locator('#alert').getByText(/UTF-8/).waitFor();
  await tap('done');
  assert.equal(await download('Mobile.md'), draft);
  assert.deepEqual(errors, []);
  console.log('Installability, import, selection, simulated copy/paste, undo/redo, new note, keyboard, draft restart offline, save, export and invalid input passed.');
} finally {
  await context?.close();
  rmSync(profile, {recursive:true, force:true});
}
