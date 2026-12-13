// Optional check of the local phone kit. Chromium runs both input paths.
import assert from "node:assert/strict";
import {chromium} from "playwright";

const url = new URL(process.argv[2]);
const browser = await chromium.launch();
try {
  const page = await browser.newPage({
    isMobile:true, hasTouch:true, deviceScaleFactor:3, viewport:{width:390, height:844},
    userAgent:"Version/27.3 Mobile/15E148 Safari/604.1"
  });
  const requests = [], events = [];
  page.on("request", req => requests.push(req));
  page.on("response", res => {
    if (res.request().method() === "POST" && res.status() === 204)
      events.push(res.request().postDataJSON());
  });
  const el = id => page.locator("#" + id);
  await page.goto(url.href);
  await page.locator("#run:enabled").waitFor();
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  const source = await el("source").inputValue();
  await el("run").click();
  await el("run").click();
  assert.equal(await el("run").innerText(), "Build and run");
  for (const step of [9, 5]) {
    await el("source").fill(source.replace("step = 7", "step = " + step));
    assert.equal(await page.locator("iframe").count(), 0);
    await el("run").click();
    await page.waitForFunction(() => document.querySelector("#result").textContent ||
      document.querySelector("#error").textContent, null, {timeout:60000});
    assert.equal(await el("error").textContent(), "");
    assert.equal(await page.locator("li.done").count(), 5);
    assert.equal(await page.locator("#metrics dd").filter({hasText:"MiB"}).count(), 6);
    const frame = page.frameLocator("iframe");
    const tap = y => frame.locator("canvas").tap({position:{x:68, y}});
    for (const n of [step, step * 2]) {
      await tap(73);
      await el("result").filter({hasText:"Count " + n}).waitFor();
    }
    await tap(124);
    await frame.locator("#keyboard").tap();
    if (step === 9) {
      await page.keyboard.insertText("x2cx");
      await page.keyboard.press("Backspace");
    } else await page.keyboard.type("x2c");
    await page.keyboard.press("Enter");
    await el("result").filter({hasText:"Keyboard passed"}).waitFor();
    console.log(await el("metrics").locator("dd").allTextContents());
  }
  await el("source").fill("int main(");
  await el("run").click();
  await page.locator("#translate.failed").waitFor();
  await el("reset").click();
  assert.equal(await el("source").inputValue(), source);
  assert.equal(events.filter(([, event]) => event === "matched").length, 2);
  for (const req of requests) {
    // The translator instantiates compiler.wasm through a local Blob URL.
    if (new URL(req.url()).protocol === "blob:") {
      assert.equal(new URL(req.url()).origin, url.origin);
      continue;
    }
    assert.ok(req.url().startsWith(url.href));
    if (req.method() === "GET") continue;
    assert.equal(req.url(), new URL("result", url).href);
    const [run, event, ...values] = req.postDataJSON();
    assert.match(event, /^[a-z-]+$/);
    assert.ok([run,...values].every(Number.isSafeInteger));
  }
  console.log("Stop, editing, two builds, touch, keyboard, diagnostics and reset passed.");
} finally {
  await browser.close();
}
