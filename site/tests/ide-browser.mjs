// Optional end-to-end check of the x2cui canvas and real compiler workers.
import assert from "node:assert/strict";
import { chromium } from "playwright";

const browser = await chromium.launch();
try {
  const page = await browser.newPage({viewport:{width:1280, height:800}});
  const workers = [];
  page.on("worker", worker => workers.push(worker.url()));
  // Observe the existing protocol without adding a test API to the application.
  await page.addInitScript(() => {
    window.runs = [];
    window.builds = 0;
    window.errors = [];
    window.Worker = class extends Worker {
      postMessage(data, ...args) {
        if (data.source !== undefined) builds++;
        if (data.module) runs.push({text:""});
        super.postMessage(data, ...args);
      }
      constructor(...args) {
        super(...args);
        this.addEventListener("message", ({data}) => {
          if (data.error) errors.push(data.error);
          if (data.stdout) runs.at(-1).text += data.stdout;
          if (data.code !== undefined) runs.at(-1).exit = data.code;
        });
      }
    };
  });
  await page.goto(new URL("try/", process.argv[2]).href);
  await page.locator("#notice").waitFor({state:"hidden"});
  // Run is in the upper right. Wait for the first frame to lay out the controls.
  await page.waitForTimeout(500);
  assert.deepEqual(workers, []);
  const click = async (x, y) => {
    await page.mouse.click(x, y, {delay:100});
    await page.waitForTimeout(250);
  };
  const play = () => click(1235, 26);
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
  const original = "v = 1\nv = 2\nv = 3\n";
  await run(0, original);
  await run(1, original);
  assert.equal(await page.evaluate(() => builds), 1);
  await edit("int main(void) { return 1 }");
  await play();
  await page.waitForFunction(() => errors.length);
  assert.match(await page.evaluate(() => errors[0]), /foreach\.x:1:/);
  await edit('int main(void) { puts("edited"); }');
  await run(2, "edited\n");
  await click(128, 208);
  await click(128, 136);
  await run(3, "edited\n");
  await edit("int main(void) { for (;;) {} }");
  await play();
  await page.waitForFunction(() => runs.length === 5);
  await play();
  await click(1140, 26);
  await run(5, original);
  await page.getByRole("link", {name:"Classic editor"}).click();
  await page.locator("#sample").waitFor();
  assert.ok(page.url().includes("/try/classic/"));
  console.log("IDE run, reuse, error recovery, edits, switch, Stop, restore and classic route passed");
} finally {
  await browser.close();
}
