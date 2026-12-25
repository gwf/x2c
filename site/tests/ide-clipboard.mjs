// Normal app, no AppMenu. Exercise the exported host in the player sandbox.
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {guest} from './ide-guest.mjs';
import {sdk} from '../../wasm/ui/test-app.mjs';

const source = `
import "x2cui" with App, Ui, TextField;

int main(void) {
  App app = auto App.open(title: "Copy", width: 360, height: 240);
  auto TextField field = TextField.of("Selected", 64);
  while (app.frame()) {
    Ui ui = app.ui();
    ui.column (width: fill, height: fill, pad: 8, gap: 8) {
      if (ui.button("Copy", width: 160)) ui.set_clipboard_text("Copied");
      ui.input("field", field, width: fill);
    }
  }
  return 0;
}`;

await guest(source, async page => {
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write'], {origin:'http://localhost'});
  for (const file of ['export.mjs', 'notices.txt', 'bindings.json'])
    await page.route('http://localhost/' + file, route => route.fulfill({
      path:fileURLToPath(sdk('ui/' + file)), contentType:file.endsWith('.mjs') ? 'text/javascript' : 'text/plain'
    }));
  await page.evaluate(async () => {
    const {application} = await import('./export.mjs');
    const binary = await (await fetch('app.wasm')).arrayBuffer();
    const bindings = await (await fetch('bindings.json')).json();
    window.html = await (await application({binary, offset:bindings.offset,
      asm:Uint8Array.fromBase64(bindings.asm)})).text();
  });
  for (const allow of ['clipboard-write *', "clipboard-write 'none'"]) {
    await page.evaluate(async allow => {
      await navigator.clipboard.writeText('sentinel');
      const frame = document.createElement('iframe');
      frame.sandbox = 'allow-scripts';
      frame.allow = allow;
      frame.width = 360;
      frame.height = 240;
      frame.srcdoc = window.html;
      document.body.replaceChildren(frame);
    }, allow);
    const frame = await (await page.locator('iframe').elementHandle()).contentFrame();
    await frame.waitForFunction(() => document.querySelector('#status')?.hidden ||
      document.querySelector('#status')?.role === 'alert');
    assert.equal(await frame.locator('#status').textContent(), '');
    const canvas = frame.locator('canvas');
    await canvas.click({position:{x:40, y:22}});
    if (allow.endsWith('*')) {
      await page.waitForFunction(async () => await navigator.clipboard.readText() === 'Copied');
      await canvas.click({position:{x:38, y:62}});
      const mod = process.platform === 'darwin' ? 'Meta' : 'Control';
      await page.keyboard.press(mod + '+a');
      await page.keyboard.press(mod + '+c');
      await page.waitForFunction(async () => await navigator.clipboard.readText() === 'Selected');
    } else {
      await frame.getByText('Copy failed.', {exact:false}).waitFor();
      assert.equal(await page.evaluate(() => navigator.clipboard.readText()), 'sentinel');
    }
  }
  console.log('PASS exported app, Copy button, keyboard and clipboard denial');
}, {inspect:false});
