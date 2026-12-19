// Optional check against a local build with X2C_TRY_DIR.
// Append --webkit to use a Memory64-capable Playwright WebKit build.
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { chromium, webkit } from "playwright";

const examples = new URL("../../examples/", import.meta.url);
const read = path => readFileSync(new URL(path, examples), "utf8");
const expected = new Map(read("manifest.txt").split("\n")
  .map(line => line.split("|")).map(row => [row[0], row[4]]));
const browser = await (process.argv[3] === "--webkit" ? webkit : chromium).launch();
try {
  const page = await browser.newPage();
  const requests = [];
  const toolRequests = () => requests.filter(url => /\/clang\/|\/sysroot\.gz$/.test(url)).length;
  page.on("request", request => {
    if (/compiler\.wasm|translate\.mjs|execute\.mjs|interfaces\.gz|sysroot\.gz|\/clang\/|\/try\/ui\//.test(request.url()))
      requests.push(request.url());
  });
  await page.goto(new URL("try/classic/", process.argv[2]).href);
  const sample = page.locator("#sample");
  const source = page.locator("#source");
  const status = page.locator("#status");
  const output = page.locator("#output");
  const button = id => page.locator("#" + id);
  const action = async (id, pattern) => {
    await button(id).click();
    await button("run").waitFor();
    assert.match(await status.textContent(), pattern, (await output.textContent()).slice(0, 200));
  };
  async function generated() {
    await button("c").click();
    const c = await output.textContent();
    await button("h").click();
    return [c, await output.textContent()];
  }
  const items = await sample.locator("option:not([data-ui])").evaluateAll(options =>
    options.map(option => [option.value, option.dataset.id]));
  assert.ok(items.some(([, id]) => id === "magic/fields"));
  assert.deepEqual(requests, []);
  const translators = [];
  page.on("worker", worker => {
    if (worker.url().endsWith("/translate.mjs")) translators.push(worker);
  });
  const initial = await source.inputValue();
  await source.fill('int main(void) { List a = %(1 2); return 0; }');
  await action("go", /^Generated C/);
  assert.equal(toolRequests(), 0);
  // Keep the same compiler across edits. Changing the declaration must
  // remove the old name, even when the source length stays the same.
  for (const name of ["first", "other"]) {
    await source.fill(`int ${name}(void) { return 3; }\nint main(void) { return ${name}() - 3; }`);
    await action("go", /^Generated C/);
    const [, header] = await generated();
    assert.ok(header.includes(name + "(void)"));
    assert.ok(!header.includes((name === "first" ? "other" : "first") + "(void)"));
  }
  assert.equal(toolRequests(), 0);
  await source.fill('int main(void) { puts("edited"); return 0; }');
  await action("run", /^Exit 0.*Translate.*Compile.*Link/);
  assert.equal(await output.textContent(), "edited\n");
  assert.ok(requests.some(url => url.endsWith("/execute.mjs?console")));
  assert.equal(translators.length, 1);
  const beforeHelper = toolRequests();
  await source.fill(initial);
  await action("go", /^Generated C.*Built helper/);
  assert.ok(toolRequests() > beforeHelper);
  assert.ok(requests.some(url => url.endsWith("/try/interfaces.gz")));
  await action("compile", /^Ready to run.*Reused C/);
  await action("run", /^Exit 0.*Reused executable/);
  const fields = read(expected.get("magic/fields"));
  assert.equal(await output.textContent(), fields);
  // Exercise the suggested edit with a fresh meta helper, including on WebKit.
  await source.fill(initial.replace("int gusts;", "int wind;"));
  await action("all", /^Exit 0.*Built helper/);
  assert.equal(await output.textContent(), fields.replace("gusts", "wind"));
  await source.fill(initial);
  for (const [path, id] of items) {
    if (id === "lisp") continue;
    await sample.selectOption(path);
    await action("all", /^Exit 0.*Translate.*Compile.*Link.*Run /);
    assert.equal(await output.textContent(), read(expected.get(id)), id);
  }
  console.log(`${items.length - 1} editable examples matched expected output`);

  // A second translation must see fresh meta globals. A same-length
  // change to an owner must invalidate the helper in the same directory.
  const fixture = "../unittest/compiler-fixtures/meta-globals";
  const globals = read(fixture + ".x");
  await source.fill(globals);
  await action("run", /^Exit 0.*Built helper/);
  assert.equal(await output.textContent(), read(fixture + ".stdout"));
  const afterBuild = toolRequests();
  await action("go", /^Generated C.*Reused helper/);
  assert.equal(toolRequests(), afterBuild);
  await action("run", /^Exit 0.*Reused C/);
  assert.equal(await output.textContent(), read(fixture + ".stdout"));
  await source.fill(globals.replace("mg_counter = 10", "mg_counter = 20"));
  await action("run", /^Exit 0.*Built helper/);
  assert.ok(toolRequests() > afterBuild);
  assert.equal(await output.textContent(), "3.25 21 22 23 3.25 21 7\n");
  console.log("Fresh meta globals and same-length helper edits passed");

  await source.fill('int main(void) { puts("working"); fflush(stdout); volatile int n=1; while(n){} return 0; }');
  await button("all").click();
  await output.filter({hasText:"working"}).waitFor();
  assert.equal(await status.textContent(), "Running...");
  await action("stop", /^Stopped/);
  await button("switch").click();
  await action("all", /^Lisp session/);
  const line = page.locator("#expression");
  async function evaluate(expression, pattern) {
    await line.fill(expression);
    await line.press("Enter");
    await page.locator("#expression:enabled").waitFor();
    assert.match(await output.textContent(), pattern);
  }
  await evaluate("(defun square (x) (* x x))", /<lambda:/);
  await evaluate("(missing 1)", /error: \(unbound/);
  await evaluate("(square 7)", /\n49\n$/);
  await evaluate('(print "hello")', /\nhello\n\(\)\n$/);
  await action("run", /^Lisp session.*Reused executable/);
  await evaluate("(square 7)", /error: \(unbound/);
  await action("stop", /^Stopped/);
  assert.ok(await line.isDisabled());
  console.log("Streaming, Stop, Lisp state, error recovery and restart passed");

  assert.ok(!requests.some(url => url.includes("/try/ui/")));
  if (await button("open-ui").count()) {
    // A saved console helper must not suppress the UI import warmup.
    await sample.selectOption("examples/magic/fields.x");
    await action("go", /^Generated C.*Built helper/);
    await button("open-ui").click();
    const save = button("export");
    assert.ok(await save.isDisabled());
    const counter = await source.inputValue();
    translators.length = 0;
    assert.match(counter, /A tiny counter/);
    const downloads = () => requests.filter(url => url.endsWith("/ui/helper.gz")).length;
    assert.equal(downloads(), 0);
    const beforeTranslate = toolRequests();
    const warming = page.waitForRequest("**/ui/helper.gz");
    await source.fill(counter.replace("A tiny counter", "Browser counter")
      .replace("Add one", "Add seven")
      .replace("clicks++;", '{ clicks += 7; printf("Count %d\\n", clicks); }'));
    await warming;
    await action("go", /^Generated C.*Packaged helper.*Compiler queries [1-9]/);
    assert.equal(toolRequests(), beforeTranslate);
    assert.equal(downloads(), 1);
    assert.match(await output.textContent(), /Browser counter/);
    await action("compile", /^Ready to run.*Reused C/);
    assert.ok(toolRequests() > beforeTranslate);
    assert.equal(await page.locator("iframe").count(), 0);
    assert.ok(await save.isEnabled());
    const canvas = page.frameLocator("#screen iframe").locator("canvas");
    const drawn = () => page.waitForFunction(() =>
      document.querySelector("#screen iframe")?.contentDocument.querySelector("canvas")?.height > 150);
    async function clickCounter(expected) {
      await drawn();
      await canvas.click({position:{x:60, y:82}, delay:80});
      await button("console").click();
      await output.filter({hasText:expected}).waitFor();
      assert.equal(await output.textContent(), expected);
      await button("app").click();
    }
    await action("run", /^x2cui running.*Reused executable/);
    await clickCounter("Count 7\n");
    const before = requests.length;
    const [download] = await Promise.all([page.waitForEvent("download"), save.click()]);
    assert.equal(download.suggestedFilename(), "counter.html");
    assert.ok(requests.slice(before).every(url => url.includes("/try/ui/")));
    const dir = mkdtempSync("/tmp/x2c-export.");
    try {
      await download.saveAs(dir + "/counter.html");
      // Both runs use Chromium. The second exercises Emscripten's Safari version check.
      for (const userAgent of [undefined, "Version/27.3 Mobile/15E148 Safari/604.1"]) {
        const app = await browser.newPage({offline:true, userAgent});
        const network = [];
        app.on("request", request => {
          if (/^https?:/.test(request.url())) network.push(request.url());
        });
        await app.goto(pathToFileURL(dir + "/counter.html").href);
        await app.waitForFunction(() => document.querySelector("#status").textContent !== "Starting application...");
        assert.equal(await app.locator("#status").textContent(), "");
        await app.waitForFunction(() => document.querySelector("canvas")?.height > 150);
        await app.locator("canvas").click({position:{x:60, y:82}, delay:80});
        await app.locator("#status").filter({hasText:"Count 7"}).waitFor();
        assert.equal(await app.locator("#status").textContent(), "Count 7\n");
        assert.match(await app.locator("details").textContent(), /emscripten\/LICENSE/);
        assert.deepEqual(network, []);
        await app.close();
      }
    } finally {
      rmSync(dir, {recursive:true, force:true});
    }
    console.log("Standalone HTML started with fresh state and accepted input offline");
    await clickCounter("Count 7\nCount 14\n");
    await action("run", /^x2cui running.*Reused executable/);
    await clickCounter("Count 7\n");
    await source.fill((await source.inputValue()).replace("clicks += 7", "clicks += 9"));
    assert.ok(await save.isDisabled());
    await action("run", /^x2cui running.*Reused helper.*Compiler queries [1-9].*Compile.*Link/);
    await clickCounter("Count 9\n");
    const incremental = await generated();
    const queries = async () => Number((await status.textContent()).match(/Compiler queries (\d+)/)[1]);
    const replayed = await queries();
    // One UI worker must see declaration changes and removals, even when
    // the new text has the same length. Compare the restored unit below.
    const edited = await source.inputValue();
    // Translate and the edited Run used the first two translations.
    // Compare both outputs on the last use and after replacement at 33.
    let other;
    for (let use = 3; use <= 32; ++use) {
      const name = use % 2 ? "first" : "other";
      await source.fill(edited.replace("int main", `int ${name}(void) { return 1; }\nint main`));
      await action("go", /^Generated C.*Reused helper/);
      const files = await generated();
      if (use === 4) other = files;
      if (use === 32) assert.deepEqual(files, other);
      const [, header] = files;
      assert.ok(header.includes(name + "(void)"));
      assert.ok(!header.includes((name === "first" ? "other" : "first") + "(void)"));
    }
    await source.fill(edited);
    await action("go", /^Generated C.*Reused helper/);
    assert.deepEqual(await generated(), incremental);
    assert.equal(translators.length, 1);
    // Force a source walk for the same edit. Compare the C and header below.
    const missing = "**/ui/interfaces.gz";
    await page.route(missing, route => route.fulfill({status:404}));
    await action("all", /^x2cui running.*Built helper/);
    await page.unroute(missing);
    assert.equal(translators.length, 2);
    assert.ok(await queries() > replayed);
    assert.equal(downloads(), 1);
    await clickCounter("Count 9\n");
    assert.deepEqual(await generated(), incremental);
    await action("stop", /^Stopped/);
    assert.equal(await page.locator("#screen iframe").count(), 0);
    await button("reset").click();
    await page.route("**/ui/helper.gz", route => route.fulfill({status:404}));
    await action("go", /^Generated C.*Built helper.*Compiler queries [1-9]/);
    assert.equal(downloads(), 2);
    const remaining = await sample.locator("option[data-ui]:not(:checked)").evaluateAll(options =>
      options.map(option => option.value));
    for (const path of remaining) {
      await sample.selectOption(path);
      await action("run", /^x2cui running.*Translate.*Reused helper.*Compile.*Link.*Run /);
      await drawn();
      assert.ok(await canvas.isVisible());
    }
    await source.fill("int main(");
    assert.equal(await page.locator("#screen iframe").count(), 0);
    await action("all", /^Translation failed/);
    assert.ok((await output.textContent()).length > 0);
    assert.ok(!requests.some(url => url.endsWith("host.wasm")));
    console.log("Edited x2cui counter, input, restart, Stop, remaining UI examples and diagnostics passed");
  }
} finally {
  await browser.close();
}
