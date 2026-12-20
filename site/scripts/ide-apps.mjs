// Build with the same Wasm compiler, headers and linker as the IDE. Each
// edited link names a base source and the exact digest it must reproduce.
import {existsSync, readFileSync as read, writeFileSync} from "node:fs";
import {join} from "node:path";
import {pathToFileURL} from "node:url";
import {gunzipSync, gzipSync} from "node:zlib";
import {unescape} from "html-escaper";
import sharp from "sharp";
import {destination, finalizeDestination} from "../release-destination.mjs";
import {writeApp} from "../../tools/app-package/home-screen/package.mjs";

const target = process.argv[2];
if (!existsSync(join(target, "ui/host.mjs"))) process.exit(0);
const sdk = path => pathToFileURL(join(process.env.X2C_TRY_DIR, path)).href;
const {translate} = await import(sdk("translate.mjs"));
const {prepareUI} = await import(sdk("ui/toolchain.mjs"));
const {asm, offset} = JSON.parse(gunzipSync(read(join(target, "ui/libraries.gz"))));
const app = join(target, "app");
const image = {src:"app-icon.png", sizes:"180x180", type:"image/png"};
const assets = {
  "index.html":Buffer.from(finalizeDestination(read("examples/ide/app/index.html", "utf8"))),
  "host.mjs":read(join(target, "ui/host.mjs")),
  "bindings.json":Buffer.from(JSON.stringify({asm, offset})),
  "notices.txt":read(join(target, "ui/notices.txt")),
  [image.src]:await sharp("examples/ide/app/icon.svg").removeAlpha().png().toBuffer()
};
// Keep the old player and its offline scope for existing links and icons.
// Only the small player shell is repeated. Both use the same SDK and builds.
const player = 'const labels = ' + read("examples/ide/app/labels.json") +
               ";\n" + read("examples/ide/app/player.js");
async function packagePlayer(output, root, entry = "openBuild().catch(fail);\n") {
  const prefix = `"use strict";\nconst ide = new URL("${root}", location.href);\n`;
  await writeApp(output, {...assets, "player.js":Buffer.from(prefix + player + entry)},
                 {name:"x2c", icons:[image]}, {dynamicManifest:true});
}
await packagePlayer(app, "../");
await packagePlayer(join(target, "../app"), "../try/");
if (destination.staging)
  await packagePlayer(join(target, "../flight"), "../try/", read("examples/ide/app/flight.js", "utf8"));

const fetch = globalThis.fetch;
globalThis.fetch = (url, ...args) => url.protocol === "file:"
  ? Promise.resolve(new Response(read(url))) : fetch(url, ...args);
const compile = await prepareUI();
// Read the exact path/source pairs shipped to the IDE, including new demos.
const html = read(join(target, "index.html"), "utf8");
const programs = JSON.parse(unescape(html.match(/data-programs="([^"]*)"/)[1]));
for (let i = 0; i < programs.length; i += 2) {
  const input = programs[i], source = programs[i + 1];
  const {name, c, h, error} = await translate({input, source, ui:true, packaged:true, host:sdk("project.mjs")});
  if (error) throw Error(error);
  const {binary} = compile({[name+".c"]:c, [name+".h"]:h}, [name+".c"], false, () => {}, true);
  writeFileSync(join(app, name + ".json"), JSON.stringify({input, source}));
  writeFileSync(join(app, name + ".wasm.gz"), gzipSync(binary));
}
