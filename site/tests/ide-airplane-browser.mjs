// Optional staging experiment. Chromium can model separate stores but cannot
// perform iOS Add to Home Screen or predict which data iOS will transfer.
import assert from "node:assert/strict";
import {gunzipSync} from "node:zlib";
import {createHash} from "node:crypto";
import {chromium} from "playwright";

const browser = await chromium.launch();
const root = process.argv[2];
const phone = {viewport:{width:390,height:844}, isMobile:true, hasTouch:true};
function standalone() {
  Object.defineProperty(navigator, "standalone", {value:true});
}
try {
  const ide = await browser.newContext(phone);
  const safari = await browser.newContext(phone);
  const setup = await safari.newPage();
  await setup.goto(new URL("flight/", root).href);
  await setup.getByText(/Safari player ready/).waitFor();
  assert.equal(await setup.locator('link[rel="manifest"]').count(), 0);
  const editor = await ide.newPage();
  // Model the installed IDE opening an ordinary browser tab.
  await editor.addInitScript(standalone);
  const tap = async (x,y) => {
    await editor.touchscreen.tap(x,y);
    await editor.waitForTimeout(400);
  };
  await editor.goto(new URL("try/", root).href);
  await editor.locator("#notice").waitFor({state:"hidden"});
  await editor.waitForTimeout(900);
  await tap(130,18);
  await tap(170,92);
  await editor.click("#prepare");
  await editor.locator("#offline-tools").getByText(/Ready offline/).waitFor({timeout:120000});
  await ide.setOffline(true);
  await safari.setOffline(true);
  await editor.reload();
  await editor.locator("#notice").waitFor({state:"hidden"});
  await editor.waitForTimeout(800);
  await tap(130,18);
  await tap(170,60);
  const name = editor.getByRole("textbox", {name:"App name"});
  await name.waitFor();
  assert.ok(await name.evaluate(el => el === document.activeElement));
  await name.tap();
  await editor.keyboard.insertText("flighttest");
  await editor.getByRole("button", {name:"Create", exact:true}).tap();
  await name.waitFor({state:"hidden"});
  await editor.waitForTimeout(350);
  await tap(350,18);
  await editor.frameLocator("iframe").locator("canvas").waitFor();
  await tap(350,18);
  await editor.getByText(/Anyone with this link can read your source code/).waitFor();
  assert.equal(await editor.locator("#actions :visible").count(), 1);
  const {binary, source} = await editor.locator("iframe").evaluate(frame => ({
    binary: new Uint8Array(frame.program.binary).toBase64(), source:frame.program.source
  }));
  const bytes = Buffer.from(binary, "base64");
  const id = createHash("sha256").update(bytes).digest("base64url");
  await editor.evaluate(() => {
    navigator.clipboard.writeText = async value => { window.link = value; };
  });
  await editor.click("#copy-app");
  const link = await editor.evaluate(() => window.link);
  assert.equal(new URL(link).searchParams.get("build"), id);
  const urlCopy = new URL(link);
  assert.ok(urlCopy.hash.startsWith("#src."));
  assert.equal(gunzipSync(Buffer.from(urlCopy.hash.slice(5), "base64url")).toString(), source);
  await editor.click("#host-app button[aria-label=Close]");
  await ide.setOffline(false);
  const opened = editor.waitForEvent("popup");
  await tap(350,18);
  const direct = await opened;
  await direct.waitForURL(link);
  await direct.locator("#add").waitFor();
  assert.equal(await editor.locator("#host-app").isVisible(), false);
  await direct.close();
  // A denied popup must still offer the identical compressed link.
  await editor.evaluate(() => { window.open = () => null; });
  await tap(350,18);
  await editor.locator("#copy-app").waitFor();
  assert.equal(await editor.getAttribute("#open-app", "href"), link);
  await editor.close();

  // The public route uses an unprepared browser and a separate installed app.
  const tab = await browser.newPage(phone);
  await tab.goto(link);
  await tab.locator("#add").waitFor();
  assert.equal(await tab.locator("#file, #build, #install").filter({visible:true}).count(), 0);
  const launch = await tab.locator('link[rel="manifest"]').evaluate(async el => (await fetch(el.href)).json());
  assert.equal(launch.start_url, link);
  assert.equal(launch.name, "flighttest");
  await tab.close();
  const installed = await browser.newContext(phone);
  await installed.addInitScript(standalone);
  const app = await installed.newPage();
  await app.goto(launch.start_url);
  await app.click("#build");
  await app.getByText("Ready offline", {exact:true}).waitFor({timeout:90000});
  const cached = await app.evaluate(async key => (await (await caches.match(key)).bytes()).toBase64(),
    new URL("./saved/" + id, link).href);
  assert.equal(cached === binary, true);
  await app.close();
  await installed.setOffline(true);
  const reopened = await installed.newPage();
  assert.ok((await reopened.goto(link)).fromServiceWorker());
  await reopened.frameLocator("iframe").locator("canvas").waitFor();
  await installed.close();
  console.log("Source link rebuilt the exact app in a fresh store and reopened offline");

  // Internal compatibility fixture. No file transfer controls in the IDE.
  urlCopy.hash = "file";
  console.log("New offline build transferred from the IDE", id.slice(0,8));
  const input = setup.getByLabel("Paste the link here");
  await input.fill("https://example.org/app/?app=test&build=" + id + "#file");
  await setup.getByText("Continue to file").click();
  await setup.getByRole("alert").waitFor();
  await input.fill(urlCopy.href);
  const navigation = setup.waitForNavigation();
  await setup.getByText("Continue to file").click();
  assert.ok((await navigation).fromServiceWorker());
  const url = setup.url();
  assert.equal(new URL(url).searchParams.get("build"), id);
  const manifest = await setup.locator('link[rel="manifest"]').evaluate(async el => (await fetch(el.href)).json());
  assert.equal(manifest.start_url, url);
  assert.equal(manifest.id, url);
  assert.equal(manifest.scope, new URL("flight/", root).href);
  assert.equal(manifest.display, "standalone");
  const file = setup.getByLabel("Choose build");
  await file.setInputFiles({name:"other.wasm",mimeType:"application/wasm",buffer:Buffer.from("wrong")});
  await setup.getByText(/differs from the running app/).waitFor();
  await file.setInputFiles({name:"test.wasm",mimeType:"application/wasm",buffer:bytes});
  await setup.getByText(/Test offline reload/).click();
  await setup.getByRole("button", {name:/Add to Home Screen/}).click();
  await setup.getByRole("heading", {name:"Connect for the first launch"}).waitFor();
  await setup.getByRole("dialog").getByText(/Open the new icon online/).waitFor();
  await setup.close();
  console.log("Verified file rejection, exact build, offline player reload and installation guidance");
  const icon = await safari.newPage();
  await icon.addInitScript(standalone);
  assert.ok((await icon.goto(url)).fromServiceWorker());
  await icon.getByText("Home Screen · " + id.slice(0,8) + " · Dismiss").waitFor();
  await icon.frameLocator("iframe").locator("canvas").waitFor();
  await icon.close();
  const fresh = await browser.newContext({...phone,offline:true});
  const isolated = await fresh.newPage();
  await isolated.addInitScript(standalone);
  await assert.rejects(isolated.goto(url), /ERR_INTERNET_DISCONNECTED/);
  console.log("Prepared store launched offline. A fresh isolated store could not load the player.");
} finally {
  await browser.close();
}
