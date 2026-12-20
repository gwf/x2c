// Optional check against the SDK-enabled site on localhost or HTTPS.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {readFile} from "node:fs/promises";
import {chromium} from "playwright";

const browser = await chromium.launch();
try {
  const editor = await browser.newPage({viewport:{width:1280, height:800}});
  await editor.goto(new URL("try/", process.argv[2]).href);
  await editor.locator("#notice").waitFor({state:"hidden"});
  await editor.waitForTimeout(500);
  async function click(x, y) {
    await editor.mouse.click(x, y, {delay:100});
    await editor.waitForTimeout(250);
  }
  async function host() {
    await click(1234, 18);
    await editor.locator("#qr svg").waitFor();
    const link = new URL(await editor.locator("#open-app").getAttribute("href"));
    assert.equal(link.origin, new URL(editor.url()).origin);
    const download = editor.waitForEvent("download");
    await editor.click("#save-app");
    const bytes = await readFile(await (await download).path());
    const hash = createHash("sha256").update(bytes).digest("base64url");
    assert.equal(link.searchParams.get("build"), hash);
    await editor.click("#host-app button");
    return {link, bytes};
  }
  const phone = async () => browser.newPage({
    viewport:{width:390, height:844}, deviceScaleFactor:2, isMobile:true, hasTouch:true
  });
  async function install(link) {
    const tab = await phone();
    // WebKit can retain the first manifest even if a script replaces it.
    await tab.addInitScript(() => {
      const observer = new MutationObserver(() => {
        const first = document.querySelector('link[rel="manifest"]');
        if (first) {
          window.firstManifest = first.href;
          observer.disconnect();
        }
      });
      observer.observe(document, {childList:true, subtree:true});
    });
    await tab.goto(link.href);
    const session = await tab.context().newCDPSession(tab);
    const {url, data, errors} = await session.send("Page.getAppManifest");
    assert.deepEqual(errors, []);
    assert.equal(await tab.evaluate(() => window.firstManifest), url);
    const manifest = JSON.parse(data);
    const title = link.hash ? "Hodgepodge " + link.searchParams.get("build").slice(0, 4) : "Hodgepodge";
    assert.equal(manifest.name, title);
    assert.equal(manifest.short_name, title);
    assert.equal(await tab.title(), title);
    assert.equal(await tab.locator('meta[name="apple-mobile-web-app-title"]').getAttribute("content"), title);
    const icon = await tab.locator('link[rel="apple-touch-icon"]').evaluate(el => el.href);
    assert.equal(manifest.icons[0].src, icon);
    assert.deepEqual(await tab.evaluate(async url => {
      const image = new Image();
      image.src = url;
      await image.decode();
      return [image.naturalWidth, image.naturalHeight];
    }, icon), [180, 180]);
    assert.equal(manifest.start_url, link.href);
    assert.equal(manifest.display, "standalone");
    await tab.close();
    // Open the installed URL with a fresh storage partition.
    const app = await phone();
    await app.goto(manifest.start_url);
    return app;
  }
  async function running(page, bytes) {
    await page.locator("main").waitFor({state:"hidden"});
    const key = new URL("./saved/" + new URL(page.url()).searchParams.get("build"), page.url()).href;
    await page.waitForFunction(async url => !!(await caches.match(url)), key);
    const hash = await page.evaluate(async url => {
      const saved = await (await caches.match(url)).arrayBuffer();
      return new Uint8Array(await crypto.subtle.digest("SHA-256", saved)).toBase64();
    }, key);
    assert.equal(hash, createHash("sha256").update(bytes).digest("base64"));
    await page.frameLocator("iframe").locator("canvas").waitFor();
  }
  await click(690, 18);
  const canvas = editor.frameLocator("iframe").locator("canvas");
  await canvas.waitFor();
  const original = await host();
  assert.equal(original.link.hash, "");
  const stock = await install(original.link);
  await running(stock, original.bytes);
  await stock.close();

  // Hold the replacement at startup so Cancel must keep the exact live
  // frame and its Install target even after the new module has compiled.
  const runningFrame = await editor.locator("iframe").elementHandle();
  const gate = Promise.withResolvers();
  await editor.route("**/ui/host.mjs", async route => {
    await gate.promise;
    await route.continue();
  }, {times:1});
  try {
    await click(415, 130);
    await editor.keyboard.press("Home");
    await editor.keyboard.type("  ", {delay:70});
    await click(690, 18);
    await editor.waitForFunction(() => document.querySelectorAll("iframe").length === 2);
    await click(690, 18); // Cancel, leaving the previous build available.
    assert.equal(await editor.locator("iframe").count(), 1);
    assert.ok(await runningFrame.evaluate(frame => frame.isConnected));
  } finally {
    gate.resolve();
    await editor.unrouteAll({behavior:"wait"});
  }
  assert.deepEqual((await host()).bytes, original.bytes);
  console.log("Cancelled replacement retained the running build");

  await click(415, 130);
  await editor.keyboard.press("Control+a", {delay:100});
  await editor.keyboard.type('import "x2cui" with App, Ui;\nint main(void) { App app = auto App.open(title: "Edited", width: 360, height: 240); while (app.frame()) { Ui ui = app.ui(); ui.heading("My exact build", 2); } return 0; }', {delay:40});
  const first = await editor.locator("iframe").elementHandle();
  await click(690, 18);
  await first.waitForElementState("hidden");
  await canvas.waitFor();
  await click(415, 130);
  await editor.keyboard.type("unsaved", {delay:60});
  const {link, bytes} = await host();
  assert.ok(link.hash.startsWith("#H4s"));
  assert.notDeepEqual(original.bytes, bytes);
  await editor.close();

  const page = await install(link);
  await page.click("#build");
  await running(page, bytes);
  await page.waitForFunction(() => navigator.serviceWorker.controller);
  await page.context().setOffline(true);
  await page.reload();
  await running(page, bytes);
  const output = page.frameLocator("iframe").locator("canvas");
  for (const [width, height] of [[390,844], [844,390]]) {
    await page.setViewportSize({width, height});
    await page.waitForTimeout(700);
    assert.deepEqual(await output.evaluate(c => [c.width,c.height]), [width*2,height*2]);
  }
  await page.close();
  console.log("Stock and edited builds, manifest, offline restart and rotation passed");

  link.hash = "file";
  const files = await install(link);
  const pick = buffer => files.locator("input").setInputFiles({name:"test.wasm", mimeType:"application/wasm", buffer});
  await pick(original.bytes);
  await files.getByText(/differs from the running app/).waitFor();
  assert.equal(await files.locator("iframe").count(), 0);
  await pick(bytes);
  await running(files, bytes);
  console.log("Wrong build rejected and matching file launched");
  await files.goto(new URL("./", link).href);
  await files.getByText(/scan the new code/).waitFor();
  assert.equal(await files.locator("#file").isVisible(), false);
  assert.equal(await files.locator('link[rel="manifest"]').count(), 0);
} finally {
  await browser.close();
}
