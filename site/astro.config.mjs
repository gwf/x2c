import { defineConfig } from "astro/config";
import { satteri } from "@astrojs/markdown-satteri";
import { join } from "node:path";
import { gzipSync } from "node:zlib";
import { cpSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { execFileSync } from "node:child_process";

import { siteBase, siteUrl } from "./site-config.mjs";
import {
  x2cDarkTheme,
  x2cLang,
  x2cLispLang
} from "./shiki-x2c.mjs";
import { wordmark } from "./wordmark.mjs";
import { x2cExcerpt } from "./x2c-excerpt.mjs";

// docs/book.toml hides "~" lines from the reader while
// tools/check-doc-examples still compiles them. Markdown pages moved from
// the book carry those lines, so drop them here for the same reason. No
// hand-written C on this site starts a line with "~".
const hiddenLines = {
  name: "x2c-hidden-lines",
  preprocess(code) {
    if (this.options.lang !== "x2c" &&
        this.options.lang !== "x2c,ignore") return code;
    return x2cExcerpt(code);
  }
};

const docsDevOrigin = process.env.X2C_DOCS_DEV_ORIGIN;
const docsDevPath = "/docs";
const docsDevProxy = docsDevOrigin
  ? {
      [docsDevPath]: {
        target: docsDevOrigin,
        changeOrigin: true,
        ws: true,
        rewrite: (pathname) => pathname.slice(docsDevPath.length) || "/"
      },
      "/__livereload": {
        target: docsDevOrigin,
        changeOrigin: true,
        ws: true
      }
    }
  : undefined;

const translateExamples = () => {
  const script = fileURLToPath(new URL("./scripts/translate-examples.mjs", import.meta.url));
  execFileSync(process.execPath, [script], { stdio: "inherit" });
};

// The local preview and the website-only staging build opt in to the
// experimental toolchain.
const tryDir = process.env.X2C_TRY_DIR;
export default defineConfig({
  integrations: [{
    name: "x2c-generated-examples",
    hooks: { "astro:build:start": translateExamples, "astro:server:setup": translateExamples },
  }, tryDir && {
    name: "x2c-try",
    hooks: {
      "astro:config:setup"({ injectRoute }) {
        injectRoute({
          pattern: "/try",
          entrypoint: fileURLToPath(new URL("./src/components/Ide.astro", import.meta.url))
        });
        injectRoute({
          pattern: "/try/classic",
          entrypoint: fileURLToPath(new URL("./src/components/Try.astro", import.meta.url))
        });
      },
      "astro:build:done"({ dir }) {
        const target = new URL("try/", dir);
        const core = join(tryDir, "clang/llvm.core.wasm");
        cpSync(tryDir, target, { recursive: true, filter: path => path !== core });

        execFileSync("make", ["-C", "packages/x2cui", "-f", "Makefile",
          "-f", "../../examples/ide/build.mk", "ide", "PUBLIC=" + fileURLToPath(dir)],
          { cwd: new URL("../", import.meta.url), stdio: "inherit" });

        execFileSync(process.execPath, ["site/scripts/ide-apps.mjs", fileURLToPath(target)],
          { cwd: new URL("../", import.meta.url), stdio: "inherit" });

        // Keep the LLVM module below the staging Git blob upload limit.
        const bundle = new URL("clang/bundle.js", target);
        const loader = readFileSync(bundle, "utf8");
        const request = 'fetch3(new URL("./llvm.core.wasm", import.meta.url))';
        if (!loader.includes(request)) throw new Error("Unexpected YoWASP LLVM loader");
        writeFileSync(new URL("clang/llvm.core.wasm.gz", target), gzipSync(readFileSync(core)));
        writeFileSync(bundle, loader.replace(request,
          'fetch3(new URL("./llvm.core.wasm.gz", import.meta.url)).then(r => new Response(' +
          'r.body.pipeThrough(new DecompressionStream("gzip")), {headers: {"Content-Type": "application/wasm"}}))'));
      }
    }
  }].filter(Boolean),
  site: siteUrl,
  base: siteBase,
  output: "static",
  trailingSlash: "always",
  build: {
    assets: "assets"
  },
  vite: {
    worker: {
      rolldownOptions: {
        output: { entryFileNames: "workers/[name]-[hash].js" }
      }
    },
    plugins: process.env.PLAYGROUND_THREADS === "1" ? [{
      name: "x2c-threaded-playground-headers",
      configureServer(server) {
        server.middlewares.use((request, response, next) => {
          response.setHeader("Cross-Origin-Opener-Policy", "same-origin");
          response.setHeader("Cross-Origin-Embedder-Policy", "require-corp");
          next();
        });
      }
    }] : [],
    define: {
      "import.meta.env.X2C_REPOSITORY_ROOT": JSON.stringify(
        fileURLToPath(new URL("..", import.meta.url))
      )
    },
    server: {
      proxy: docsDevProxy,
      fs: {
        allow: [
          fileURLToPath(new URL(".", import.meta.url)),
          fileURLToPath(new URL("../builds/wasm/playground", import.meta.url))
        ]
      },
      watch: {
        usePolling: true,
        interval: 100
      }
    }
  },
  markdown: {
    processor: satteri({ mdastPlugins: [wordmark] }),
    shikiConfig: {
      theme: x2cDarkTheme,
      langs: [x2cLang, x2cLispLang],
      langAlias: { xlisp: "x2c-lisp", "x2c,ignore": "x2c" },
      transformers: [hiddenLines]
    }
  }
});
