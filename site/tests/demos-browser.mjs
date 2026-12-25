// Run against a complete site build served at the URL in argv[2].
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { gunzipSync } from "node:zlib";
import { chromium } from "playwright";

const site = new URL(process.argv[2]);
const browser = await chromium.launch({ args: ["--enable-unsafe-swiftshader"] });
try {
  for (const [program, route] of [["gallery", "gallery/app"], ["stress", "stress"]]) {
    const url = new URL(`demos/${route}/`, site).href;
    const page = await browser.newPage({ viewport: { width: 1100, height: 800 } });
    const wasm = page.waitForResponse(response => response.url().endsWith(`/${program}.wasm`));
    await page.goto(url);
    assert.equal((await wasm).status(), 200);
    await page.locator("#notice").waitFor({ state: "hidden" });
    const canvas = page.locator("#canvas");
    // A screenshot of an empty or solid canvas compresses to a few KiB.
    await canvas.click({ position: { x: 120, y: 100 } });
    let bytes = 0;
    for (let attempt = 0; attempt < 30 && bytes < 15000; attempt++)
      bytes = (await canvas.screenshot()).length;
    assert.ok(bytes >= 15000, `${program} canvas did not render a frame`);
    await page.close();

    for (const missing of ["WebGL 2", "JavaScript Promise Integration", "64-bit WebAssembly memory"]) {
      const fallback = await browser.newPage();
      const downloads = [];
      fallback.on("request", request => {
        if (/\.(js|wasm)$/.test(new URL(request.url()).pathname)) downloads.push(request.url());
      });
      await fallback.addInitScript(feature => {
        if (feature === "WebGL 2") {
          const getContext = HTMLCanvasElement.prototype.getContext;
          HTMLCanvasElement.prototype.getContext = function(type, ...args) {
            return type === "webgl2" ? null : getContext.call(this, type, ...args);
          };
        } else if (feature === "JavaScript Promise Integration") {
          Object.defineProperty(WebAssembly, "Suspending", { value: undefined });
        } else {
          Object.defineProperty(WebAssembly, "Memory", { value: class {
            constructor() { throw new TypeError("Memory64 unavailable"); }
          } });
        }
      }, missing);
      await fallback.goto(url);
      await fallback.locator("#fallback").waitFor({ state: "visible" });
      assert.ok((await fallback.locator("#status").textContent()).includes(missing));
      assert.equal(await fallback.locator("#command").textContent(), `make -C packages/x2cui run-${program}`);
      assert.ok(await fallback.locator("#preview").evaluate(async img => {
        await img.decode();
        return img.naturalWidth > 500;
      }));
      assert.deepEqual(downloads, []);
      await fallback.close();
    }
    console.log(`${program}: rendered ${bytes}-byte canvas and three off-screen fallbacks`);
  }
  // A component page embeds one gallery page and shows its source.
  const component = await browser.newPage({ viewport: { width: 1400, height: 900 } });
  await component.goto(new URL("demos/gallery/buttons/", site).href);
  assert.ok(await component.locator(".source").getByText("page_buttons").count());
  const frame = component.frameLocator("iframe");
  await frame.locator("#notice").waitFor({ state: "hidden" });
  let shown = 0;
  for (let attempt = 0; attempt < 30 && shown < 15000; attempt++)
    shown = (await frame.locator("#canvas").screenshot()).length;
  assert.ok(shown >= 15000, "the buttons page did not render a frame");
  await component.goto(new URL("demos/gallery/board/", site).href);
  const link = component.getByRole("link", { name: "Edit a copy in x2c.build" });
  if (process.env.SITE_IDE_URL === "") assert.equal(await link.count(), 0);
  else {
    const url = new URL(await link.getAttribute("href"));
    assert.equal(url.searchParams.get("name"), "planner");
    assert.ok(url.hash.startsWith("#bundle."));
    const project = JSON.parse(gunzipSync(Buffer.from(url.hash.slice(8), "base64url")));
    const files = {};
    for (const file of ["main.x", "model.x", "view.x"])
      files["local/planner/" + file] = readFileSync(
        new URL("../../packages/x2cui/examples/planner/" + file, import.meta.url), "utf8");
    assert.deepEqual(project, { format: "x2c-source-1", input: "local/planner/main.x", files });
  }
  await component.close();
  console.log(`buttons: rendered ${shown}-byte canvas beside its source`);

  const page = await browser.newPage();
  for (const suffix of ["", "gallery/", "stress/"]) {
    await page.goto(new URL(`secret/${suffix}`, site).href);
    await page.waitForURL(new URL(`demos/${suffix}`, site).href);
  }
  await page.goto(new URL("examples/essentials/", site).href);
  assert.ok(await page.getByText("Generated C", { exact: true }).count());
  console.log("Three former URLs reach the public demos. Generated C preview present.");
} finally {
  await browser.close();
}
