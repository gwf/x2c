import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync
} from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import test, { after } from "node:test";

const site = fileURLToPath(new URL("..", import.meta.url));
const emcc =
  spawnSync(process.env.WASM_CC || "emcc", ["--version"]).status === 0;

// These tests rerun compile, which removes the shared program list when it
// cannot build; restore the list the developer's tree had.
const manifest = join(site, "../builds/wasm/playground/programs.json");
const saved = existsSync(manifest) ? readFileSync(manifest) : undefined;
after(() => { if (saved) writeFileSync(manifest, saved); });

// Prepares the precompiled programs, builds the site, and returns the
// Tour redirects, complete examples, and homepage.
function render(env) {
  const prepared = spawnSync(process.execPath, [
    "scripts/playground-programs.mjs", "compile",
  ], { cwd: site, env: { ...process.env, ...env }, encoding: "utf8" });
  assert.equal(prepared.status, 0, prepared.stdout + prepared.stderr);
  // Astro renames prerendered assets from .astro into the output directory.
  const destination = mkdtempSync(join(site, ".x2c-playground-render-"));
  try {
    const result = spawnSync(process.execPath, [
      "node_modules/astro/bin/astro.mjs", "build", "--outDir", destination,
    ], {
      cwd: site, env: process.env,
      encoding: "utf8",
    });
    assert.equal(result.status, 0, result.stdout + result.stderr);
    return {
      love: readFileSync(join(destination, "tour/love/index.html"), "utf8"),
      magic: readFileSync(join(destination, "tour/magic/index.html"), "utf8"),
      power: readFileSync(join(destination, "tour/power/index.html"), "utf8"),
      oldLove: readFileSync(join(destination, "examples/love/index.html"), "utf8"),
      home: readFileSync(join(destination, "index.html"), "utf8"),
    };
  } finally {
    rmSync(destination, { recursive: true, force: true });
  }
}

test("without console binaries, the home page still links to each Tour part", () => {
  const { home, love, magic } = render({ WASM_CC: "x2c-missing-emcc" });
  for (const part of ["love", "power", "magic"])
    assert.ok(home.includes(`href="/tour/${part}/"`));
  assert.doesNotMatch(home, /data-carousel/);
  assert.match(love, /id="love-values"/);
  assert.match(magic, /packages\/autodiff\/examples\/energy-gradient.x/);
});

test("complete examples retain precompiled programs and expected output",
  { skip: !emcc && "emcc is not on PATH" }, () => {
    const { home, love, power, magic, oldLove } = render({
      PLAYGROUND_REQUIRED: "1"
    });
    assert.match(love, /data-programs="[^"]*playground\/programs\/"/);
    const examples = [...love.matchAll(
      /<script type="application\/json" data-examples>([\s\S]*?)<\//g)]
      .flatMap(match => JSON.parse(match[1]));
    const values = examples.find(example => example.id === "love/values");
    assert.equal(values.program, true);
    assert.equal(values.source, readFileSync(join(site, "../examples/love/values.x"), "utf8"));
    assert.match(values.source, /int main\(void\)/);
    assert.match(love, /data-expected-output/);
    const valuesOnHome = [...home.matchAll(
      /<script type="application\/json" data-examples>([\s\S]*?)<\//g)]
      .flatMap(match => JSON.parse(match[1]));
    assert.deepEqual(valuesOnHome.map(entry => entry.id), ["love/values", "power/classes", "magic/runtime"]);
    assert.ok(valuesOnHome.every(entry => entry.program));
    for (const app of ["hp", "counter", "lorenz"])
      assert.ok(home.includes(`data-app="${app}"`));
    assert.match(oldLove, /location.replace/);
    assert.match(oldLove, /tour\/love\//);
    for (const [html, count] of [[love, 9], [power, 7], [magic, 7]]) {
      assert.equal((html.match(/class="reading-example"/g) ?? []).length, 9);
      assert.equal((html.match(/data-examples>/g) ?? []).length, count);
    }
    assert.match(magic, /data-app="counter"/);
  });

test("deployment builds reject missing WebAssembly prerequisites", () => {
  const result = spawnSync(process.execPath, [
    "scripts/playground-programs.mjs", "compile",
  ], { cwd: site, encoding: "utf8", env: { ...process.env,
    PLAYGROUND_REQUIRED: "1", WASM_CC: "x2c-missing-emcc" } });
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /required programs unavailable/);
});
