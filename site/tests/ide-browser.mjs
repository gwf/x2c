// Optional end-to-end check of the x2cui canvas and real compiler workers.
import assert from "node:assert/strict";
import { chromium } from "playwright";

// Model a Home Screen launch where SDL misses CSS sizing during its 1px
// probe. It then sets a fixed 1280x800 inline size, even after rotation.
async function rotatedWorkspace(browser, url) {
  const phone = await browser.newPage({viewport:{width:669,height:800},
    isMobile:true, hasTouch:true, deviceScaleFactor:3});
  await phone.addInitScript(() => {
    if (window !== top) return;
    Object.defineProperty(navigator, "standalone", {value:true});
    const bounds = HTMLCanvasElement.prototype.getBoundingClientRect;
    HTMLCanvasElement.prototype.getBoundingClientRect = function() {
      if (this.id === "canvas" && this.width === 1 && this.height === 1)
        return new DOMRect(0, 0, 1, 1);
      return bounds.call(this);
    };
  });
  await phone.goto(url);
  await phone.locator("#notice").waitFor({state:"hidden"});
  const tap = async (x, y) => {
    await phone.touchscreen.tap(x, y);
    await phone.waitForTimeout(350);
  };
  const frame = phone.locator('iframe[title="Program output"]');
  async function fit(width, height) {
    await phone.setViewportSize({width,height});
    await phone.waitForFunction(([w,h]) => {
      const canvas = document.querySelector("#canvas");
      return canvas.clientWidth === w && canvas.clientHeight === h &&
        canvas.width === w * devicePixelRatio && canvas.height === h * devicePixelRatio;
    }, [width,height]);
    await phone.waitForTimeout(400);
  }
  await fit(669,800);
  await tap(630,18);
  await frame.waitFor();
  const first = await frame.elementHandle();
  for (const [w,h] of [[669,800],[867,669],[669,800]]) {
    await fit(w,h);
    const r = await frame.boundingBox();
    assert.ok(w === 669 ? r.x === 0 && r.y > 280 : r.x >= 400 && r.y === 36);
    assert.ok(Math.abs(r.x + r.width - w) < 1 && Math.abs(r.y + r.height - h) < 1);
    const opened = phone.waitForEvent("popup");
    await tap(w - 40,r.y - 18);
    const player = await opened;
    await player.waitForURL("**/app/?app=hp&build=*");
    assert.equal(await phone.locator("#host-app").isVisible(), false);
    assert.equal(await player.evaluate(() => window.opener), null);
    await player.close();
    await tap(20,18);
    await frame.waitFor({state:"hidden"});
    await tap(20,18);
    await frame.waitFor();
    assert.ok(await first.evaluate(f => f === document.querySelector("iframe")));
  }
  await tap(630,18);
  await frame.waitFor({state:"detached"});
  await fit(867,669);
  await tap(370,18);
  await frame.waitFor();
  await tap(370,18);
  await frame.waitFor({state:"detached"});
  await phone.close();
  console.log("Run, Install, sidebar, Stop and rotation passed after a missed canvas measurement");
}

