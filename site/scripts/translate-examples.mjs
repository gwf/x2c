// Generate the C and header shown alongside each complete gallery program.
import { apps } from "./apps.mjs";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  accessSync, constants, existsSync, mkdirSync, readFileSync, statSync, writeFileSync,
} from "node:fs";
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
    const stat = statSync(full, { throwIfNoEntry: false });
    let value = null;
    if (file.endsWith("/") && stat?.isDirectory()) value = stat.mtimeMs;
    else if (stat?.isFile()) value = digest(readFileSync(full));
    inputs.set(file, value);
  }
  return inputs.get(file);
}

// Match SourceView.exists for an include-search candidate.
function readableFile(file) {
  const full = path.resolve(root, file);
  if (!statSync(full, { throwIfNoEntry: false })?.isFile()) return false;
  try { accessSync(full, constants.R_OK); return true; }
  catch { return false; }
}

// The compiler writes the included files and the paths it searched. A new
// header in an earlier search directory must invalidate the preview too.
function fingerprint(stems, args) {
  const hash = createHash("sha256").update(compilerHash).update(JSON.stringify(args));
  for (const stem of stems) {
    if (!existsSync(stem + ".d")) return null;
    const records = readFileSync(stem + ".d", "utf8")
      .replaceAll("\\\n", "").trimEnd().split("\n");
    for (const record of records) {
      const words = record.slice(record.indexOf(": ") + 2)
        .match(/(?:\\.|[^\s\\])+/g) ?? [];
      for (const word of words) {
        const file = word.replace(/\\(.)|\$\$/g, (_, escaped) => escaped ?? "$");
        const value = record.startsWith("# x2c-search:")
          ? readableFile(file) : fileHash(file);
        hash.update(JSON.stringify([file, value]));
      }
    }
  }
  return hash.digest("hex");
}

const checkedPackages = new Set();
const prefixVariables = { x2cui: "CUI_PREFIX", raylib: "RAYLIB_PREFIX" };

function packageIncludes(source) {
  const [area, pkg] = source.startsWith("examples/cbn/") ? ["packages", "x2cui"] : source.split("/");
  if (area !== "packages" || !Object.hasOwn(prefixVariables, pkg)) return [];
  const dir = path.join("packages", pkg);
  if (!checkedPackages.has(pkg)) {
    execFileSync("make", ["-s", "-C", dir, "verify-pins"], { cwd: root, stdio: "inherit" });
    checkedPackages.add(pkg);
  }
  // package.mk verifies an explicit prefix, or prepares deps from its manifest.
  const prefix = process.env[prefixVariables[pkg]] || "deps";
  const flags = ["-I", path.resolve(root, dir, prefix, "include")];
  if (pkg === "x2cui")
    flags.push("--x-include-dir", path.join(dir, "src"), "--x-include-dir", path.join(dir, "examples"));
  return flags;
}

const sources = new Set(gallery.filter(entry => !entry.language)
  .map(entry => entry.source ?? `examples/${entry.example}.x`));
for (const { name, source } of apps)
  if (name !== "gallery" && name !== "stress") sources.add(source);

let rebuilt = 0;
for (const source of sources) {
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
