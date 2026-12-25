// Optional. On Node 24 use node --js-base-64 site/tests/ide-keyboard.mjs SDK_DIR.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {chromium} from 'playwright';
import {application} from '../../wasm/ui/export.mjs';
import {build, sdk} from '../../wasm/ui/test-app.mjs';

const app = await build('local/keyboard.x', `
import "x2cui" with App, Ui, TextField;

int main(void) {
  App app = auto App.open(title: "Keyboard", width: 390, height: 600);
  auto TextField first = TextField.new(256);
  auto TextField second = TextField.new(256);
  cui_key_combo combo = {0};
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    Ui ui = app.ui();
    const char *panel = "fields";
    ui.column (width: fill, pad: 8, gap: 8) {
      if (second.buffer[0]) {
        ui.shortcut_recorder("shortcut", combo);
        panel = combo.key ? "recorded" : "recorder";
      }
      else {
        ui.input("first", first, width: fill);
        if (ui.focused_id() == ui.last_id()) panel = "first";
        if (ui.input("second", second, width: fill) & CUI_CHANGED)
          ui.request_redraw();
        if (ui.focused_id() == ui.last_id()) panel = "second";
      }
    }
    app.set_title(String.format("%.0f %s|%s %s", ui.viewport_size().y,
                                first.buffer, second.buffer, panel));
  }
  return 0;
}
`);
const host = readFileSync(new URL(sdk('ui/host.mjs')), 'utf8');
const html = await (await application(app, host, 'Notices')).text();
const browser = await chromium.launch({executablePath:process.env.CHROMIUM_PATH,
  args:['--enable-unsafe-swiftshader']});
try {
  const page = await browser.newPage({isMobile:true, hasTouch:true, viewport:{width:390, height:644}});
  await page.context().grantPermissions(['clipboard-write'], {origin:'http://localhost'});
  await page.route('http://localhost/', route => route.fulfill({contentType:'text/html', body:html}));
  // A delayed focus can accept physical keystrokes without opening a mobile keyboard.
  await page.addInitScript(() => {
    let gesture;
    for (const type of ['pointerdown','pointerup','touchstart','touchend','click'])
      window.addEventListener(type, e => { gesture = e; }, true);
    window.focuses = [];
    document.addEventListener('focusin', e => {
      if (e.target.matches('textarea, input') || e.target.isContentEditable)
        window.focuses.push(gesture?.isTrusted && gesture.eventPhase !== Event.NONE);
    });
  });
  await page.goto('http://localhost/');
  const state = (text, height = 600) =>
    page.waitForFunction(s => document.title === s, height + ' ' + text);
  await state('| fields');
  const canvas = page.locator('canvas');
  const tap = y => canvas.tap({position:{x:45, y}});
  await tap(25);
  assert.deepEqual(await page.evaluate(() => window.focuses), [true]);
  await state('| first');
  assert(await page.evaluate(() => document.activeElement.matches(':read-write')));
  await page.keyboard.insertText('ab');
  await state('ab| first');
  await page.keyboard.press('Backspace');
  await state('a| first');
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Input.imeSetComposition', {text:'ni', selectionStart:2, selectionEnd:2});
  await cdp.send('Input.insertText', {text:'\u4f60'});
  await state('a\u4f60| first');
  await page.evaluate(() => navigator.clipboard.writeText('!'));
  await page.keyboard.press(process.platform === 'darwin' ? 'Meta+v' : 'Control+v');
  await state('a\u4f60!| first');

  // A keyboard can shrink the visual viewport without resizing the page.
  await page.evaluate(() => {
    Object.defineProperty(visualViewport, 'height', {value:360, configurable:true});
    visualViewport.dispatchEvent(new Event('resize'));
  });
  const {width, height} = await canvas.boundingBox();
  assert.equal(height, 360);
  // Fit-content exports scale both axes. Full-width exports resize the app.
  const scale = width / 390;
  await state('a\u4f60!| first', height / scale);

  // The first edit in the second field replaces the panel without tapping elsewhere.
  await tap(68 * scale);
  await page.keyboard.insertText('x');
  await state('a\u4f60!|x recorder');
  await page.waitForFunction(() => !document.activeElement.matches(':read-write'));
  assert.equal((await canvas.boundingBox()).height, 600);
  const before = await page.evaluate(() => window.focuses.length);
  await tap(25);
  await page.keyboard.press('k');
  await state('a\u4f60!|x recorded');
  assert.equal(await page.evaluate(() => window.focuses.length), before);
  console.log('PASS touch focus, backspace, IME, paste, keyboard resize, field switch and recorder');
} finally {
  await browser.close();
}
