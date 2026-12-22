export const productionSiteUrl = "https://x2c-lang.dev";
const DEFAULT_SITE_BASE = "/";
const requestedSiteBase = process.env.SITE_BASE || DEFAULT_SITE_BASE;

export const siteUrl = new URL(
  process.env.SITE_URL || productionSiteUrl
).origin;
export const siteBase = requestedSiteBase === "/"
  ? "/"
  : `/${requestedSiteBase.replace(/^\/+|\/+$/g, "")}`;
export const sitePrefix = siteBase === "/" ? "" : siteBase;
export const socialImagePath = "/x2c-social.png";

export const unindexedHtmlFiles = new Set([
  "404.html",
  "app/index.html",
  "flight/index.html",
  "try/app/index.html",
  "examples/programs/index.html",
  "examples/love/index.html",
  "examples/power/index.html",
  "examples/magic/index.html",
  "examples/essentials/index.html",
  "examples/language/index.html",
  "examples/from-c/viewer/index.html",
  "docs/404.html",
  "docs/print.html",
  "docs/toc.html"
]);

export function sitePath(pathname = "/") {
  const absolutePath = pathname.startsWith("/")
    ? pathname
    : `/${pathname}`;

  return `${sitePrefix}${absolutePath}`;
}

export function absoluteSiteUrl(pathname = "/") {
  return new URL(sitePath(pathname), `${siteUrl}/`).href;
}

export function htmlFileRoute(relativeFile) {
  const portableFile = relativeFile.replaceAll("\\", "/");

  if (portableFile === "index.html") return "/";
  if (portableFile.endsWith("/index.html")) {
    return `/${portableFile.slice(0, -"index.html".length)}`;
  }

  return `/${portableFile}`;
}

export function isIndexedHtmlFile(relativeFile) {
  const portableFile = relativeFile.replaceAll("\\", "/");
  return portableFile.endsWith(".html") &&
    !portableFile.startsWith("demos/") &&
    !portableFile.startsWith("secret/") &&
    !portableFile.startsWith("examples/run/") &&
    !unindexedHtmlFiles.has(portableFile);
}
