// Optional. On Node 24 use node --js-base-64 site/tests/ide-export.mjs SDK_DIR.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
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
const html = await application(app, text('host.mjs'), text('notices.txt'));
const browser = await chromium.launch({executablePath:process.env.CHROMIUM_PATH,
  args:['--enable-unsafe-swiftshader']});
try {
  const page = await browser.newPage({isMobile:true, hasTouch:true, deviceScaleFactor:2,
    viewport:{width:1280, height:720}});
  await page.setContent(await html.text());
  const canvas = page.locator('canvas');
  async function check(width, height, x = 0, y = 0) {
    await page.waitForFunction(expected => document.title === expected, width + 'x' + height + ' 0,0');
    assert.deepEqual(await canvas.boundingBox(), {x, y, width, height});
    assert.deepEqual(await canvas.evaluate(c => [c.width, c.height]), [width * 2, height * 2]);
  }
  // The app fills the viewport except for the 44px notices row.
  await check(1280, 676);
  await page.setViewportSize({width:390, height:844});
  await check(390, 800);
  await page.setViewportSize({width:844, height:390});
  await check(844, 346);

  // Safe areas can change after rotation, without another window resize.
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Emulation.setSafeAreaInsetsOverride', {insets:{left:22, right:22, top:8, bottom:12}});
  await check(800, 326, 22, 8);
  await page.touchscreen.tap(622, 171);
  await page.waitForFunction(() => document.title === '800x326 600,163');
  await page.touchscreen.tap(422, 356);
  assert(await page.locator('details pre').isVisible());
  await page.mouse.move(422, 356);
  await page.mouse.wheel(0, 200);
  await page.waitForFunction(() => window.scrollY > 0);
  console.log('PASS standalone viewport, drawing buffer, touch and notices');
} finally {
  await browser.close();
}
