// Optional. Run with node site/tests/ide-touch.mjs <packaged SDK directory>.
import assert from 'node:assert/strict';
import {guest} from './ide-guest.mjs';

const source = `
import "x2cui" with App, Ui;
static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  ui.draw_rect(area, (cui_corners){0}, (cui_color){12, 27, 48, 255});
}
int main(void) {
  App app = auto App.open(title: "Touch", width: 400, height: 380);
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    Ui ui = app.ui();
    ui.scroll (id: "panel", width: fill, height: fill) {
      ui.canvas("pad", fill, 700, paint, NULL, 0);
    }
    ui.label(%"Touches $(ui.touch_count())");
    ui.label(ui.mouse_down(CUI_MOUSE_LEFT) ? "Pressed" : "Released");
    for (int i = 0; i < CUI_TOUCH_MAX; i++) {
      if (!ui.touch_down(i)) continue;
      cui_vec2 p = ui.touch_pos(i);
      int x = (int)(p.x + 0.5), y = (int)(p.y + 0.5);
      ui.label(%"Slot $i $x $y");
    }
  }
  return 0;
}`;

await guest(source, async page => {
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Emulation.setTouchEmulationEnabled', {enabled:true, maxTouchPoints:5});
  const fire = (type, ...touchPoints) =>
    cdp.send('Input.dispatchTouchEvent', {type, touchPoints});
  const check = (...labels) => page.waitForFunction(labels => {
    const nodes = window.inspectUI?.()?.nodes;
    return labels.every(label => nodes?.some(n => n.label === label));
  }, labels, {timeout:5000});
  await check('Touches 0', 'Released', 'pad');
  await page.evaluate(() => {
    document.body.style.height = '200vh';
    window.addEventListener('touchstart', e => window.prevented = e.defaultPrevented);
  });
  await page.mouse.move(75, 50);
  await page.mouse.down();
  await check('Touches 0', 'Pressed');
  await page.mouse.up();
  await check('Touches 0', 'Released');

  const a = {id:37,x:60,y:80}, b = {id:19,x:220,y:120};
  await fire('touchStart', a);
  await check('Touches 1', 'Slot 0 60 80', 'Pressed');
  await fire('touchStart', a, b);
  await check('Touches 2', 'Slot 0 60 80', 'Slot 1 220 120');
  await fire('touchMove', {...b,x:250}, {...a,x:100,y:40});
  await check('Touches 2', 'Slot 0 100 40', 'Slot 1 250 120');
  assert(await page.evaluate(() => window.prevented && scrollY === 0));
  await fire('touchEnd', a);
  await check('Touches 1', 'Slot 1 250 120', 'Released');
  await fire('touchEnd');
  await check('Touches 0');

  await page.setViewportSize({width:600, height:460});
  await page.waitForFunction(() => document.querySelector('canvas').width === 600);
  await fire('touchStart', {...a,x:550,y:370});
  await check('Touches 1', 'Slot 0 550 370');
  await fire('touchCancel');
  await check('Touches 0');

  await fire('touchStart', a, b);
  await check('Touches 2');
  await page.evaluate(() => {
    Object.defineProperty(document, 'hidden', {configurable:true,value:true});
    document.dispatchEvent(new Event('visibilitychange'));
    delete document.hidden;
    document.dispatchEvent(new Event('visibilitychange'));
  });
  // No touchend was delivered for the old contacts. A new touch must
  // still drive the primary pointer after the page returns.
  await check('Touches 0', 'Released');
  await fire('touchStart', {id:65,x:75,y:45});
  await check('Touches 1', 'Slot 0 75 45', 'Pressed');
  await fire('touchCancel');
  await check('Touches 0', 'Released');
}, {width:400, height:380});
console.log('PASS touch slots, primary pointer, resize and cancellation');
