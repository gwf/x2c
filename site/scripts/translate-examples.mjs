// Generate the C and header shown alongside each complete gallery program.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../../", import.meta.url));
const compiler = path.join(root, "builds/0/x2c");
const cache = path.join(root, "builds/site/translated");
const gallery = JSON.parse(readFileSync(path.join(root, "examples/gallery.json")));
const digest = data => createHash("sha256").update(data).digest("hex");
const compilerHash = digest(readFileSync(compiler));
const inputs = new Map();

function fileHash(file) {
  if (!inputs.has(file)) {
    const full = path.resolve(root, file);
    inputs.set(file, existsSync(full) ? digest(readFileSync(full)) : null);
  }
  return inputs.get(file);
}

// The compiler writes the included files and the paths it searched. A new
// header in an earlier search directory must invalidate the preview too.
function fingerprint(stems, args) {
  const hash = createHash("sha256").update(compilerHash).update(JSON.stringify(args));
  for (const stem of stems) {
    if (!existsSync(stem + ".d")) return null;
    const records = readFileSync(stem + ".d", "utf8").trimEnd().split("\n");
    for (const record of records) {
      const words = record.slice(record.indexOf(": ") + 2)
        .match(/(?:\\.|[^\s\\])+/g) ?? [];
      for (const word of words) {
        const file = word.replace(/\\(.)|\$\$/g, (_, escaped) => escaped ?? "$");
        hash.update(JSON.stringify([file, fileHash(file)]));
      }
    }
  }
  return hash.digest("hex");
}

function packageIncludes(source) {
  const pkg = source.split("/")[1];
  if (!source.startsWith("packages/") || !["x2cui", "raylib"].includes(pkg))
    return [];
  const dir = path.join("packages", pkg);
  const include = path.join(dir, "deps/include");
  if (!existsSync(path.join(root, include)))
    execFileSync("make", ["-C", dir, "prepare"], { cwd: root, stdio: "inherit" });
  return ["-I", include];
}

let rebuilt = 0;
for (const entry of gallery) {
  if (entry.language) continue;
  const source = entry.source ?? `examples/${entry.example}.x`;
  const out = path.join(cache, source.slice(0, -2));
  const flags = path.join(root, source.slice(0, -2) + ".flags");
  const extra = existsSync(flags)
    ? readFileSync(flags, "utf8").trim().split(/\s+/).filter(Boolean) : [];
  const args = ["translate", "--plain", "-q", "--no-phony-deps", "--dep-target",
    "preview", "--package-dir", "packages", ...packageIncludes(source),
    "--out-dir", out, ...extra, source];
  const stems = [...extra, source].filter(arg => arg.endsWith(".x"))
    .map(input => path.join(out, path.basename(input, ".x")));
  const stamp = path.join(out, "preview.sha256");
  if (existsSync(stamp) && stems.every(stem =>
      existsSync(stem + ".c") && existsSync(stem + ".h")) &&
      fingerprint(stems, args) === readFileSync(stamp, "utf8")) continue;
  mkdirSync(out, { recursive: true });
  execFileSync(compiler, args, { cwd: root, stdio: "inherit" });
  writeFileSync(stamp, fingerprint(stems, args));
  rebuilt++;
}
console.log(`Gallery C previews: ${rebuilt} rebuilt.`);