const browser = await chromium.launch();
try {
  const page = await browser.newPage({viewport:{width:1280, height:800}});
  const workers = [];
  page.on("worker", worker => workers.push(worker.url()));
  // Observe the existing protocol without adding a test API to the application.
  await page.addInitScript(() => {
    window.preparations = [];
    window.runs = [];
    window.builds = [];
    window.errors = [];
    window.sources = [];
    window.reads = 0;
    window.Worker = class extends Worker {
      postMessage(data, ...args) {
        if (data.warm) preparations.push(Object.keys(data).sort());
        if (data.source !== undefined) {
          builds.push(data.input);
          sources.push(data.source);
          if (window.holdNextDraft) {
            window.holdNextDraft = false;
            window.releaseDraft = () => super.postMessage(data, ...args);
            return;
          }
        }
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
  // Run sits beside the source. Wait for the first frame to lay out the controls.
  await page.waitForTimeout(1000);
  assert.deepEqual(await page.evaluate(() => [builds.length, runs.length]), [0, 0]);
  assert.equal(await page.locator("iframe").count(), 0);
  const click = async (x, y) => {
    await page.mouse.click(x, y, {delay:100});
    await page.waitForTimeout(250);
  };
  const play = () => click(690, 18);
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
  const prepared = await page.evaluate(() => preparations);
  if (prepared.length) {
    assert.ok(graphics);
    assert.deepEqual(prepared, [["host", "input", "packaged", "ui", "warm"]]);
    assert.equal(workers.length, 1);
    assert.ok(workers[0].endsWith("/translate.mjs"));
  } else assert.deepEqual(workers, []);
  const foreach = graphics ? 160 : 91;
  if (graphics) {
    await rotatedWorkspace(browser, page.url());
    const app = page.locator('iframe[title="Program output"]');
    const canvas = page.frameLocator('iframe[title="Program output"]').locator("canvas");
    // Selecting a search result must not also send Enter to the source.
    const key = async k => {
      await page.keyboard.press(k, {delay:100});
      await page.waitForTimeout(150);
    };
    await click(540, 18);
    await page.keyboard.type("ILL", {delay:60});
    await key("Enter");
    await key("Enter");
    await key("Shift+Enter");
    // Refining Find after Enter must leave the draft untouched.
    await page.keyboard.type("World", {delay:60});
    await key("Enter");
    await click(219, 54);
    await click(295, 91);
    await page.keyboard.type("Worldabc", {delay:60});
    await click(694, 91);
    const primary = await page.evaluate(() => /Mac/.test(navigator.platform) ? "Meta" : "Control");
    await key(primary + "+z");
    await key("Escape");
    assert.equal(await page.evaluate(() => builds.length), 0);
    await key("Control+Enter");
    await canvas.waitFor();
    assert.equal(await page.evaluate(() => builds.at(-1)), "examples/cbn/hp.x");
    assert.equal(await page.evaluate(() => sources[0] ===
      JSON.parse(document.querySelector("#canvas").dataset.programs)[1]), true);
    assert.equal(workers.filter(url => url.endsWith("/translate.mjs")).length, 1);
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
    await page.waitForFunction(w => document.querySelector("iframe").clientWidth === w, Math.round(width));
    await expand.click();
    await restore.click();
    await page.waitForFunction(w => document.querySelector("iframe").clientWidth === w, Math.round(width));
    // Rotate while the same guest is running. Code hides it without stopping it.
    await page.setViewportSize({width:390, height:844});
    await page.waitForFunction(() => document.querySelector("iframe").clientWidth === 390);
    await click(36, 826);
    await app.waitFor({state:"hidden"});
    await click(130, 18);
    await click(165, 229); // Install via the filename menu with Output hidden.
    await page.locator("#host-app").waitFor();
    await page.click("#host-app button[aria-label=Close]");
    await click(100, 826);
    await app.waitFor({state:"visible"});
    await page.setViewportSize({width:844, height:390});
    await page.waitForFunction(() => {
      const r = document.querySelector("iframe").getBoundingClientRect();
      return r.left >= 400 && r.width >= 360 && r.bottom <= 391;
    });
    await page.setViewportSize({width:768, height:1024});
    await page.waitForFunction(() => {
      const r = document.querySelector("iframe").getBoundingClientRect();
      return r.width === 768 && r.top > 280 && r.height >= 240;
    });
    // Simulate Safari chrome reducing the viewport below the layout height.
    // The guest must stay below its toolbar when the two heights differ.
    const style = await page.addStyleTag({content:"#workspace, #canvas {height:1024px !important}"});
    await page.setViewportSize({width:768, height:900});
    await page.waitForTimeout(350);
    await click(727, 682);
    await page.locator("#host-app").waitFor();
    await page.click("#host-app button[aria-label=Close]");
    await style.evaluate(el => el.remove());
    await page.setViewportSize({width:1280, height:800});
    await page.waitForFunction(w => document.querySelector("iframe").clientWidth === w, Math.round(width));
    assert.ok(await first.evaluate(frame => frame === document.querySelector("iframe")));
    // Inspect both generated files without replacing or rebuilding the guest.
    await click(245, 18);
    await click(250, 164);
    await click(400, 144);
    await key("Control+a");
    await page.keyboard.type("immutable", {delay:45});
    await click(245, 18);
    await click(250, 197);
    await page.setViewportSize({width:320, height:568});
    await app.waitFor({state:"hidden"});
    await page.setViewportSize({width:1280, height:800});
    await app.waitFor({state:"visible"});
    await click(672, 50);
    assert.ok(await first.evaluate(frame => frame === document.querySelector("iframe")));
    assert.equal(await page.evaluate(() => builds.length), 1);
    await edit("int main(");
    await play();
    await page.waitForFunction(() => errors.length);
    assert.match(await page.evaluate(() => errors.pop()), /hp\.x:1:/);
    assert.ok(await first.evaluate(frame => frame.isConnected));
    // Install follows the live frame, even while the source changes.
    async function checkOffer(draftDiffers, buildFailed) {
      await first.evaluate(frame => {
        window.offer = null;
        document.addEventListener("host-app", e => {
          window.offer = [e.detail === frame.program, e.draftDiffers, e.buildFailed];
        }, {once:true});
      });
      await click(1234, 18);
      assert.deepEqual(await page.evaluate(() => window.offer), [true, draftDiffers, buildFailed]);
      const notice = await page.textContent("#draft");
      if (buildFailed) assert.match(notice, /failed/i);
      else if (draftDiffers) assert.match(notice, /excludes your latest edits/i);
      else assert.equal(notice, "");
      await page.click("#host-app button");
    }
    await checkOffer(true, true);
    await click(415, 130);
    await page.keyboard.type("x", {delay:70});
    await checkOffer(true, false);
    await click(415, 130);
    await key("Control+z");
    await checkOffer(true, false);

    // Hold translation until the submitted draft is already out of date.
    await page.evaluate(() => window.holdNextDraft = true);
    await play();
    await page.waitForFunction(() => window.releaseDraft !== undefined);
    await click(415, 130);
    await page.keyboard.type("y", {delay:70});
    await page.evaluate(() => window.releaseDraft());
    await page.waitForFunction(() => errors.length);
    assert.match(await page.evaluate(() => errors.pop()), /hp\.x:1:/);
    await checkOffer(true, false);
    await click(487, 18); // Restore the original and reuse its executable.
    await checkOffer(false, false);
    const submissionCount = await page.evaluate(() => builds.length);
    assert.equal(submissionCount, 3);
    await play(); // Stop the previous version before running it again.
    const workerCount = workers.length;
    await play();
    await first.waitForElementState("hidden");
    await canvas.waitFor();
    assert.equal(await page.evaluate(() => builds.length), submissionCount);
    assert.equal(workers.length, workerCount, "cached app restarted the toolchain");
    await click(690, 18); // Stop the running application.
    await app.waitFor({state:"detached"});
    await click(1234, 18);
    assert.equal(await page.locator("#host-app").isVisible(), false);
    // The app never calls App.frame(). Stop must still reach the IDE.
    await edit('import "x2cui" with App;\nint main(void) { App app = auto App.open(title: "Loop", width: 320, height: 200); for (;;) {} }');
    await play();
    await canvas.waitFor();
    await click(690, 18);
    await app.waitFor({state:"detached"});
    await click(130, 158); // lorenz.x
    await play();
    await canvas.waitFor();
    assert.equal(await page.evaluate(() => builds.at(-1)), "examples/cbn/lorenz.x");
    await expand.click();
    await restore.click();
    await page.waitForFunction(w => document.querySelector("iframe").clientWidth === w, Math.round(width));
    await click(20, 94); // Fold CBN before choosing console files.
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
  await click(534, 18);
  await run(5, original);
  await click(128, foreach + 229); // Terminal/hello.x
  async function reading(n) {
    await page.waitForFunction(i => reads === i, n);
    await page.waitForTimeout(200);
  }
  await play();
  await reading(1);
  assert.match(await page.evaluate(() => runs[6].text), /Name\? $/);
  await click(960, 785);
  await page.keyboard.type("Ada", {delay:60});
  await page.keyboard.press("Enter", {delay:100});
  await reading(2);
  assert.match(await page.evaluate(() => runs[6].text), /Hello, Ada!\nName\? $/);
  await click(1195, 785); // Send an empty line.
  await page.waitForFunction(() => runs[6].exit === 0);
  assert.match(await page.evaluate(() => runs[6].text), /Goodbye\.\n$/);
  await play();
  await reading(3);
  await play(); // Stop while suspended in fd_read.
  await play();
  await reading(4);
  await click(1249, 785); // EOF
  await page.waitForFunction(() => runs[8].exit === 0);
  assert.equal(await page.evaluate(() => runs[7].exit), undefined);
  // Force a short read across a UTF-8 code point and check sticky EOF.
  await edit('#include <unistd.h>\nint main(void) { char c; while (read(0, &c, 1) == 1) putchar(c); return read(0, &c, 1); }');
  await play();
  await reading(5);
  await click(960, 785);
  await page.keyboard.type("caf", {delay:60});
  // The canvas listens for keypress. insertText only edits DOM fields.
  await page.locator("#canvas").dispatchEvent("keypress", {
    key:"\u00e9", charCode:233, which:233, bubbles:true
  });
  await click(1195, 785);
  await reading(6);
  await click(1249, 785);
  await page.waitForFunction(() => runs[9].exit !== undefined);
  assert.deepEqual(await page.evaluate(() => runs[9]), {text:"caf\u00e9\n", exit:0});
  await play();
  await reading(7); // Switch files while the terminal awaits input.
  await click(128, foreach);
  await run(11, original);
  assert.equal(await page.evaluate(() => runs[10].exit), undefined);
  console.log("Interactive stdin, empty line, Stop, rerun, short reads and EOF passed");
  assert.equal(await page.locator('a[href="./classic/"]').count(), 0);
  await page.goto(new URL("try/?example=foreach", process.argv[2]).href);
  await page.locator("#sample").waitFor();
  assert.ok(page.url().includes("/try/classic/"));
  console.log("IDE run, reuse, error recovery, edits, switch, Stop, restore and classic route passed");
} finally {
  await browser.close();
}
