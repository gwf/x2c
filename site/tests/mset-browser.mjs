// Optional test of a packaged MSet viewer. Use a fresh profile across two launches.
import assert from 'node:assert/strict';
import {mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {chromium} from 'playwright';

const base = new URL(process.argv[2]).href;
const profile = mkdtempSync('/tmp/mset-browser.');
let context;
const errors = [];

async function launch(offline) {
  context = await chromium.launchPersistentContext(profile, {
    viewport:{width:390, height:844}, deviceScaleFactor:2,
    isMobile:true, hasTouch:true, reducedMotion:'reduce', offline
  });
  const page = context.pages()[0];
  page.on('pageerror', error => errors.push(error.message));
  const response = await page.goto(base);
  assert.ok(response.ok());
  if (offline) assert.ok(response.fromServiceWorker());
  await page.waitForFunction(() => navigator.serviceWorker.controller?.state === 'activated');
  if (!offline) await page.waitForFunction(() => document.querySelector('#offline').dataset.state === 'ready');
  return page;
}

async function settled(page, after = 0) {
  const frame = await (await page.locator('#viewer').elementHandle()).contentFrame();
  await frame.waitForFunction(n => performance.getEntriesByName('shared-done').length > n,
    after, {timeout:60000});
  await page.waitForFunction(() => location.hash &&
    location.hash === document.querySelector('#viewer').contentWindow.location.hash &&
    location.hash === localStorage.getItem('mset:' + location.pathname));
  assert.equal(await frame.locator('#viewer-error').textContent(), '');
  assert.equal(await page.locator('#warning').textContent(), '');
  return new URL(page.url()).hash;
}

async function openMenu(page) {
  await page.touchscreen.tap(368, 22);
  const frame = page.frameLocator('#viewer');
  await frame.locator('#info[aria-expanded="true"]').waitFor({state:'attached'});
  await frame.locator('#info').evaluate(() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done))));
}

async function snapshot(page) {
  await openMenu(page);
  const [download] = await Promise.all([page.waitForEvent('download'), page.touchscreen.tap(151, 331)]);
  const bytes = readFileSync(await download.path());
  assert.equal(bytes.toString('ascii', 1, 4), 'PNG');
  assert.equal(bytes.readUInt32BE(16), 780);
  assert.equal(bytes.readUInt32BE(20), 1688);
  return bytes;
}

try {
  const first = await launch(false);
  const home = await settled(first);
  const client = await context.newCDPSession(first);
  assert.deepEqual((await client.send('Page.getInstallabilityErrors')).installabilityErrors, []);
  const touch = (type, xs, y) => client.send('Input.dispatchTouchEvent', {
    type, touchPoints:xs.map((x, id) => ({x,y,id}))
  });
  await touch('touchStart', [122,268], 320);
  await touch('touchMove', [94,300], 350);
  await touch('touchMove', [80,314], 362);
  await touch('touchEnd', []);
  const moved = await settled(first, 1);
  const [, y, zoom] = new URLSearchParams(moved.slice(1)).get('view').split(',').map(Number);
  assert.ok(y !== 0 && zoom > 1);
  const frame = first.frameLocator('#viewer');
  const count = await frame.locator('body').evaluate(() => performance.getEntriesByName('shared-done').length);
  // Reveal the bottom strip and tap the right arrow on the canvas.
  await first.touchscreen.tap(130, 835);
  await first.touchscreen.tap(52, 825);
  const saved = await settled(first, count);
  assert.notEqual(saved.split('&palette=')[1], home.split('&palette=')[1]);
  const png = await snapshot(first);
  await context.close();

  const restarted = await launch(true);
  assert.equal(await settled(restarted), saved);
  assert.ok(png.equals(await snapshot(restarted)), 'restored snapshot differs');
  const link = '#view=-0.7,0.1,4' + home.slice(home.indexOf('&palette='));
  await restarted.goto(base + '?full' + link);
  assert.equal(await settled(restarted), link);
  await openMenu(restarted);
  await restarted.touchscreen.tap(151, 400);
  await restarted.waitForFunction(hash => location.hash === hash, home);
  assert.equal(await settled(restarted), home);
  assert.deepEqual(errors, []);
  console.log('Installability, touch, palette, offline browser restart, PNG, shared view and reset passed.');
} finally {
  await context?.close();
  rmSync(profile, {recursive:true, force:true});
}
