// Build the same standalone programs used by the package's web preview.
import { apps } from "./apps.mjs";
import { spawnSync } from "node:child_process";
import { copyFile, mkdir, readFile, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";

const root = new URL("../../", import.meta.url);
const web = new URL("packages/x2cui/builds/web/", root);
const output = new URL("site/dist/examples/run/", root);

function make(args) {
  const result = spawnSync("make", args, {
    cwd: fileURLToPath(root), stdio: "inherit"
  });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`App programs: make ${args.join(" ")} failed`);
}

if (process.argv[2] === "compile") {
  make(["wasm-runtime"]);
  make(["-C", "packages/x2cui", "-f", "Makefile", "-f", "../../examples/cbn/web.mk",
    "builds/web/index.html", ...apps.filter(app => app.program === app.name)
      .map(app => `builds/web/${app.name}.js`), "cbn-web"]);
} else if (process.argv[2] === "install") {
  const shell = await readFile(new URL("index.html", web), "utf8");
  for (const { name, program, title } of apps) {
    const directory = new URL(`${name}/`, output);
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
} else {
  throw new Error("Usage: node scripts/app-programs.mjs compile|install");
}
