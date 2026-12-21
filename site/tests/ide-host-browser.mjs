// Optional check against the SDK-enabled site on localhost or HTTPS.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import qrcode from "qrcode-generator";
import {chromium} from "playwright";

const browser = await chromium.launch();
try {
  // The cancellation test must hold the guest request before the cache handles it.
  const editor = await browser.newPage({serviceWorkers:"block", viewport:{width:1280, height:800}});
  await editor.goto(new URL("try/", process.argv[2]).href);
  const manifestURL = await editor.locator('link[rel="manifest"]').evaluate(link => link.href);
  const ide = await (await editor.request.get(manifestURL)).json();
  assert.equal(ide.display, "standalone");
  assert.equal(new URL(ide.start_url, manifestURL).href, editor.url());
  assert.equal(new URL(ide.scope, manifestURL).href, editor.url());
  await editor.locator("#notice").waitFor({state:"hidden"});
  await editor.waitForTimeout(500);
  async function click(x, y) {
    await editor.mouse.click(x, y, {delay:100});
    await editor.waitForTimeout(250);
  }
  async function host(draftDiffers = false, oversized = false) {
    await editor.evaluate(() => {
      window.offer = null;
      document.addEventListener("host-app", event => {
        window.offer = [event.detail === document.querySelector("iframe").program,
          event.draftDiffers, event.buildFailed];
      }, {once:true});
    });
    await click(1234, 18);
    await editor.waitForFunction(() => document.querySelector("#transfer").textContent !== "Preparing the running app...");
    const bytes = Buffer.from(await editor.locator("iframe").evaluate(frame =>
      new Uint8Array(frame.program.binary).toBase64()), "base64");
    const hash = createHash("sha256").update(bytes).digest("base64url");
    assert.deepEqual(await editor.evaluate(() => window.offer), [true, draftDiffers, false]);
    assert.equal(await editor.textContent("#running"), "Hodgepodge");
    if (oversized) {
      await editor.getByText(/too large for an install link/).waitFor();
      assert.equal(await editor.getAttribute("#open-app", "href"), null);
      assert.equal(await editor.locator("#actions :visible, #qr svg").count(), 0);
      await editor.click("#host-app button");
      // Exercise a previously issued file link independently of the IDE.
      const link = new URL("../app/?app=hp&build=" + hash + "#file", editor.url());
      return {link, bytes};
    }
    const link = new URL(await editor.getAttribute("#open-app", "href"));
    assert.equal(link.origin, new URL(editor.url()).origin);
    assert.equal(link.pathname, new URL("../app/", editor.url()).pathname);
    assert.equal(link.searchParams.get("build"), hash);
    assert.ok(await editor.locator("#open-app").isVisible());
    if (await editor.evaluate(() => navigator.standalone)) {
      await editor.click("#copy-app");
      assert.equal(await editor.evaluate(() => window.copied), link.href);
    } else {
      assert.ok(await editor.locator("#copy-app").isHidden());
      if (link.protocol === "https:") {
        const qr = qrcode(0, "M");
        qr.addData(link.href);
        qr.make();
        const expected = qr.createSvgTag({cellSize:6, scalable:true});
        assert.equal(await editor.getAttribute("#qr path", "d"), expected.match(/<path [^>]*d="([^"]+)"/)[1]);
      }
    }
    if (link.hash) assert.match(await editor.textContent("#transfer"), /source edits/);
    await editor.click("#host-app button");
    return {link, bytes};
  }
  const phone = async () => browser.newPage({
    viewport:{width:390, height:844}, deviceScaleFactor:2, isMobile:true, hasTouch:true
  });
  async function install(link, setup) {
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
    assert.equal(manifest.background_color, "#17181c");
    assert.equal(await tab.getAttribute('meta[name="apple-mobile-web-app-status-bar-style"]', "content"), "black-translucent");
    assert.equal(await tab.textContent("#identity"), "Build " + link.searchParams.get("build").slice(0, 8));
    if (!link.hash) {
      await tab.locator("iframe").waitFor();
      await tab.click("#install");
      await tab.locator("dialog[open]").waitFor();
      await tab.keyboard.press("Escape");
      await tab.locator("dialog").waitFor({state:"hidden"});
      assert.equal(await tab.evaluate(() => document.activeElement.id), "install");
    }
    await tab.close();
    // Open the installed URL with a fresh storage partition.
    const app = await phone();
    await app.addInitScript(() => Object.defineProperty(navigator, "standalone", {value:true}));
    if (setup) await app.addInitScript(setup);
    await app.goto(manifest.start_url);
    assert.equal(await app.locator("#install").isVisible(), false);
    return app;
  }
  async function running(page, bytes) {
    await page.locator("iframe").waitFor();
    assert.ok(await page.locator("main").isHidden());
    const key = new URL("./saved/" + new URL(page.url()).searchParams.get("build"), page.url()).href;
    await page.waitForFunction(async url => !!(await caches.match(url)), key);
    const hash = await page.evaluate(async url => {
      const saved = await (await caches.match(url)).arrayBuffer();
      return new Uint8Array(await crypto.subtle.digest("SHA-256", saved)).toBase64();
    }, key);
    assert.equal(hash, createHash("sha256").update(bytes).digest("base64"));
    await page.frameLocator("iframe").locator("canvas").waitFor();
  }
  async function restartOffline(page, bytes) {
    await page.waitForFunction(() => navigator.serviceWorker.controller);
    await page.context().setOffline(true);
    // Sample every paint opportunity, including the interval before Wasm starts.
    await page.addInitScript(() => {
      if (window !== top) return;
      window.setupShown = false;
      requestAnimationFrame(function sample() {
        if (document.querySelector("main")?.offsetHeight) window.setupShown = true;
        if (!document.querySelector("iframe")?.checkVisibility({visibilityProperty:true})) requestAnimationFrame(sample);
      });
    });
    const response = await page.reload();
    assert.ok(response.fromServiceWorker());
    await running(page, bytes);
    assert.equal(await page.evaluate(() => window.setupShown), false);
  }
  await click(690, 18);
  const canvas = editor.frameLocator("iframe").locator("canvas");
  await canvas.waitFor();
  const original = await host();
  assert.equal(original.link.hash, "");
  const legacy = await phone();
  await legacy.goto(new URL("./app/" + original.link.search, editor.url()).href);
  await running(legacy, original.bytes);
  await legacy.close();
  // Simulate an installed IDE. Capture the one clipboard action.
  await editor.evaluate(() => {
    Object.defineProperty(navigator, "standalone", {value:true});
    navigator.clipboard.writeText = async text => { window.copied = text; };
  });
  // Exercise both retry paths while keeping the same simulation alive.
  const stock = await install(original.link, () => {
    const workers = navigator.serviceWorker;
    const register = workers.register.bind(workers);
    workers.register = async () => {
      workers.register = register;
      throw Error("Registration interrupted");
    };
    const put = Cache.prototype.put;
    Cache.prototype.put = async function(key, response) {
      if (!String(key).includes("/saved/")) return put.call(this, key, response);
      Cache.prototype.put = put;
      await new Promise(resolve => { window.releaseSave = resolve; });
      throw Error("Save interrupted");
    };
  });
  const offline = stock.locator("#offline");
  await stock.locator("iframe").waitFor();
  const guest = await stock.locator("iframe").elementHandle();
  assert.match(await offline.textContent(), /Registration interrupted/);
  await offline.getByRole("button", {name:"Retry"}).click();
  await stock.waitForFunction(() => !!window.releaseSave);
  assert.doesNotMatch(await offline.textContent(), /ready offline/i);
  await stock.evaluate(() => window.releaseSave());
  await offline.getByRole("button", {name:"Retry"}).waitFor();
  assert.match(await offline.textContent(), /could not save/i);
  await offline.getByRole("button", {name:"Retry"}).click();
  await stock.getByText("Ready offline", {exact:true}).waitFor();
  assert.ok(await guest.evaluate(frame => frame.isConnected));
  await running(stock, original.bytes);
  await restartOffline(stock, original.bytes);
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
  assert.deepEqual((await host(true)).bytes, original.bytes);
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
  const {link, bytes} = await host(true);
  assert.ok(link.hash.startsWith("#H4s"));
  assert.notDeepEqual(original.bytes, bytes);
  // Exercise the link limit with an edit that stays large after compression.
  const second = await editor.locator("iframe").elementHandle();
  await click(415, 130);
  await editor.keyboard.press("Control+a", {delay:100});
  await editor.evaluate(() => {
    const clipboardData = new DataTransfer();
    const source = document.querySelector("iframe").program.source.replace("My exact build", "File build");
    const padding = crypto.getRandomValues(new Uint8Array(1600)).toBase64();
    clipboardData.setData("text/plain", source + "\n// " + padding);
    document.querySelector("#canvas").dispatchEvent(new ClipboardEvent("paste", {clipboardData, bubbles:true}));
  });
  await editor.waitForTimeout(250);
  await click(690, 18);
  await second.waitForElementState("hidden");
  await canvas.waitFor();
  const large = await host(false, true);
  assert.equal(large.link.hash, "#file");
  assert.notDeepEqual(large.bytes, bytes);
  await editor.close();

  const page = await install(link);
  await page.waitForFunction(() => navigator.serviceWorker.controller);
  assert.doesNotMatch(await page.textContent("#offline"), /ready offline/i);
  await page.click("#build");
  await running(page, bytes);
  await restartOffline(page, bytes);
  const output = page.frameLocator("iframe").locator("canvas");
  for (const [width, height] of [[390,844], [844,390]]) {
    await page.setViewportSize({width, height});
    await page.waitForTimeout(700);
    assert.deepEqual(await output.evaluate(c => [c.width,c.height]), [width*2,height*2]);
  }
  await page.close();
  console.log("Stock and edited builds, manifest, offline restart and rotation passed");

  const files = await install(large.link);
  const pick = buffer => files.locator("input").setInputFiles({name:"test.wasm", mimeType:"application/wasm", buffer});
  await pick(original.bytes);
  await files.getByText(/differs from the running app/).waitFor();
  assert.equal(await files.locator("iframe").count(), 0);
  await pick(large.bytes);
  await running(files, large.bytes);
  await restartOffline(files, large.bytes);
  console.log("Wrong build rejected and matching file launched");
  await files.goto(new URL("./", link).href);
  await files.getByText(/open a new Install link/).waitFor();
  assert.equal(await files.locator("#file").isVisible(), false);
  assert.equal(await files.locator('link[rel="manifest"]').count(), 0);
} finally {
  await browser.close();
}
