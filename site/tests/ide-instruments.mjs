import assert from 'node:assert/strict';
import {guest} from './ide-guest.mjs';

const act = (page, label, action, value) => page.evaluate(({label,action,value}) => {
  const node = window.inspectUI().nodes.find(n => n.label === label);
  return window.interactUI({id:node.id,action,value}, () => true);
}, {label,action,value});

const knobs = `
import "x2cui" with App, Ui;
int main(void) {
  App app = auto App.open(title: "Synth", width: 360, height: 280);
  float cutoff = 1800, pitch = 220, fixed = 220;
  while (app.frame()) {
    Ui ui = app.ui();
    ui.row (width: fill, pad: 12) {
      ui.knob("Cutoff", cutoff, 100, 12000, label: "Cutoff", unit: "Hz", log_scale: true, reset: 1800, size: 46);
      ui.knob("Pitch", pitch, 80, 880, log_scale: true);
      if (ui.knob("Fixed", fixed, 80, 880, log_scale: true)) fixed = 220;
    }
  }
  return 0;
}`;
const canvas = `
import "x2cui" with App, Ui;
static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  ui.draw_rect(area, (cui_corners){0}, (cui_color){12, 27, 48, 255});
}
int main(void) {
  App app = auto App.open(title: "Plot", width: 360, height: 280);
  bool panel = false, clicked = false;
  while (app.frame()) {
    Ui ui = app.ui();
    if (!panel) {
      cui_canvas_result open = ui.canvas("Grid", fill, 120, paint, NULL, 0);
      if (open.clicked) {
        panel = true;
        ui.request_redraw();
      }
    } else {
      ui.scroll (id: "panel", width: fill, height: fill) {
        ui.column (width: fill, pad: 26) {
          cui_canvas_result r = ui.canvas("Spectrum", fill, 90, paint, NULL, 0);
          if (r.clicked && r.mouse.x == 62 && r.mouse.y == 72) clicked = true;
          ui.label(clicked ? "Selected" : "Ready");
        }
      }
    }
  }
  return 0;
}`;

await guest(knobs, async page => {
  await page.waitForFunction(() => window.inspectUI?.()?.nodes.some(n => n.label === 'Cutoff'));
  for (const [name,value] of [['Cutoff',320],['Cutoff',1800],['Pitch',440],['Pitch',220],['Fixed',440]]) {
    const result = await act(page,name,'set_value',value);
    assert(result.delivered && result.retained === (name !== 'Fixed'), JSON.stringify(result));
    assert.equal(result.observed.value, name === 'Fixed' ? 220 : value);
  }
}, {width:360,height:280});
await guest(canvas, async page => {
  await page.waitForFunction(() => window.inspectUI?.()?.nodes.some(n => n.label === 'Grid' && n.width > 0));
  // The embedded host reserves a footer by scaling the canvas in CSS.
  // Compare pixels at one CSS pixel per point before opening the panel.
  await page.addStyleTag({content:'canvas {height:280px !important}'});
  await page.waitForTimeout(350);
  const open = await act(page,'Grid','click_at',[62,72]);
  assert(open.delivered,JSON.stringify(open));
  await page.waitForFunction(() => window.inspectUI().nodes.some(n => n.label === 'Spectrum'));
  // Let the app go idle. Do not change focus or force another frame.
  await page.waitForTimeout(350);
  const plot = await page.evaluate(() => window.inspectUI().nodes.find(n => n.label === 'Spectrum'));
  const painted = await page.evaluate(async png => {
    const image = await createImageBitmap(new Blob([Uint8Array.fromBase64(png)], {type:'image/png'}));
    const ctx = new OffscreenCanvas(image.width,image.height).getContext('2d');
    ctx.drawImage(image,0,0);
    const {data} = ctx.getImageData(0,0,image.width,image.height);
    const xs = new Set(), ys = new Set();
    for (let i=0; i<data.length; i+=4) {
      if (data[i]!==12 || data[i+1]!==27 || data[i+2]!==48) continue;
      xs.add((i/4)%image.width);
      ys.add(Math.floor(i/4/image.width));
    }
    return [xs.size,ys.size];
  }, (await page.screenshot()).toString('base64'));
  assert.deepEqual(painted,[plot.width,plot.height]);
  assert.equal(plot.height,90);
  assert.equal(plot.width,308);
  assert.deepEqual(plot.actions,['click_at']);
  const selected = await act(page,'Spectrum','click_at',[62,72]);
  assert(selected.delivered,JSON.stringify(selected));
  assert(await page.evaluate(() => window.inspectUI().nodes.some(n => n.label === 'Selected')));
}, {width:360,height:280});
console.log('PASS logarithmic knobs, rejected edit and first visible canvas');
