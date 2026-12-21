// Optional phone-sized exercise against a built SDK site over HTTPS or localhost.
import assert from "node:assert/strict";
import {chromium} from "playwright";

const browser = await chromium.launch();
try {
  const context = await browser.newContext({
    viewport:{width:390, height:844}, deviceScaleFactor:2, isMobile:true, hasTouch:true
  });
  await context.addInitScript(() => {
    Object.defineProperty(navigator, "standalone", {value:true});
    window.builds = [];
    window.errors = [];
    window.Worker = class extends Worker {
      constructor(...args) {
        super(...args);
        this.addEventListener("message", ({data}) => {
          if (data.error) errors.push(data.error);
        });
      }
      postMessage(data, ...args) {
        if (data.source !== undefined) builds.push(data.source);
        super.postMessage(data, ...args);
      }
    };
  });
  const url = new URL("try/", process.argv[2]);
  let page;
  const tap = async (x, y) => {
    await page.touchscreen.tap(x, y);
    await page.waitForTimeout(350);
  };
  async function start(offline) {
    await page?.close();
    await context.setOffline(offline);
    page = await context.newPage();
    const response = await page.goto(url.href);
    assert.equal(response.fromServiceWorker(), offline);
    await page.locator("#notice").waitFor({state:"hidden"});
    await page.waitForTimeout(800);
    assert.equal(await page.locator("iframe").count(), 0);
    assert.equal(await page.evaluate(() => builds.length), 0);
  }
  const key = "x2c:ide:draft:local/pocket.x";
  const draft = () => page.evaluate(key => localStorage.getItem(key), key);
  const running = () => page.frameLocator("iframe").locator("canvas").waitFor();
  async function openLocal() {
    await tap(20, 18);
    await tap(90, 126);
  }
  await start(false);
  await page.locator("#offline").filter({hasText:"Ready offline"}).waitFor({state:"attached",timeout:120000});
  await tap(130, 18);
  await tap(164, 92);
  await page.click("#prepare");
  await page.locator("#tools-state").filter({hasText:"No update found"}).waitFor();
  const bytes = await page.evaluate(async () => {
    const name = (await caches.keys()).find(key => key.startsWith("x2c:"));
    const cache = await caches.open(name);
    let size = 0;
    for (const request of await cache.keys()) size += (await (await cache.match(request)).blob()).size;
    return size;
  });
  console.log("Cached", bytes, "bytes");
  await start(true);
  await tap(130, 18);
  await tap(165, 60);
  const name = page.getByRole("textbox", {name:"App name"});
  await name.waitFor();
  assert.ok(await name.evaluate(el => el === document.activeElement && getComputedStyle(el).userSelect === "text"));
  assert.ok(await name.evaluate(el => el.dispatchEvent(new ClipboardEvent("paste", {bubbles:true, cancelable:true}))));
  await page.keyboard.type("pocket", {delay:60});
  assert.equal(await name.inputValue(), "pocket");
  await page.keyboard.press("Enter");
  await name.waitFor({state:"hidden"});
  await page.waitForTimeout(350);
  const original = await draft();
  assert.match(original, /Hello, pocket!/);
  await tap(353, 18);
  await running();
  assert.equal(await page.evaluate(() => builds[0]), original);
  await tap(50, 826);
  await tap(120, 100);
  await page.keyboard.press("Control+Home");
  await page.keyboard.type("oops", {delay:80});
  await page.waitForTimeout(300);
  const broken = await draft();
  assert.notEqual(broken, original);
  await tap(355, 18);
  await page.waitForFunction(() => errors.length);
  console.log("Created, built and ran offline. Broken edit saved.");
  await start(true);
  assert.equal(await draft(), broken);
  await openLocal();
  await tap(135, 18);
  await tap(160, 124); // Run last build, without submitting the broken draft.
  await running();
  assert.equal(await page.evaluate(() => builds.length), 0);
  assert.equal(await page.evaluate(() => document.querySelector("iframe").program.source), original);
  assert.equal(await draft(), broken);
  await start(true);
  await openLocal();
  await tap(120, 100);
  await page.keyboard.press("Home");
  for (let i = 0; i < 4; i++) await page.keyboard.press("Delete", {delay:75});
  await page.keyboard.type("  ", {delay:75});
  const fixed = original.replace("int main", "  int main");
  await page.waitForTimeout(400);
  assert.equal(await draft(), fixed);
  await tap(355, 18);
  await running();
  assert.equal(await page.evaluate(() => builds[0]), fixed);
  await tap(350, 18);
  await page.locator("#copy-app").waitFor();
  const link = new URL(await page.getAttribute("#open-app", "href"));
  assert.equal(link.searchParams.get("app"), "pocket");
  assert.ok(link.hash.startsWith("#src."));
  console.log("Cold offline relaunch, last good build, corrected draft, recompile and source link passed.");
} finally {
  await browser.close();
}
