// Hash the final HTML after publication metadata and the compressed LLVM
// loader have been written. The catalog sources are already in index.html.
import {existsSync, readFileSync, readdirSync, writeFileSync} from "node:fs";
import {join} from "node:path";
import {workerScript} from "../../tools/app-package/home-screen/bundle.mjs";

export async function packageIDE(site) {
  const root = join(site, "try");
  if (!existsSync(join(root, "ui/host.mjs"))) return;
  const names = [
    "index.html", "ide.webmanifest", "ide.js", "ide.wasm", "compiler.mjs", "webmcp.mjs", "components.mjs", "expand.mjs",
    "compiler.wasm", "translate.mjs", "execute.mjs", "project.mjs", "engine.mjs",
    "interfaces.gz", "sysroot.gz", "ui/host.mjs", "ui/inspect.mjs", "ui/toolchain.mjs", "ui/headers.gz",
    "ui/interfaces.gz", "ui/libraries.gz", "ui/helper.gz", "../apple-touch-icon.png",
    "../x2c-naked.svg"
  ];
  for (const path of readdirSync(join(root, "clang"))) names.push("clang/" + path);
  // Astro emits the IDE script, layout styles and their shared chunks here.
  for (const path of readdirSync(join(site, "assets")))
    if (/\.(js|css)$/.test(path)) names.push("../assets/" + path);
  const files = Object.fromEntries(names.map(name => [name, readFileSync(join(root, name))]));
  const worker = readFileSync(new URL("../../tools/app-package/home-screen/worker.js", import.meta.url), "utf8");
  const verify = readFileSync(new URL("../../examples/ide/offline.js", import.meta.url), "utf8");
  writeFileSync(join(root, "offline.js"), await workerScript(files, worker + "\n" + verify));
}
