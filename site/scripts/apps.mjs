import { readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const root = import.meta.env ? import.meta.env.X2C_REPOSITORY_ROOT
  : fileURLToPath(new URL("../../", import.meta.url));
const labels = JSON.parse(readFileSync(join(root, "examples/ide/app/labels.json")));
const nature = readFileSync(join(root, "examples/manifest.txt"), "utf8")
  .split("\n").filter(line => line.startsWith("cbn/")).map(line => line.split("|"));
const titles = { gallery: "x2c component gallery", stress: "x2c stress test", ...labels };
export const apps = ["orders", "mail", "todo", "counter", "gallery", "stress", ...nature.map(row => row[0])]
  .map(program => {
    const name = program.split("/").pop();
    const source = program === name ? `packages/x2cui/examples/${name}.x` : `examples/${program}.x`;
    return { program, name, source, title: titles[name], note: nature.find(row => row[0] === program)?.[5] };
  });
