const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { chromium } = require('playwright');

const directory = process.argv[2];
const fieldPage = `<!doctype html><canvas id="field" width="400" height="160" tabindex="0"></canvas>
<script type="module">
import start from '/field.js';
const canvas = document.querySelector('canvas');
window.cutEvents = [];
canvas.addEventListener('cut', event => cutEvents.push(event.isTrusted), true);
window.app = { canvas };
start(app);
</script>`;

function serve(request, response) {
  const url = new URL(request.url, 'http://localhost');
  if (url.pathname === '/') {
    response.setHeader('Content-Type', 'text/html');
    response.end(`<iframe width="440" height="210" src="/field${url.search}"></iframe>`);
  } else if (url.pathname === '/field') {
    if (url.searchParams.has('deny')) response.setHeader('Permissions-Policy', 'clipboard-write=()');
    response.setHeader('Content-Type', 'text/html');
    response.end(fieldPage);
  } else if (url.pathname === '/field.js' || url.pathname === '/field.wasm') {
    response.setHeader('Content-Type', url.pathname.endsWith('.js') ? 'text/javascript' : 'application/wasm');
    fs.createReadStream(path.join(directory, url.pathname.slice(1))).pipe(response);
  } else {
    response.writeHead(404).end();
  }
}

const fieldState = () => ({
  text: app.UTF8ToString(Number(app._cut_field())),
  selected: Boolean(app._cut_selected()),
  edits: app._cut_edits(),
});

async function render(frame) {
  const before = await frame.evaluate(() => app._cut_frames());
  await frame.waitForFunction(n => app._cut_frames() > n + 1, before);
}

async function check(browser, origin, method, denied) {
  const context = await browser.newContext({ permissions: ['clipboard-read', 'clipboard-write'] });
  try {
    const page = await context.newPage();
    await page.goto(origin + (denied ? '/?deny' : '/'));
    const frame = await (await page.locator('iframe').elementHandle()).contentFrame();
    await frame.waitForFunction(() => window.app?._cut_frames?.() > 2);
    await page.evaluate(() => navigator.clipboard.writeText('sentinel'));
    if (denied) {
      const refusal = await frame.evaluate(async () => {
        try { await navigator.clipboard.writeText('unexpected'); }
        catch (error) { return error.name; }
      });
      assert.equal(refusal, 'NotAllowedError');
    }

    await frame.locator('canvas').click({ position: { x: 40, y: 43 } });
    await render(frame);
    assert(await frame.evaluate(() => app._cut_select_all()));
    await frame.waitForFunction(() => app._cut_selected());
    const before = await frame.evaluate(fieldState);
    assert.equal(before.text, '[sample]');

    if (method === 'menu') {
      assert(await frame.evaluate(() => app._cut_from_menu()));
    } else {
      await page.keyboard.press((process.platform === 'darwin' ? 'Meta' : 'Control') + '+x');
      assert.deepEqual(await frame.evaluate(() => cutEvents), [true]);
    }
    await render(frame);
    const after = await frame.evaluate(fieldState);
    const clipboard = await page.evaluate(() => navigator.clipboard.readText());
    if (denied) {
      assert.deepEqual(after, before);
      assert.equal(clipboard, 'sentinel');
      await page.keyboard.press('Backspace');
      await render(frame);
      assert.equal((await frame.evaluate(fieldState)).text, '', 'The entire original range must remain selected');
    } else {
      assert.deepEqual(after, { text: '', selected: false, edits: before.edits + 1 });
      assert.equal(clipboard, before.text);
    }
    console.log(`${method} Cut, clipboard ${denied ? 'denied' : 'allowed'}: passed`);
  } finally {
    await context.close();
  }
}

async function main() {
  const server = http.createServer(serve);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  try {
    const browser = await chromium.launch(process.env.LAB_CHROMIUM
      ? { executablePath: process.env.LAB_CHROMIUM, args: ['--enable-unsafe-swiftshader'] }
      : { channel: 'chrome' });
    try {
      for (const method of ['keyboard', 'menu']) {
        for (const denied of [false, true]) {
          await check(browser, `http://127.0.0.1:${server.address().port}`, method, denied);
        }
      }
    } finally {
      await browser.close();
    }
  } finally {
    server.close();
  }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
