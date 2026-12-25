// Optional. On Node 24 use node --js-base-64 site/tests/ide-export.mjs SDK_DIR.
import assert from 'node:assert/strict';
import {mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {chromium} from 'playwright';
import {application} from '../../wasm/ui/export.mjs';
import {build, sdk} from '../../wasm/ui/test-app.mjs';

const app = await build('local/viewport.x', `
import "x2cui" with App, Ui;
int main(void) {
  App app = auto App.open(title: "Viewport", width: 420, height: 740);
  cui_vec2 previous = {0};
  while (app.frame()) {
    Ui ui = app.ui();
    cui_vec2 size = ui.viewport_size();
    bool clicked = ui.mouse_clicked(left);
    if (clicked || size.x != previous.x || size.y != previous.y) {
      Pool.open();
      defer Pool.close();
      cui_vec2 tap = clicked ? ui.mouse_pos() : (cui_vec2){0};
      app.set_title(String.format("%.0fx%.0f %.0f,%.0f", size.x, size.y, tap.x, tap.y));
      previous = size;
    }
    ui.column (width: fill, height: fill) { ui.label("Viewport"); }
  }
  return 0;
}`);
const text = name => readFileSync(new URL(sdk('ui/' + name)), 'utf8');
const html = await (await application(app, text('host.mjs'), text('notices.txt'))).text();
const browser = await chromium.launch({executablePath:process.env.CHROMIUM_PATH,
  args:['--enable-unsafe-swiftshader']});
const directory = mkdtempSync(join(tmpdir(), 'x2c-ide-export-'));
try {
  const file = join(directory, 'viewport.html');
  writeFileSync(file, html);
  const page = await browser.newPage({isMobile:true, hasTouch:true, deviceScaleFactor:2,
    viewport:{width:1280, height:720}});
  await page.context().setOffline(true);
  const requests = [];
  page.on('request', request => requests.push(request.url()));
  await page.goto(pathToFileURL(file).href);
  const canvas = page.locator('canvas');
  async function check(width, height, x = 0, y = 0) {
    await page.waitForFunction(expected => document.title === expected, width + 'x' + height + ' 0,0');
    assert.deepEqual(await canvas.boundingBox(), {x, y, width, height});
    assert.deepEqual(await canvas.evaluate(c => [c.width, c.height]), [width * 2, height * 2]);
  }
  await check(1280, 720);
  await page.setViewportSize({width:390, height:844});
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Emulation.setSafeAreaInsetsOverride', {insets:{left:0, right:0, top:24, bottom:16}});
  await check(390, 804, 0, 24);

  const controls = page.getByRole('button', {name:'App controls'});
  const dialog = page.getByRole('dialog', {name:'App controls'});
  const notices = page.locator('details pre');
  await page.keyboard.press('Tab');
  assert(await controls.evaluate(button => button === document.activeElement));
  await canvas.focus();
  await page.keyboard.press('F6');
  assert(await controls.evaluate(button => button === document.activeElement));
  await page.keyboard.press('Enter');
  await dialog.waitFor();
  assert(await page.locator('#share-link').isHidden());
  assert(await page.locator('#copy-link').isHidden());
  await page.keyboard.press('Tab');
  await page.keyboard.press('Space');
  assert(await notices.isVisible());
  await page.keyboard.press('Space');
  await page.keyboard.press('Escape');
  await dialog.waitFor({state:'hidden'});
  assert(await controls.evaluate(button => button === document.activeElement));

  await page.setViewportSize({width:844, height:390});
  await check(844, 350, 0, 24);

  // Safe areas can change after rotation, without another window resize.
  await cdp.send('Emulation.setSafeAreaInsetsOverride', {insets:{left:22, right:22, top:8, bottom:12}});
  await check(800, 370, 22, 8);
  await page.touchscreen.tap(622, 171);
  await page.waitForFunction(() => document.title === '800x370 600,163');
  const {x, y, width, height} = await controls.boundingBox();
  assert(width >= 44 && height >= 44);
  assert(x >= 22 && y >= 8 && x + width <= 822 && y + height <= 378);
  await controls.tap();
  await page.locator('summary').tap();
  assert(await notices.isVisible());
  await dialog.hover();
  await page.mouse.wheel(0, 200);
  await page.waitForFunction(() => document.querySelector('dialog').scrollTop > 0);
  assert.deepEqual(requests, [pathToFileURL(file).href]);

  const hosted = await browser.newPage();
  const address = 'https://export.test/viewport.html?version=1#view';
  const hostedRequests = [];
  await hosted.route('**/*', route => {
    hostedRequests.push(route.request().url());
    return route.fulfill({contentType:'text/html', body:html});
  });
  await hosted.addInitScript(() => {
    window.linkActions = [];
    navigator.share = async data => window.linkActions.push(data);
    navigator.clipboard.writeText = async url => window.linkActions.push(url);
  });
  await hosted.goto(address);
  await hosted.getByRole('button', {name:'App controls'}).click();
  assert.deepEqual(await hosted.evaluate(() => window.linkActions), []);
  await hosted.getByRole('button', {name:'Share link'}).click();
  await hosted.getByRole('button', {name:'Copy link'}).click();
  assert.deepEqual(await hosted.evaluate(() => window.linkActions), [{url:address}, address]);
  assert.deepEqual(hostedRequests, [address.split('#')[0]]);
  console.log('PASS standalone safe area, drawing buffer, touch, keyboard, offline and HTTPS sharing');
} finally {
  await browser.close();
  rmSync(directory, {recursive:true, force:true});
}
