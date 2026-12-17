// Optional check of a local editor with the x2cui SDK. Requires unzip.
import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {createServer} from "node:http";
import {mkdtempSync, readFileSync, rmSync} from "node:fs";
import {chromium} from "playwright";

const work = mkdtempSync("/tmp/x2c-web-app.");
const browser = await chromium.launch();
const types = {"index.html":"text/html", "app.webmanifest":"application/manifest+json",
  "icon-192.png":"image/png", "icon-512.png":"image/png", "worker.js":"text/javascript"};
let version = "one", broken = false;
const server = createServer((req, res) => {
  const [, folder, file] = req.url.split("/");
  const name = file || "index.html";
  if (!["first", "second"].includes(folder) || !Object.hasOwn(types, name))
    return res.writeHead(404).end();
  const bytes = readFileSync(work + "/" + (folder === "first" ? version : "one") + "/" + name);
  res.writeHead(200, {"Content-Type":types[name], "Cache-Control":"no-store"});
  res.end(broken && name === "index.html" ? "Incomplete upload" : bytes);
});
try {
  await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
  const origin = "http://127.0.0.1:" + server.address().port;
  const editor = await browser.newPage();
  await editor.goto(new URL("try/?example=x2cui/pocket-counter", process.argv[2]).href);
  const save = editor.locator("#export-web");
  assert.ok(await save.isDisabled());
  await editor.click("#compile");
  await editor.locator("#run").waitFor();
  assert.ok(await save.isEnabled(), await editor.textContent("#status"));

  const requests = [];
  editor.on("request", r => requests.push(r.url()));
  for (const [dir, title] of [["one", "Pocket Counter"], ["two", "Count & <repeat>"]]) {
    if (dir === "two") {
      const source = await editor.inputValue("#source");
      await editor.fill("#source", source.replace("count++;", "count += 5;"));
      assert.ok(await save.isDisabled());
      await editor.click("#compile");
      await editor.locator("#run").waitFor();
    }
    requests.length = 0;
    await save.click();
    const field = editor.locator("#web-name");
    assert.equal(await field.inputValue(), "Pocket Counter");
    await field.fill(title);
    const [zip] = await Promise.all([editor.waitForEvent("download"), editor.click("#web-download")]);
    assert.equal(zip.suggestedFilename(), "pocket-counter.zip");
    const path = work + "/" + dir;
    await zip.saveAs(path + ".zip");
    execFileSync("unzip", ["-q", path + ".zip", "-d", path]);
    const manifest = JSON.parse(readFileSync(path + "/app.webmanifest"));
    assert.equal(manifest.name, title);
    assert.equal(manifest.display, "standalone");
    assert.equal(manifest.scope, "./");
    assert.equal(manifest.start_url, "./");
    assert.ok(requests.every(url => url.includes("/try/ui/")));
  }
  await editor.close();

  const context = await browser.newContext({isMobile:true, hasTouch:true, viewport:{width:390, height:844}});
  async function open(folder, title, offline = false) {
    await context.setOffline(offline);
    const page = await context.newPage();
    const response = await page.goto(origin + "/" + folder + "/");
    if (offline) assert.ok(response.fromServiceWorker());
    await page.locator("#offline").filter({hasText:"Ready offline"}).waitFor();
    await page.waitForFunction(() => document.querySelector("canvas")?.height > 150);
    // SDL sets the window title from App.open. The manifest names the icon.
    assert.equal(await page.evaluate(async () =>
      (await (await fetch("./app.webmanifest")).json()).name), title);
    assert.equal(await page.textContent("#status"), "");
    return page;
  }
  async function tap(page, expected) {
    await page.locator("canvas").tap({position:{x:85, y:185}});
    // Wait for the actual commit so that a slow write cannot race closing the page.
    await page.waitForFunction(async n => {
      const name = "/x2c-" + encodeURIComponent(location.pathname);
      const db = await new Promise((resolve, reject) => {
        const r = indexedDB.open(name);
        r.onsuccess = () => resolve(r.result);
        r.onerror = () => reject(r.error);
      });
      const row = db.transaction("FILE_DATA").objectStore("FILE_DATA").get(name + "/count.txt");
      db.close();
      return new Promise(resolve => {
        row.onsuccess = () => resolve(new TextDecoder().decode(row.result?.contents) === String(n));
      });
    }, expected);
  }
  const title = "Pocket Counter";
  const first = await open("first", title);
  const client = await context.newCDPSession(first);
  assert.deepEqual((await client.send("Page.getInstallabilityErrors")).installabilityErrors, []);
  await tap(first, 1);
  await tap(first, 2);
  const second = await open("second", title);
  await tap(second, 1);
  await second.close();
  version = "two";
  broken = true;
  async function update(page) {
    return page.evaluate(async () => {
      const reg = await navigator.serviceWorker.ready;
      await reg.update();
      const next = reg.installing;
      if (!next) return reg.waiting?.state ?? "redundant";
      return new Promise(resolve => next.addEventListener("statechange", () => {
        if (["activated", "redundant"].includes(next.state)) resolve(next.state);
      }));
    });
  }
  assert.equal(await update(first), "redundant");
  await first.close();
  const retained = await open("first", title, true);
  await tap(retained, 3);
  broken = false;
  await context.setOffline(false);
  assert.equal(await update(retained), "activated");
  await retained.locator("#offline").filter({hasText:"Update ready"}).waitFor();
  await retained.close();
  const updated = await open("first", "Count & <repeat>", true);
  await tap(updated, 8);
  await tap(await open("second", title, true), 2);
  console.log("Export, installability, offline restart, file isolation and incomplete and complete updates passed");
} finally {
  await browser.close();
  server.close();
  rmSync(work, {recursive:true, force:true});
}
