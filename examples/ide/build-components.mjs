// Package only named examples from the x2cui scene registry. Scene bodies
// are excerpts, so retain provenance and flag references to shared state.
import {readFileSync, readdirSync, writeFileSync} from "node:fs";
const root = new URL("../../packages/x2cui/examples/scenes/", import.meta.url);
const components = {};
for (const file of readdirSync(root).filter(f => f.endsWith(".x")).sort()) {
  const source = readFileSync(new URL(file, root), "utf8");
  const scenes = new Map(Array.from(source.matchAll(
    /^static void (scene_\w+)\(Ui ui\) \{\n([\s\S]*?)^\}/gm),
    ([,name,body]) => [name,body.replace(/^  /gm,"").trim()]));
  for (const [,name,fn] of source.matchAll(/\{\s*"(\w+)",\s*(scene_\w+)\s*\}/g)) {
    if (!scenes.has(fn)) throw Error("Missing scene " + fn);
    components[name] = {category:file.slice(0,-2), source:"scenes/" + file,
      example:scenes.get(fn)};
  }
}
// The registry also names C begin calls. Prefer the spelling a developer
// can use in x2c when the scene demonstrates that block.
for (const [key,entry] of Object.entries(components)) {
  const method = key.replace(/_(begin|scope)$/, "");
  if (method !== key && !components[method] && entry.example.includes("ui."+method+" (")) {
    components[method] = entry;
    delete components[key];
  }
}
if (!components.inspector || !components.button) throw Error("Incomplete component index");
writeFileSync(process.argv[2], "export default " + JSON.stringify(components) + ";\n");
