import type { MarkdownInstance } from "astro";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import gallery from "../../../examples/gallery.json";
import { slides, articles, playgroundExamples } from "./examples";
import { embeddedData, galleryExampleId, nativeReason } from "../../scripts/playground-examples.mjs";

type ExampleMarkdown = MarkdownInstance<Record<string, any>>;
const published = new Map(playgroundExamples.map(entry => [entry.id, entry]));
const read = (path: string) =>
  readFileSync(join(import.meta.env.X2C_REPOSITORY_ROOT, path), "utf8");

// The manifest names each example's expected stdout relative to examples/.
const manifest = read("examples/manifest.txt").split("\n")
  .filter((line) => line && !line.startsWith("#"))
  .map((line) => line.split("|"));
const expected = new Map(manifest
  .filter((row) => row[4] && row[4] !== "-")
  .map((row) => [`examples/${row[0]}.x`, `examples/${row[4]}`]));
const outputFor = (path: string, fallback?: string) => {
  const declared = expected.get(path) ?? fallback;
  if (declared) return read(declared);
  // Optional examples have checked output outside the core manifest.
  const file = path.startsWith("packages/")
    ? path.replace(/\/examples\/([^/]+)\.x$/, "/examples/expected/$1.stdout")
    : `examples/expected/${path.slice("examples/".length, -2).replaceAll("/", "-")}.stdout`;
  return existsSync(join(import.meta.env.X2C_REPOSITORY_ROOT, file)) ? read(file) : undefined;
};

const galleryEntries = gallery.flatMap((entry) => {
  if (entry.language) return [];
  const path = entry.example ? `examples/${entry.example}.x` : entry.source;
  if (!path?.endsWith(".x")) return [];
  const slide = slides.find((item) => item.file?.endsWith(`/${entry.slide}`))!;
  const id = galleryExampleId(entry)
    ?? `${slide.frontmatter.section}/${slide.frontmatter.slug}`;
  const flagFile = path.slice(0, -2) + ".flags";
  const flags = existsSync(join(import.meta.env.X2C_REPOSITORY_ROOT, flagFile))
    ? read(flagFile).trim() : "";
  const source = read(path);
  return [{
    id, section: slide.frontmatter.section, path, source,
    label: slide.frontmatter.tab
      ?? id.split("/").pop()!.replaceAll("-", " "),
    nativeReason: published.get(id)?.profile === "threads"
      ? undefined : nativeReason(entry, source),
    program: published.get(id)?.program ?? false,
    profile: published.get(id)?.profile,
    recipe: slide.frontmatter.run?.trim()
      ?? `x2c run ${flags ? flags + " " : ""}${path}`,
    output: outputFor(path), slide,
  }];
// Home slides keep their carousel order; the others follow in gallery order.
}).sort((a, b) => (a.slide.frontmatter.order ?? Number.MAX_SAFE_INTEGER)
  - (b.slide.frontmatter.order ?? Number.MAX_SAFE_INTEGER));

const recipes: Record<string, string> = {
  notes: "make -C examples/apps/notes prepare\nmake -C examples/apps/notes run",
  "literate-lisp": "./x2c run examples/programs/literate-lisp.x -- " +
    "examples/data/reference-lisp/showcase.xlisp",
};
const programEntries = articles.map((article) => {
  const page = article.frontmatter;
  const source = read(page.source);
  return {
    id: `${page.section ?? "programs"}/${page.slug}`, section: page.section ?? "programs", path: page.source,
    source,
    label: page.navTitle, program: false,
    output: outputFor(page.source, page.output), article,
    recipe: (page.run ?? recipes[page.slug]).trim(),
  };
});

// Every program on the examples page, in list order.
export const exampleEntries: {
  id: string; section: string; path: string; source: string; label: string;
  nativeReason?: string; program: boolean; output?: string;
  profile?: string;
  slide?: ExampleMarkdown;
  article?: ExampleMarkdown; recipe?: string; description?: string;
}[] = [...galleryEntries, ...programEntries];
export const tourSections = {
  essentials: "x2c essentials",
  language: "Language walkthrough",
};
export const exampleSections = ["love", "power", "magic", "packages", "programs"];

// All entry points use the same complete-example destination.
export const exampleRoute = (entry: typeof exampleEntries[number]) => entry.article
  ? `${entry.article.frontmatter.slug}/`
  : `${entry.section}/#${entry.id.replaceAll("/", "-")}`;
export const exampleRoutes = {
  ...Object.fromEntries(exampleEntries.map(entry => [entry.id, exampleRoute(entry)])),
  "tours/essentials": "essentials/",
  "tours/language": "language/",
};

// Only the optional web SDK supplies the package and its runtime.
const uiNames = process.env.X2C_TRY_DIR && existsSync(join(process.env.X2C_TRY_DIR, "ui", "host.mjs"))
  ? ["counter", "orders", "mail", "todo", "particle-studio"] : [];
export const uiPrograms = uiNames.map(name => {
  const path = `packages/x2cui/examples/${name}.x`;
  const article = exampleEntries.find(entry => entry.path === path);
  return {path, id:`x2cui/${name}`, source:article?.source ?? read(path),
    link:article ? `${import.meta.env.BASE_URL}examples/${exampleRoute(article)}` : ""};
});

// Preserve the order of the standalone CBN programs in the examples manifest.
export const cbnPrograms = uiNames.length ? manifest
  .filter(([name]) => name.startsWith("cbn/"))
  .map(([name]) => {
    const path = `examples/${name}.x`;
    return {path, source:read(path)};
  }) : [];

// Console examples use one translation unit with no input files or threads.
export const editable = (entry: typeof exampleEntries[number]) =>
  Boolean(process.env.X2C_TRY_DIR) && entry.program && !entry.nativeReason &&
  entry.profile !== "threads" && embeddedData(entry.source).length === 0;
