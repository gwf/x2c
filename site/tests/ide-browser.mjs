// Optional end-to-end check of the x2cui canvas and real compiler workers.
import assert from "node:assert/strict";
import { chromium } from "playwright";

const browser = await chromium.launch();
try {
  const page = await browser.newPage({viewport:{width:1280, height:800}});
  const workers = [];
  page.on("worker", worker => workers.push(worker.url()));
  // Observe the existing protocol without adding a test API to the application.
  await page.addInitScript(() => {
    window.runs = [];
    window.builds = [];
    window.errors = [];
    window.reads = 0;
    window.Worker = class extends Worker {
      postMessage(data, ...args) {
        if (data.source !== undefined) builds.push(data.input);
        if (data.module) runs.push({text:""});
        super.postMessage(data, ...args);
      }
      constructor(...args) {
        super(...args);
        this.addEventListener("message", ({data}) => {
          if (data.input) reads++;
          if (data.error) errors.push(data.error);
          if (data.stdout) runs.at(-1).text += data.stdout;
          if (data.code !== undefined) runs.at(-1).exit = data.code;
        });
      }
    };
  });
  await page.goto(new URL("try/", process.argv[2]).href);
  await page.locator("#notice").waitFor({state:"hidden"});
  // Run is in the upper right. Wait for the first frame to lay out the controls.
  await page.waitForTimeout(500);
  assert.deepEqual(workers, []);
  const click = async (x, y) => {
    await page.mouse.click(x, y, {delay:100});
    await page.waitForTimeout(250);
  };
  const play = () => click(1235, 26);
  const edit = async source => {
    await click(415, 130);
    await page.keyboard.press("Control+a", {delay:100});
    await page.keyboard.type(source, {delay:50});
  };
  async function run(index, expected) {
    await play();
    await page.waitForFunction(i => runs[i]?.exit !== undefined, index);
    assert.deepEqual(await page.evaluate(i => runs[i], index), {text:expected, exit:0});
  }
  const graphics = await page.locator("#canvas").evaluate(c =>
    JSON.parse(c.dataset.programs).some(path => path.startsWith("examples/cbn/")));
  const foreach = graphics ? 170 : 136;
  if (graphics) {
    const app = page.locator('iframe[title="Program output"]');
    const canvas = page.frameLocator('iframe[title="Program output"]').locator("canvas");
    await play();
    await canvas.waitFor();
    assert.equal(await page.evaluate(() => builds.at(-1)), "examples/cbn/hp.x");
    const first = await app.elementHandle();
    const width = (await app.boundingBox()).width;
    await canvas.click({position:{x:24,y:22}, delay:100}); // Pause on both pointer layouts.
    const guest = page.frameLocator('iframe[title="Program output"]');
    const expand = guest.getByRole("button", {name:"Expand app"});
    const restore = guest.getByRole("button", {name:"Restore size"});
    await page.keyboard.press("F6");
    await expand.evaluate(button => {
      if (button !== document.activeElement) throw Error("F6 did not focus Expand");
    });
    await page.keyboard.press("Enter");
    await page.waitForFunction(w => document.querySelector("iframe").clientWidth > w, width + 100);
    await restore.waitFor();
    await canvas.click({position:{x:230, y:180}});
    await page.keyboard.press("Escape");
    await expand.waitFor();
    await page.waitForFunction(w => document.querySelector("iframe").clientWidth === w, Math.round(width));
    for (const [w, h] of [[390,844], [844,390], [960,720]]) {
      await page.setViewportSize({width:w, height:h});
      await page.waitForFunction(([w,h]) => {
        const r = document.querySelector("iframe").getBoundingClientRect();
        return r.width >= 319 && r.height >= 239 && r.right <= w && r.bottom <= h;
      }, [w,h]);
    }
    await page.setViewportSize({width:1280, height:800});
    await expand.click();
    await restore.click();
    await page.waitForFunction(w => document.querySelector("iframe").clientWidth === w, Math.round(width));
    assert.ok(await first.evaluate(frame => frame === document.querySelector("iframe")));
    await edit("int main(");
    await play();
    await page.waitForFunction(() => errors.length);
    assert.match(await page.evaluate(() => errors.pop()), /hp\.x:1:/);
    assert.ok(await first.evaluate(frame => frame.isConnected));
    await click(1050, 26); // Restore the original and reuse its executable.
    await play();
    await first.waitForElementState("hidden");
    await canvas.waitFor();
    assert.equal(await page.evaluate(() => builds.length), 2);
    await click(1145, 26); // Stop the running application.
    await app.waitFor({state:"detached"});
    // The app never calls App.frame(). Stop must still reach the IDE.
    await edit('import "x2cui" with App;\nint main(void) { App app = auto App.open(title: "Loop", width: 320, height: 200); for (;;) {} }');
    await play();
    await canvas.waitFor();
    await click(1145, 26);
    await app.waitFor({state:"detached"});
    await click(130, 168); // lorenz.x
    await play();
    await canvas.waitFor();
    assert.equal(await page.evaluate(() => builds.at(-1)), "examples/cbn/lorenz.x");
    await click(75, 99); // Fold Beauty of Nature before choosing console files.
    await click(130, foreach); // foreach.x
    await app.waitFor({state:"detached"});
    console.log("Graphical demos, expand, failed build, reuse, Stop and switch passed");
  }
  const original = "v = 1\nv = 2\nv = 3\n";
  await run(0, original);
  await run(1, original);
  assert.equal(await page.evaluate(() => builds.filter(file => file.endsWith("foreach.x")).length), 1);
  await edit("int main(void) { return 1 }");
  await play();
  await page.waitForFunction(() => errors.length);
  assert.match(await page.evaluate(() => errors[0]), /foreach\.x:1:/);
  await edit('int main(void) { puts("edited"); }');
  await run(2, "edited\n");
  await click(128, foreach + 72);
  await click(128, foreach);
  await run(3, "edited\n");
  await edit("int main(void) { for (;;) {} }");
  await play();
  await page.waitForFunction(() => runs.length === 5);
  await play();
  await click(1140, 26);
  await run(5, original);
  await click(128, foreach + 244); // Terminal/hello.x
  async function reading(n) {
    await page.waitForFunction(i => reads === i, n);
    await page.waitForTimeout(200);
  }
  await play();
  await reading(1);
  assert.match(await page.evaluate(() => runs[6].text), /Name\? $/);
  await click(960, 739);
  await page.keyboard.type("Ada", {delay:60});
  await page.keyboard.press("Enter", {delay:100});
  await reading(2);
  assert.match(await page.evaluate(() => runs[6].text), /Hello, Ada!\nName\? $/);
  await click(1195, 739); // Send an empty line.
  await page.waitForFunction(() => runs[6].exit === 0);
  assert.match(await page.evaluate(() => runs[6].text), /Goodbye\.\n$/);
  await play();
  await reading(3);
  await play(); // Stop while suspended in fd_read.
  await play();
  await reading(4);
  await click(1249, 739); // EOF
  await page.waitForFunction(() => runs[8].exit === 0);
  assert.equal(await page.evaluate(() => runs[7].exit), undefined);
  // Force a short read across a UTF-8 code point and check sticky EOF.
  await edit('#include <unistd.h>\nint main(void) { char c; while (read(0, &c, 1) == 1) putchar(c); return read(0, &c, 1); }');
  await play();
  await reading(5);
  await click(960, 739);
  await page.keyboard.type("caf", {delay:60});
  // The canvas listens for keypress. insertText only edits DOM fields.
  await page.locator("#canvas").dispatchEvent("keypress", {
    key:"\u00e9", charCode:233, which:233, bubbles:true
  });
  await click(1195, 739);
  await reading(6);
  await click(1249, 739);
  await page.waitForFunction(() => runs[9].exit !== undefined);
  assert.deepEqual(await page.evaluate(() => runs[9]), {text:"caf\u00e9\n", exit:0});
  console.log("Interactive stdin, empty line, Stop, rerun, short reads and EOF passed");
  await page.getByRole("link", {name:"Classic editor"}).click();
  await page.locator("#sample").waitFor();
  assert.ok(page.url().includes("/try/classic/"));
  console.log("IDE run, reuse, error recovery, edits, switch, Stop, restore and classic route passed");
} finally {
  await browser.close();
}
