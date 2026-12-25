// Optional integration check for the runtime-neutral CLI. No compiler required.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {fileURLToPath} from 'node:url';
import {chromium} from 'playwright';

const command = fileURLToPath(new URL('../../tools/app-package/home-screen/package.mjs', import.meta.url));
const tmp = mkdtempSync('/tmp/home-screen.');
const source = tmp + '/public';
const pack = target => execFileSync(process.execPath, [command, source, tmp + '/' + target], {stdio:'pipe'});
const types = {
  'index.html':'text/html', 'app.webmanifest':'application/manifest+json',
  'icon.png':'image/png', 'data/message.txt':'text/plain', 'worker.js':'text/javascript'
};
let version = 'first', fault, iconRequests = 0;
const server = createServer((request, response) => {
  if (request.url === '/outside') return response.writeHead(200, {'Content-Type':'text/html'}).end('<title>Outside</title>');
  const name = new URL(request.url, 'http://localhost/').pathname.slice('/apps/test/'.length) || 'index.html';
  if (!request.url.startsWith('/apps/test/') || !Object.hasOwn(types, name))
    return response.writeHead(404).end();
  if (name === 'data/message.txt' && fault === 'missing') return response.writeHead(404).end();
  if (name === 'icon.png') iconRequests++;
  response.writeHead(200, {'Content-Type':types[name], 'Cache-Control':'no-store'});
  if (name === 'data/message.txt' && fault === 'invalid') return response.end('wrong bytes');
  response.end(readFileSync(tmp + '/' + version + '/' + name));
});
let browser;
try {
  mkdirSync(source + '/data', {recursive:true});
  copyFileSync(new URL('../public/apple-touch-icon.png', import.meta.url), source + '/icon.png');
  writeFileSync(source + '/app.webmanifest', JSON.stringify({
    name:'Test', id:'/', scope:'/', start_url:'/', display:'browser',
    icons:[{src:'./icon.png', sizes:'180x180', type:'image/png'}]
  }));
  writeFileSync(source + '/index.html', '<!doctype html><title>Test</title><!-- home-screen --><output id="offline" data-transient hidden></output>');
  writeFileSync(source + '/data/message.txt', 'one');
  pack('first');
  const manifest = JSON.parse(readFileSync(tmp + '/first/app.webmanifest'));
  assert.equal(manifest.id, undefined);
  assert.equal(manifest.start_url, './');
  assert.equal(manifest.scope, './');
  assert.equal(manifest.display, 'standalone');
  writeFileSync(source + '/data/message.txt', 'two');
  assert.throws(() => pack('first'), /EEXIST/);
  writeFileSync(source + '/index.html', readFileSync(source + '/index.html', 'utf8') +
    '<button data-x2c-install hidden>Install</button>');
  pack('second');
  writeFileSync(source + '/worker.js', 'existing worker');
  assert.throws(() => pack('conflict'), /worker.js/);
  assert.ok(!existsSync(tmp + '/conflict'));

  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const origin = 'http://127.0.0.1:' + server.address().port;
  const url = origin + '/apps/test/';
  browser = await chromium.launch();
  const context = await browser.newContext({isMobile:true, hasTouch:true});
  const page = await context.newPage();
  await page.goto(url);
  await page.waitForFunction(() => navigator.serviceWorker.controller &&
    document.querySelector('#offline').textContent === 'Ready offline');
  await page.locator('#offline').waitFor({state:'hidden'});
  await page.evaluate(() => localStorage.setItem('example', 'saved'));
  const message = tab => tab.evaluate(async () => (await fetch('./data/message.txt?v=1')).text());
  assert.equal(await message(page), 'one');
  assert.equal(await page.locator('link[rel=apple-touch-icon]').getAttribute('href'), './icon.png');

  // A running multi-file app may still request old assets after an update.
  const initialRequests = iconRequests;
  version = 'second';
  for (fault of ['missing', 'invalid']) {
    const result = await page.evaluate(async () => {
      const registration = await navigator.serviceWorker.ready;
      const prior = registration.active;
      const finished = new Promise(resolve => {
        registration.addEventListener('updatefound', () => {
          const worker = registration.installing;
          worker.addEventListener('statechange', () => {
            if (worker.state !== 'installing') resolve(worker.state);
          });
        }, {once:true});
      });
      await registration.update();
      return [await finished, registration.active === prior, !!registration.waiting];
    });
    assert.deepEqual(result, ['redundant', true, false]);
    await context.setOffline(true);
    assert.equal(await message(page), 'one');
    await context.setOffline(false);
  }
  fault = undefined;
  await page.evaluate(async () => { await (await navigator.serviceWorker.ready).update(); });
  await page.locator('#offline').getByText(/Update ready/).waitFor();
  assert.equal(iconRequests, initialRequests, 'the unchanged icon should be reused from the old cache');
  assert.equal(await message(page), 'one');
  const next = await context.newPage();
  await next.goto(origin + '/outside');
  await page.close();
  await next.waitForFunction(async url => {
    const registration = await navigator.serviceWorker.getRegistration(url);
    return !registration.waiting && registration.active?.state === 'activated';
  }, url);
  await context.setOffline(true);
  assert.ok((await next.goto(url + '?launch')).fromServiceWorker());
  assert.equal(await message(next), 'two');
  assert.equal(await next.evaluate(() => localStorage.getItem('example')), 'saved');
  assert.equal(await next.evaluate(async () => {
    try { await fetch('./missing.txt'); return true; } catch { return false; }
  }), false);
  const help = next.locator('[data-x2c-install]');
  await help.click();
  await next.getByRole('heading', {name:/Home Screen/}).waitFor();
  await next.keyboard.press('Escape');
  assert.ok(await help.evaluate(b => document.activeElement === b));
  await next.addInitScript(() => Object.defineProperty(navigator, 'standalone', {value:true}));
  await next.reload();
  assert.ok(await help.isHidden());
  console.log('Scope, nested files, rejected updates, deferred activation and offline state passed.');
} finally {
  await browser?.close();
  server.close();
  rmSync(tmp, {recursive:true, force:true});
}
