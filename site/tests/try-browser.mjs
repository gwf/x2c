// Optional Wave 7 check against a local build with X2C_TRY_DIR.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { chromium } from "playwright";

const examples = new URL("../../examples/", import.meta.url);
const read = path => readFileSync(new URL(path, examples), "utf8");
const expected = new Map(read("manifest.txt").split("\n")
  .map(line => line.split("|")).map(row => [row[0], row[4]]));
const browser = await chromium.launch();
try {
  const page = await browser.newPage();
  const requests = [];
  page.on("request", request => {
    if (/compiler\.wasm|translate\.mjs|sysroot\.gz|\/clang\//.test(request.url()))
      requests.push(request.url());
  });
  await page.goto(new URL("try/", process.argv[2]).href);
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
  const items = await sample.locator("option").evaluateAll(options =>
    options.map(option => [option.value, option.dataset.id]));
  assert.ok(items.some(([, id]) => id === "magic/fields"));
  assert.deepEqual(requests, []);
  await action("go", /^Generated C/);
  await action("compile", /^Ready to run.*Reused C/);
  await action("run", /^Exit 0.*Reused executable/);
  assert.equal(await output.textContent(), read(expected.get("magic/fields")));
  for (const [path, id] of items) {
    if (id === "lisp") continue;
    await sample.selectOption(path);
    await action("all", /^Exit 0.*Translate.*Compile.*Link.*Run /);
    assert.equal(await output.textContent(), read(expected.get(id)), id);
  }
  console.log(`${items.length - 1} editable examples matched expected output`);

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
} finally {
  await browser.close();
}
