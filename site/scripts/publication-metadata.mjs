import { absoluteSiteUrl, socialImagePath } from "../site-config.mjs";

export function escapeAttribute(value) {
  return value
    .replaceAll("&", "&amp;")
    .replaceAll('"', "&quot;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;");
}

export function indexedMetadata(title, description, canonical) {
  const escapedTitle = escapeAttribute(title);
  const escapedDescription = escapeAttribute(description);
  const escapedCanonical = escapeAttribute(canonical);
  const image = escapeAttribute(absoluteSiteUrl(socialImagePath));

  return [
    "        <!-- x2c publication metadata -->",
    `        <link rel="canonical" href="${escapedCanonical}">`,
    "        <meta property=\"og:type\" content=\"website\">",
    `        <meta property="og:title" content="${escapedTitle}">`,
    `        <meta property="og:description" content="${escapedDescription}">`,
    `        <meta property="og:url" content="${escapedCanonical}">`,
    `        <meta property="og:image" content="${image}">`,
    "        <meta property=\"og:image:width\" content=\"1200\">",
    "        <meta property=\"og:image:height\" content=\"630\">",
    "        <meta name=\"twitter:card\" content=\"summary_large_image\">",
    `        <meta name="twitter:title" content="${escapedTitle}">`,
    "        <meta name=\"twitter:description\" " +
      `content="${escapedDescription}">`,
    `        <meta name="twitter:image" content="${image}">`
  ].join("\n");
}
