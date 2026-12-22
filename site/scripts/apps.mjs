import { readFileSync } from "node:fs";

const root = new URL("../../", import.meta.url);
const labels = JSON.parse(readFileSync(new URL("examples/ide/app/labels.json", root)));
const nature = readFileSync(new URL("examples/manifest.txt", root), "utf8")
  .split("\n").filter(line => line.startsWith("cbn/")).map(line => line.split("|")[0]);
const titles = { gallery: "x2c component gallery", stress: "x2c stress test", ...labels };
export const apps = ["orders", "mail", "todo", "counter", "gallery", "stress", ...nature]
  .map(program => {
    const name = program.split("/").pop();
    const source = program === name ? `packages/x2cui/examples/${name}.x` : `examples/${program}.x`;
    return { program, name, source, title: titles[name] };
  });
