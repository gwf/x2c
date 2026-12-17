// Optional. Run from the repository root with x2c web on PATH.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {once} from 'node:events';
import {cpSync, mkdtempSync, readFileSync, writeFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {chromium} from 'playwright';

const work = mkdtempSync(join(tmpdir(), 'paired-'));
console.log('Test directory', work);
const example = 'tools/app-package/paired';
const demo = work + '/counter/demo';
cpSync(example + '/public', demo, {recursive:true});
cpSync(example + '/index.html', work + '/counter/index.html');
cpSync('site/public/apple-touch-icon.png', demo + '/icon.png');
function pack(source, name) {
  execFileSync('x2c', ['web', 'pack', source, work + '/' + name]);
}
pack(demo, 'first');
cpSync(demo, work + '/next', {recursive:true});
writeFileSync(work + '/next/index.html',
  readFileSync(demo + '/index.html', 'utf8').replace('>Count<', '>Total<'));
pack(work + '/next', 'second');

let version = 'first', corrupt = false, port = 0;
const server = createServer((req, res) => {
  const path = new URL(req.url, 'http://localhost').pathname;
  const file = path.replace(/\/$/, '/index.html');
  const type = {
    '/counter/index.html':'text/html', '/counter/demo/index.html':'text/html',
    '/counter-offline/index.html':'text/html', '/counter-offline/icon.png':'image/png',
    '/counter-offline/worker.js':'text/javascript',
    '/counter-offline/app.webmanifest':'application/manifest+json'
  }[file];
  if (!type) return res.writeHead(404).end();
  res.writeHead(200, {'Content-Type':type, 'Cache-Control':'no-store'});
  if (corrupt && file.endsWith('/icon.png')) return res.end('damaged');
  res.end(readFileSync(work + file.replace('/counter-offline/', '/' + version + '/')));
});
async function start() {
  server.listen(port, '127.0.0.1');
  await once(server, 'listening');
  port = server.address().port;
}
async function stop() {
  if (!server.listening) return;
  const closed = once(server, 'close');
  server.close();
  server.closeAllConnections();
  await closed;
}

let context;
async function open() {
  context = await chromium.launchPersistentContext(work + '/profile', {
    viewport:{width:390, height:844}, hasTouch:true, isMobile:true
  });
  context.setDefaultTimeout(8000);
  console.log('Chromium', context.browser().version());
  return context.pages()[0];
}
async function update(page) {
  return page.evaluate(async () => {
    const registration = await navigator.serviceWorker.ready;
    const result = new Promise(resolve => {
      registration.addEventListener('updatefound', () => {
        const worker = registration.installing;
        worker.addEventListener('statechange', () => {
          if (['installed', 'redundant'].includes(worker.state)) resolve(worker.state);
        });
      }, {once:true});
    });
    await registration.update();
    return Promise.race([result, new Promise(resolve => setTimeout(() => resolve('timeout'), 6000))]);
  });
}

try {
  await start();
  const origin = 'http://127.0.0.1:' + port;
  const guide = origin + '/counter/', app = origin + '/counter-offline/';
  const page = await open();
  await page.goto(guide);
  const frame = page.frameLocator('iframe');
  const count = frame.locator('#count');
  const focused = id => page.waitForFunction(id => document.activeElement.id === id, id);
  await frame.getByRole('button', {name:'Count'}).tap();
  await count.evaluate(el => { el.dataset.marker = 'still here'; });
  await page.keyboard.press('Shift+Tab');
  await focused('enter');
  await page.keyboard.press('Enter');
  await focused('exit');
  const box = await page.locator('iframe').boundingBox();
  const back = await page.locator('#exit').boundingBox();
  assert.equal(box.y, back.y + back.height);
  assert.equal(box.height + box.y, 844);
  assert.equal(box.width, 390);
  console.log('Expanded frame', box);
  await page.keyboard.press('Tab');
  await page.waitForFunction(() => document.querySelector('iframe').contentDocument.activeElement.tagName === 'BUTTON');
  await page.keyboard.press('Space');
  await page.goBack();
  await focused('enter');
  assert.equal(page.url(), guide);
  await page.keyboard.press('Space');
  await focused('exit');
  await page.keyboard.press('Enter');
  await focused('enter');
  assert.equal(await count.getAttribute('data-marker'), 'still here');
  assert.equal(await count.innerText(), '2');
  assert.equal(page.url(), guide);
  assert.equal(await page.evaluate(async () => (await navigator.serviceWorker.getRegistrations()).length), 0);
  console.log('Keyboard, Back, explicit return and live frame passed');

  const direct = await context.newPage();
  await direct.goto(guide + '?prior');
  await direct.goto(guide + '?direct#demo');
  await direct.waitForFunction(() => document.activeElement.id === 'exit');
  await direct.keyboard.press('Enter');
  await direct.waitForURL(guide + '?direct');
  assert.equal(await direct.evaluate(() => document.activeElement.id), 'enter');
  await direct.locator('#enter').tap();
  await direct.locator('#exit').tap();
  await direct.waitForURL(guide + '?direct');
  await direct.goBack();
  assert.equal(direct.url(), guide + '?prior');
  await direct.close();
  console.log('Direct entry and Back after normal return passed');

  for (const denied of ['read', 'write']) {
    const tab = await context.newPage();
    await tab.addInitScript(mode => {
      function deny() { throw new DOMException('Storage blocked', 'SecurityError'); }
      if (mode === 'read') Object.defineProperty(window, 'localStorage', {get:deny});
      else Storage.prototype.setItem = deny;
    }, denied);
    await tab.goto(guide);
    const embedded = tab.frameLocator('iframe');
    const button = embedded.getByRole('button', {name:'Count'});
    await button.click();
    await button.click();
    assert.equal(await embedded.locator('#count').innerText(), denied === 'read' ? '2' : '4');
    assert.match(await embedded.locator('#saving').innerText(), /only last/);
    const tree = await embedded.locator('body').ariaSnapshot();
    assert.match(tree, /status "Current count"/);
    assert.match(tree, /status: Changes only last/);
    console.log(denied, tree);
    await tab.close();
  }

  const session = await context.newCDPSession(page);
  // Mobile pinch zoom and enlarged text exercise different layout paths.
  await session.send('Emulation.setPageScaleFactor', {pageScaleFactor:2});
  assert.equal(await page.evaluate(() => visualViewport.scale), 2);
  await page.getByRole('button', {name:'Full screen'}).focus();
  await page.keyboard.press('Enter');
  await focused('exit');
  await page.keyboard.press('Enter');
  await focused('enter');
  await session.send('Emulation.setPageScaleFactor', {pageScaleFactor:1});
  await page.setViewportSize({width:320, height:640});
  for (const f of page.frames())
    await f.addStyleTag({content:'html { font-size: 200%; }'});
  await page.keyboard.press('Enter');
  await focused('exit');
  assert.equal(await page.getByRole('heading').count(), 0);
  assert.equal(await page.getByRole('button', {name:'Return to guide'}).count(), 1);
  assert.equal(await page.locator('iframe[title="Counter"]').count(), 1);
  for (const f of page.frames())
    assert.ok(await f.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  assert.ok(await frame.locator('button').evaluate(el => el.getBoundingClientRect().bottom <= innerHeight));
  console.log('2x mobile zoom, 320px reflow with 200% text', await page.locator('body').ariaSnapshot());
  const {nodes} = await session.send('Accessibility.getFullAXTree');
  const named = (role, name) => nodes.some(n => !n.ignored && n.role.value === role && n.name?.value === name);
  assert.ok(named('Iframe', 'Counter'));
  assert.ok(named('button', 'Return to guide'));
  console.log('Chromium accessibility tree exposes named iframe and return button');
  await page.keyboard.press('Enter');
  await focused('enter');
  await page.reload();
  const manifest = await session.send('Page.getAppManifest');
  assert.equal(manifest.url, app + 'app.webmanifest');
  for (const key of ['id','startUrl','scope']) assert.equal(manifest.manifest[key], app);
  assert.equal(JSON.parse(manifest.data).display, 'standalone');
  for (const rel of ['icon','apple-touch-icon'])
    assert.equal(await page.locator('link[rel=' + rel + ']').evaluate(el => el.href), app + 'icon.png');
  let client = await context.newPage();
  await client.goto(app);
  await client.waitForFunction(() => navigator.serviceWorker.controller &&
    document.querySelector('#offline').textContent === 'Ready offline');
  assert.equal(await client.locator('#count').innerText(), '0');
  await client.locator('button').tap();
  await client.goto(app + 'index.html');
  assert.equal(await client.locator('#count').innerText(), '1');
  assert.deepEqual(await client.evaluate(async () =>
    (await navigator.serviceWorker.getRegistrations()).map(r => r.scope)), [app]);
  await page.reload();
  assert.equal(page.frames().length, 2);
  for (const f of page.frames()) assert.equal(await f.evaluate(() => navigator.serviceWorker.controller), null);
  assert.equal(await count.innerText(), '2');
  for (const mode of ['standalone','display']) {
    const tab = await context.newPage();
    await tab.addInitScript(mode => {
      if (mode === 'standalone') Object.defineProperty(navigator, 'standalone', {value:true});
      else {
        const real = window.matchMedia.bind(window);
        window.matchMedia = q => q === '(display-mode: standalone)' ? {matches:true} : real(q);
      }
    }, mode);
    await tab.goto(guide, {waitUntil:'commit'});
    await tab.waitForURL(app);
    await tab.evaluate(url => {
      const nested = document.createElement('iframe');
      nested.src = url;
      document.body.append(nested);
    }, guide);
    await tab.frameLocator('iframe').locator('h1').waitFor();
    assert.equal(tab.frames()[1].url(), guide);
    await tab.close();
  }
  console.log('Identity, worker scope, storage aliases and simulated standalone passed');
  await context.close();
  await stop();
  client = await open();
  assert.ok((await client.goto(app)).fromServiceWorker());
  assert.equal(await client.locator('#count').innerText(), '1');
  await client.locator('button').tap();
  const prefix = 'x2c:' + encodeURIComponent(app) + ':';
  const unrelated = 'x2c:' + encodeURIComponent(guide) + ':keep';
  const initial = await client.evaluate(async name => {
    await (await caches.open(name)).put('/sentinel', new Response('keep'));
    return caches.keys();
  }, unrelated);
  const old = initial.find(name => name.startsWith(prefix));
  assert.ok(old);
  version = 'second';
  corrupt = true;
  await start();
  assert.equal(await update(client), 'redundant');
  await stop();
  assert.ok((await client.reload()).fromServiceWorker());
  assert.equal(await client.locator('button').innerText(), 'Count');
  assert.equal(await client.locator('#count').innerText(), '2');
  console.log('Offline restart and damaged update recovery passed');
  corrupt = false;
  await start();
  assert.equal(await update(client), 'installed');
  assert.ok(await client.evaluate(async () => !!(await navigator.serviceWorker.ready).waiting));
  await client.getByText('Update ready. Close all app windows and reopen.', {exact:true}).waitFor();
  assert.equal(await client.locator('button').innerText(), 'Count');
  assert.ok(await client.evaluate(name => caches.has(name), old));
  console.log('Update waiting, installer notice and old client passed');
  const observer = await context.newPage();
  await observer.goto(guide);
  await client.close();
  await observer.waitForFunction(async url => {
    const r = await navigator.serviceWorker.getRegistration(url);
    return r.active?.state === 'activated' && !r.waiting;
  }, app);
  await context.close();
  await stop();
  client = await open();
  assert.ok((await client.goto(app)).fromServiceWorker());
  assert.equal(await client.locator('button').innerText(), 'Total');
  assert.equal(await client.locator('#count').innerText(), '2');
  const keys = await client.evaluate(() => caches.keys());
  assert.ok(!keys.includes(old));
  assert.equal(keys.filter(name => name.startsWith(prefix)).length, 1);
  assert.equal(await client.evaluate(async key =>
    (await (await caches.open(key)).match('/sentinel')).text(), unrelated), 'keep');
  await assert.rejects(client.goto(guide + '?cold'), /ERR_CONNECTION_REFUSED/);
  console.log('Replacement offline, obsolete cache removed, unrelated data retained, cold guide unavailable', keys);
} finally {
  await context?.close();
  await stop();
}
