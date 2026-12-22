// Build the same standalone programs used by the package's web preview.
import { apps } from "./apps.mjs";
import { spawnSync } from "node:child_process";
import { copyFile, mkdir, readFile, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";

import { absoluteSiteUrl } from "../site-config.mjs";
import { indexedMetadata } from "./publication-metadata.mjs";

const root = new URL("../../", import.meta.url);
const web = new URL("packages/x2cui/builds/web/", root);
const output = new URL("site/dist/demos/", root);

function make(args) {
  const result = spawnSync("make", args, {
    cwd: fileURLToPath(root), stdio: "inherit"
  });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`CUI demos: make ${args.join(" ")} failed`);
}

if (process.argv[2] === "compile") {
  make(["wasm-runtime"]);
  make(["-C", "packages/x2cui", "-f", "Makefile", "-f", "../../examples/cbn/web.mk",
    "builds/web/index.html", ...apps.filter(app => app.program === app.name)
      .map(app => `builds/web/${app.name}.js`), "cbn-web"]);
} else if (process.argv[2] === "install") {
  const shell = await readFile(new URL("index.html", web), "utf8");
  for (const { name, program, title } of apps) {
    const directory = new URL(`../examples/run/${name}/`, output);
    const command = program !== name ? "" : ["gallery", "stress"].includes(name)
      ? `make -C packages/x2cui run-${name}`
      : `make -C packages/x2cui builds/${name} &amp;&amp; packages/x2cui/builds/${name}`;
    await mkdir(directory, { recursive: true });
    await writeFile(new URL("index.html", directory), shell
      .replace(/<title>.*?<\/title>/, `<title>${title}</title>`)
      .replace("<body>", `<body data-program="${name}" data-command="${command}" data-preview="../../posters/${name}.png">`));
    for (const suffix of ["js", "wasm"])
      await copyFile(new URL(`${program}.${suffix}`, web), new URL(`${name}.${suffix}`, directory));
  }
  // The gallery app sits under the gallery's pages, which embed it with
  // `?page=NAME`; the stress test has the route to itself.
  for (const [program, route, title, description] of [
    ["gallery", "gallery/app", "x2c component gallery", "Explore controls and instruments drawn by x2cui in WebGL 2."],
    ["stress", "stress", "x2c stress test", "Change the drawing workload and measure frame timing in your browser."]
  ]) {
    const directory = new URL(`${route}/`, output);
    const preview = `${"../".repeat(route.split("/").length)}${program}.png`;
    await mkdir(directory, { recursive: true });
    await writeFile(new URL("index.html", directory), shell
      .replace(/<title>.*?<\/title>/, `<title>${title}</title>`)
      .replace('<meta name="robots" content="noindex">',
        `<meta name="description" content="${description}">\n` +
        indexedMetadata(title, description, absoluteSiteUrl(`/demos/${route}/`)))
      .replace("<body>", `<body data-program="${program}" data-preview="${preview}">`));
    for (const suffix of ["js", "wasm"])
      await copyFile(new URL(`${program}.${suffix}`, web),
        new URL(`${program}.${suffix}`, directory));
  }
} else {
  throw new Error("Usage: node scripts/app-programs.mjs compile|install");
}
