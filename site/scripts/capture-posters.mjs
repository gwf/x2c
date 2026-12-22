// Run by hand against a complete site build.
import { mkdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";
import { apps } from "./apps.mjs";

const site = new URL(process.argv[2]);
const posters = new URL("../public/examples/posters/", import.meta.url);
await mkdir(posters, { recursive: true });
const browser = await chromium.launch({ args: ["--enable-unsafe-swiftshader"] });
try {
  for (const { name } of apps) {
    const page = await browser.newPage({ viewport: { width: 960, height: 600 } });
    const wasm = page.waitForResponse(response => response.url().endsWith(`/${name}.wasm`));
    await page.goto(new URL(`examples/run/${name}/`, site).href);
    if (!(await wasm).ok()) throw new Error(`Failed to load ${name}.wasm`);
    await page.locator("#notice").waitFor({ state: "hidden" });
    await page.waitForTimeout(2000);
    const path = fileURLToPath(new URL(`${name}.png`, posters));
    const image = await page.screenshot({ path });
    console.log(name, image.length);
    await page.close();
  }
} finally {
  await browser.close();
}
