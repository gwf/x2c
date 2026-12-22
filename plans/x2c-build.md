# x2c.build: the static IDE site

> Status: Proposed 2026-12-21. Revised the same day to split the work
> across two repositories. Nothing is implemented or published. Facts
> below were checked at dev `903c21bc5` and against the live sites on
> 2026-12-21. Gary decided on 2026-12-21: share links only, no user
> catalog, agents draft new copy for his edit, and the site wrapper
> lives outside `gwf/x2c`. Section 3 lists six decisions that still
> need his answer. Each has a default that applies if he gives none.
> Companion: [site-revision.md](site-revision.md). This plan owns the
> IDE, the browser toolchain, the player and their site. It supersedes
> the hosting parts of [try-ide.md](try-ide.md),
> [try-apps.md](try-apps.md) and [try-install.md](try-install.md).

## 1. Outcome

`https://x2c.build/` opens the x2c IDE. A visitor edits a program,
presses Run, and gets a WebAssembly app in the browser. The site is
static files on GitHub Pages. It works at desktop, tablet and phone
sizes. It has one page of documentation.

A developer can share a program as a link. The link carries the source.
The recipient's browser builds and runs it. No server stores anything.

Other sites can open a program in the IDE through one URL form. The
language site uses that form for its Edit button.

Two repositories share the work.

| Repository | Owns |
| --- | --- |
| `gwf/x2c` | The IDE program, the browser toolchain, the player, the catalog programs, and one Make target that builds them into the IDE bundle |
| `gwf/x2c-build-pages` | The site wrapper (root page, documentation page), the publish workflow and its verifier |

The IDE stays in `gwf/x2c` because it builds against the compiler at
the same commit. The wrapper leaves because it is a product with its
own release timing.

This site is the prototype for a later service. Accounts, a catalog of
user programs, network access, authentication and storage are out of
scope. So are x2c.app and the reserve domains.

## 2. Verified facts

### What exists today

- **The IDE.** [examples/ide.x](../examples/ide.x) is 1,099 lines of
  x2c with x2cui. Its host adapter is
  [examples/ide/compiler.mjs](../examples/ide/compiler.mjs) (317 lines).
  The page that mounts it is
  [site/src/components/Ide.astro](../site/src/components/Ide.astro).
- **The build.** Only the language site's staging build makes it.
  `site/astro.config.mjs:56-97` acts when `X2C_TRY_DIR` is set, and only
  `.github/workflows/staging-website.yml:94` sets it. The release build
  in `candidate.yml:192-209` does not.
- **The toolchain directory.** `python3 -B wasm/compiler/build.py --site
  DIR` and `node wasm/ui/package.mjs DIR` produce it
  (`staging-website.yml:92-93`). No Makefile target does.
- **Node dependencies.** The page script bundles `qrcode-generator`
  (`site/scripts/ide-host.mjs:2`). Packaging uses `html-escaper` and
  `sharp` (`site/scripts/ide-apps.mjs:7-8`). The tests use Playwright.
  All four come from `site/node_modules`. The page uses the language
  site's layout, with its fonts and analytics (`Ide.astro:4,8`).
- **Users of the catalog exports.** Only `Ide.astro` and `Try.astro`
  import `uiPrograms`, `cbnPrograms` and `editable` from
  `site/src/lib/example-catalog.ts`.
- **Live state.** `https://staging.x2c-lang.dev/try/` and `/app/` return
  200. `https://x2c-lang.dev/try/` returns 404.
- **Layouts.** The IDE already has three layouts: side by side, stacked
  (width 520 or more, height 600 or more), and single pane with Code,
  Output and Build tabs below 765 px (`examples/ide.x:952-954`). Its
  minimum window is 320 x 240 (`examples/ide.x:1084`).
- **Catalog.** The page passes 43 graphical programs as path and source
  pairs: 39 from `examples/cbn/` and four x2cui examples
  (`site/src/lib/example-catalog.ts:99-114`). Five console samples are
  compiled into the IDE (`examples/ide.x:13-20`,
  `examples/ide/build.mk:4-9`).
- **Prebuilt apps.** `site/scripts/ide-apps.mjs:45-55` compiles each of
  the 43 with the browser compiler and writes `try/app/NAME.wasm.gz`
  and `NAME.json`.
- **The player.** [examples/ide/app/player.js](../examples/ide/app/player.js)
  runs a build in a frame with `sandbox="allow-scripts"` (line 43). It
  requires `app` and `build` parameters (`validBuild`, line 117). It
  rejects bytes whose SHA-256 differs from `build` (line 37).
- **Install links.** `site/scripts/ide-host.mjs:26-40` builds
  `../app/?app=NAME&build=DIGEST` plus a fragment. A named app carries
  its whole source as `#src.` plus gzip and base64url. The limit is 900
  compressed bytes (line 18). The player refuses fragments over 1,200
  characters (`player.js:99`).
- **Cache key.** The page loads `ide.js` and `compiler.mjs` with
  `?v=` plus the build's source revision (`Ide.astro:11,73`). The
  revision comes from `SITE_SOURCE_REF` and defaults to `main`
  (`site/release-destination.mjs:6`).

### Sizes (bytes on staging, 2026-12-21)

| File | Size |
| --- | --- |
| `clang/llvm.core.wasm.gz` | 22,694,336 |
| `ui/libraries.gz` | 6,684,788 |
| `sysroot.gz` | 3,905,608 |
| `compiler.wasm` (gzip transfer) | 3,150,286 |
| `ide.wasm` (gzip transfer) | 737,667 |
| one prebuilt app, `app/hp.wasm.gz` | 729,983 |

The whole `try/` tree on staging is 81.7 MB.

### Hosting

| Item | State |
| --- | --- |
| Domain | `x2c.build` resolves through Cloudflare, which proxies it. HTTPS is enforced. |
| `gwf/x2c-build-pages` | Public. Its `main` branch holds `CNAME`, `README.md` and `index.html`. |
| Pages source | Legacy: branch `main` at `/`. Every push to `main` is published at once. |
| Live page | "Coming soon", with a link to x2c-lang.dev. |
| `gwf/x2c-build` | Private. It holds `site/index.html` and a workflow that builds an artifact and publishes nothing. This plan does not change it. |
| Local clones | None under `/Users/gary/Git/`. |
| Recorded direction | `gwf/x2c-app` `docs/operations.md`: publish only reviewed output; keep the service independent of compiler publication credentials; record source revision and public commit. |

### Constraints from earlier plans and tests

- **Scopes.** Gary opened the IDE from its Home Screen icon. Open app
  then replaced the IDE with no Safari controls. The fix put the player
  in a sibling scope (`plans/try-install.md`, Pass 1). An IDE whose
  scope contains the player repeats that failure.
- **No implicit run.** "Never implicitly translate or launch the
  selected source on load" (`plans/try-ide.md`, D3).
- **Session edits.** Only `local/` documents persist
  (`examples/ide/compiler.mjs:5-19`, `examples/ide.x:361-370`).
- **Key and wheel input.** SDL attaches key handlers to `window` and
  consumes wheel events on its canvas. One IDE per document avoids
  conflicts. A frame gives it its own document.
- **Guest privileges.** The IDE's own guest frame is same-origin and not
  sandboxed (`compiler.mjs:140-148`, `186`). A text search of staging's
  `ui/host.mjs` on 2026-12-21 found no `eval(`, `new Function`,
  `run_script`, `localStorage`, `indexedDB` or `window.open`. It found
  two `fetch(` calls and a fixed `ASM_CONSTS` table. This is evidence,
  not proof.
- **Nature programs and their module.** All 39 programs in
  `examples/cbn/` contain `module { "chrome.x" }`. The browser
  toolchain writes that file only to `examples/cbn/`
  (`wasm/ui/toolchain.mjs:23`).
- **Notices.** `wasm/ui/package.mjs:28-45` writes `notices.txt`. It
  names no Clang or YoWASP entry. The served Clang comes from
  `@yowasp/clang` (`wasm/compiler/toolchain.py:16`).
- **Open observation.** Every load of staging `/try/` in the app's
  built-in browser showed "Download failed. Check your connection and
  available storage." Run still worked. The cause is not established.

## 3. Decisions for Gary

Each row has a default. The default applies unless Gary changes it
before the named change starts.

| ID | Default | Consequence and alternative |
| --- | --- | --- |
| B-1 | The IDE lives at `/ide/`. The player lives at `/app/`. `/` forwards to `/ide/` and keeps the query and fragment. | Visitors see an IDE at once, and the address bar shows `/ide/`. Sibling scopes keep the tested iPhone handoff. The root stays free for a later catalog without breaking links. Alternative: the IDE document at `/`. The player must then move to another origin, such as x2c.app. |
| B-2 | The wrapper and the publish workflow live in public `gwf/x2c-build-pages`. The workflow builds the bundle from a named `gwf/x2c` commit and deploys a Pages artifact. | No secret and no cross-repository credential. No binary history in Git. A rollback redeploys an older commit. It needs the Pages source switched from branch to GitHub Actions. Alternative: keep source in private `gwf/x2c-build` and transfer output to the public repository. That needs a deploy key, and each publication adds its binaries to the public repository's history. |
| B-3 | The language site stops building `/try/`, `/try/classic/`, `/app/`, `/try/app/` and `/flight/`. | Staging links and Home Screen icons made on `staging.x2c-lang.dev` stop working. Storage does not move between origins. The classic editor's Lisp REPL, Export Application and Export Web App leave the web. Their modules under `wasm/` stay. Alternative: keep staging `/try/` for a time. That needs two layouts in the packaging scripts. |
| B-4 | A shared link names no build digest. The player builds the source with the site's current toolchain. Install links keep their digest and their check. | A shared link survives toolchain updates. Today "Catalog or SDK changes can prevent an old link from rebuilding" (`examples/ide/README.md:218`). The recipient no longer gets a proof that the bytes equal the author's build. Alternative: keep the digest on shared links and accept that updates break them. |
| B-5 | The product name in the page title, window title and manifest is "x2c Build". | Replaces "x2c Playground" (`examples/ide.x:1083,1092`, `Ide.astro:12,14`), "Try x2c" (`Ide.astro:8`) and "x2c IDE" (`site/public/try/ide.webmanifest`). Alternative: any name Gary gives. |
| B-6 | No scheduled build of the IDE. The bundle is built and its browser suites run before each publication. | The staging build is the only automatic build of the IDE today, and B1 removes it. A compiler change that breaks the IDE is found at the next publication. Alternative: a scheduled or per-batch bundle build. That is a new recurring check and needs Gary's approval under the process ceiling. |

## 4. Site layout

```text
From gwf/x2c (the IDE bundle):
/ide/                the IDE document, manifest, icons, offline worker
/ide/*.mjs *.wasm    editor, translator, C toolchain, UI SDK
/ide/app/            prebuilt catalog builds: NAME.wasm.gz, NAME.json
/app/                the player, its worker and bindings

From gwf/x2c-build-pages (the wrapper):
/                    forwards to /ide/ with the same query and fragment
/docs/               one documentation page
/404.html  /robots.txt  /publication.json
```

The bundle is today's staging layout with `try` renamed to `ide`. The
old-scope player at `try/app/index.html`, `/try/classic/` and `/flight/`
are not built. The player keeps reading builds from `../ide/app/` and
tools from `../ide/`.

**Bundle contract.** `make ide-bundle` writes exactly two directories,
`ide/` and `app/`, into `site/ide/dist/`. A host serves them as
siblings at the root of one origin. The bundle links to `../docs/` for
Help; the host supplies that page. The bundle carries no analytics and
no language site layout.

## 5. URL contract

Both plans rely on these forms. Other sites may use them.

| Form | Meaning |
| --- | --- |
| `/ide/` | The IDE with its catalog. |
| `/ide/?open=PATH` | The IDE with catalog document `PATH` selected, such as `examples/cbn/hp.x`. An unknown path is ignored. |
| `/ide/?name=NAME#src.PAYLOAD` | The IDE with one extra document, selected. It is never run on load. |
| `/ide/?embed=1` (with any form above) | The same, arranged for a frame. See change B3. |
| `/app/?app=NAME` | The player with the current catalog build of `NAME`. |
| `/app/?app=NAME#src.PAYLOAD` | The player with a shared program. It builds after the visitor accepts the trust notice. |
| `/app/?app=NAME&build=DIGEST` (with or without a fragment) | An install link. Unchanged. |

- `NAME` follows the player's existing rule, `^[a-z0-9_-]+$`
  (`player.js:118`), and is at most 32 characters.
- `PAYLOAD` is the UTF-8 source, gzip-compressed, then base64url without
  padding. This is the encoding `ide-host.mjs:16-19` uses today.
- A receiver rejects a payload whose text exceeds 65,535 bytes, the
  editor's capacity (`examples/ide.x:1051`). It stops decompressing at
  that size.

## 6. Changes

Each change is one reviewable unit. Do them in order. B1, B2, B3 and B5
change `gwf/x2c`. B4 changes `gwf/x2c-build-pages`. B1 must land before
any language site change that edits the files listed under "Shared
files" in section 8.

### B1. Build the IDE bundle on its own

**Result.** One command builds the IDE bundle locally. The language
site no longer builds any part of the IDE.

1. Create `site/ide/` as a second Astro project that uses
   `site/node_modules`. It has its own `astro.config.mjs`, `src/` and
   `public/`. Set `site: "https://x2c.build"`, `base: "/ide/"` and
   `outDir: "dist/ide"`, so that every file Astro emits lands inside
   `ide/`. It stays an Astro project because of the Node dependencies
   in section 2.
2. Move these files with `git mv`, then adjust paths:

   | From | To |
   | --- | --- |
   | `site/src/components/Ide.astro` | `site/ide/src/pages/index.astro` |
   | `site/scripts/ide-apps.mjs`, `ide-host.mjs`, `ide-offline.mjs`, `ide-tools.mjs` | `site/ide/scripts/` |
   | `site/public/try/ide.webmanifest` | `site/ide/public/ide.webmanifest` |
   | `site/tests/ide-browser.mjs`, `ide-host-browser.mjs`, `ide-offline-browser.mjs`, `home-screen-browser.mjs`, `paired-home-screen.mjs` | `site/ide/tests/` |

3. Move the `x2c-try` integration (`site/astro.config.mjs:61-96`) into
   the new config. Move the `packageIDE` call
   (`site/scripts/build-book.mjs:180`) to the end of the new build.
4. Rename the directory `try` to `ide` in `examples/ide/build.mk:17-20`,
   `ide-offline.mjs:8`, `ide-apps.mjs:37` and the tests.
5. Replace `uiPrograms` and `cbnPrograms`
   (`site/src/lib/example-catalog.ts:98-114`) with a small catalog
   module in the new project. It lists the manifest's `cbn/` rows in
   manifest order, then `packages/x2cui/examples/` `counter`, `orders`,
   `mail` and `todo`.
6. Give the IDE page its own minimal layout: title, description,
   viewport, theme color, manifest link and icons. It has no fonts, no
   analytics and no language site header.
7. Keep the bundle inside its two directories. The build copies
   `site/public/apple-touch-icon.png` and `site/public/x2c-naked.svg`
   into `ide/`. Point the manifest and the file list at
   `ide-offline.mjs:14-20` to the new places, including Astro's
   emitted scripts and styles.
8. Add two IDE menu items after "Keyboard shortcuts"
   (`examples/ide.x:470`): "Help" opens `../docs/` and "x2c language"
   opens `https://x2c-lang.dev/`. Use one new host function,
   `ide_link(int which)`, declared in `examples/ide/host.h` with a
   native stub.
9. Apply the name from B-5.
10. Confirm that `ide/ui/notices.txt` names Clang, LLVM and YoWASP with
    their licenses. Add the missing texts in `wasm/ui/package.mjs` if
    it does not.
11. Add `npm --prefix site run build:ide` and the Make target
    `ide-bundle`. The target runs `wasm/compiler/build.py --site`,
    `wasm/ui/package.mjs`, then the Astro build and the packaging
    scripts, into `site/ide/dist/`. It sets `SITE_SOURCE_REF` to the
    current commit when the variable is unset, so the cache key
    changes with each build.

**Delete from the language site.**

- `site/src/components/Try.astro`, `site/tests/try-browser.mjs` and
  `site/tests/web-app-browser.mjs`.
- `examples/ide/app/flight.js`, `site/tests/ide-airplane-browser.mjs`
  and the `destination.staging` branch at `ide-apps.mjs:38-39`.
- The old-scope player call at `ide-apps.mjs:36`.
- The `?example=` redirect at `Ide.astro:62-65` and the test for it at
  `ide-browser.mjs:384-386`.
- `editable` (`example-catalog.ts:116-119`).
- `app/index.html`, `flight/index.html` and `try/app/index.html` in
  `site/site-config.mjs:16-18`.
- The two toolchain lines and `X2C_TRY_DIR` at
  `.github/workflows/staging-website.yml:92-94`. Keep the autodiff
  build at line 91 and `npm --prefix site run build`.

After B1, `grep -rn "X2C_TRY_DIR\|/try/\|try/app\|flight" site
.github examples/ide` returns only README lines that B5 updates.

**Leave alone.** `wasm/editor/editor.html`, `wasm/editor/editor.js`,
`wasm/ui/export.mjs` and `wasm/ui/web-app.mjs` keep their own READMEs
and are not site code. Update their README lines that point at
`/try/classic/`.

**Checks.**

```sh
make build-safe && make wasm-runtime
make ide-bundle
ls site/ide/dist          # prints: app ide
python3 -m http.server 8100 --bind 127.0.0.1 --directory site/ide/dist
node site/ide/tests/ide-browser.mjs http://127.0.0.1:8100/
node site/ide/tests/ide-host-browser.mjs http://127.0.0.1:8100/
node site/ide/tests/ide-offline-browser.mjs http://127.0.0.1:8100/
make site-check
```

- Run on `hp.x` at `http://127.0.0.1:8100/ide/` shows a running app.
  Install produces a link under `/app/` that opens it.
- `make site-check` passes with no `try/` directory in `site/dist`.
- The page requests nothing from another host: no fonts, no analytics.
- The "Download failed" notice: load `/ide/` in Playwright Chromium.
  If the notice appears, diagnose it with `fix-x2c-bug` before B4. If
  it does not, record that the built-in browser was the cause.

### B2. Share links

**Result.** The IDE's menu offers Share. The player and the IDE accept
the forms in section 5.

**Player** (`examples/ide/app/player.js`).

1. Make `build` optional. `validBuild` (line 117) accepts a missing
   `build`.
2. With no `build` and no fragment, fetch `app/NAME.wasm.gz` and run it.
   Skip the digest comparison at line 37.
3. With no `build` and a `#src.` fragment, show the existing trust
   notice and "Build and open". Build with the current toolchain and
   run the result.
4. The saved-build key is `./saved/BUILD` today (line 10). With no
   `build`, use `./saved/src-` plus the SHA-256 of the fragment, or
   `./saved/app-NAME`. A relaunch offline then finds the saved build.
5. Raise the fragment limit at line 99 from 1,200 characters to the
   size that holds 65,535 bytes of source. Enforce the decompressed
   limit from section 5.
6. On the trust notice, add a link "Edit a copy". It opens
   `../ide/?name=NAME` with the same fragment.
7. Leave every path that has a `build` parameter unchanged.

**IDE page** (`site/ide/src/pages/index.astro`).

1. Before `start`, read `name` and a `#src.` fragment. Decode it with
   the limits from section 5. On failure, show the notice "This link
   could not be read." and continue with no extra document.
2. Append the pair `["shared/NAME.x", source]` to `arguments` after the
   catalog and before `drafts()` (`Ide.astro:83`).
3. Answer the new host function `ide_request` with the path to select
   at startup: `shared/NAME.x` for a link document, the `open` value
   for a catalog document, or an empty string.
4. Add a `#share-link` dialog beside `#host-app`. It shows two buttons:
   "Copy app link" (`../app/?app=NAME#src.PAYLOAD`) and "Copy editor
   link" (`./?name=NAME#src.PAYLOAD`). It shows the sentence "Anyone
   with this link can read your source code." When a link exceeds
   2,000 characters it adds "Some apps cut long links."

**IDE** (`examples/ide.x`, `examples/ide/host.h`, `host.c`,
`compiler.mjs`).

1. Add `shared_start`. After line 1056, scan back from `local_start`
   while the path starts with `shared/`. Graphics becomes
   `[graphics_start, shared_start)`. Add the group "Shared" for
   `[shared_start, local_start)` to `groups` (lines 305-311) and size
   `folded` to match.
2. At startup (line 1057), select the document whose path
   `ide_request(char *path, int capacity)` returns. Keep today's
   selection when it returns no path or an unknown one.
3. A shared document is a session document. `draft_changed` (lines
   362-369) already saves only `local/` documents.
4. Decide graphical or console from the text. A document is graphical
   when its current source contains `import "x2cui"`. Replace the three
   tests `selected >= CONSOLE_COUNT` at lines 132, 709 and 1095 with
   that rule. All 43 catalog programs and the New app template contain
   the import. The five console samples do not.
5. Add the menu item "Share link" beside Install (line 458). It calls
   a new host function `ide_share(path, source)` with the current
   draft. The page opens the dialog. NAME is the file name without
   `.x`, lowercased.

**Toolchain** (`wasm/ui/toolchain.mjs:23`). Write `chrome.x` to
`shared/` and `local/` as well as `examples/cbn/`, so that a shared
copy of a Nature program builds in the IDE and in the player.

**Trust boundary.** A shared program opened in the IDE runs inside the
IDE's origin when the visitor presses Run. Before B4, do this review
and record the result in this plan's status block.

1. List every import the guest module can call: the functions
   `ui/host.mjs` provides and the entries of `ASM_CONSTS`.
2. Confirm that none evaluates a string as JavaScript, opens a window,
   or reads or writes origin storage. Read the two `fetch(` call sites.
3. Do the same for the console worker, `execute.mjs`.
4. If any import fails the test, stop. The fix is to run shared
   documents in the player's sandboxed frame. That is a new decision
   for Gary.

**Checks.** Extend `ide-host-browser.mjs` and `ide-browser.mjs`.

- Share on an edited `hp.x` yields an app link. A fresh browser context
  opens it, shows the trust notice, builds, and runs the edited
  program.
- "Edit a copy" opens the IDE with the same text selected under Shared.
  Nothing runs until Run.
- `/app/?app=hp` runs the catalog build. `/app/?app=nosuch` shows "The
  original build is unavailable."
- An editor link for the source of `examples/love/values.x` opens as a
  console document. Run prints its output in the terminal pane.
- An editor link for the source of `examples/cbn/hp.x` builds and runs
  from `shared/hp.x`. The app link for the same source builds and runs
  in the player.
- `/ide/?open=examples/cbn/lorenz.x` opens with `lorenz.x` selected.
  `/ide/?open=nosuch.x` opens with today's default selection.
- A payload of 70,000 bytes of text is refused with the notice.
- An install link with `build` behaves as before, including the digest
  failure message.

### B3. Embed mode

**Result.** `?embed=1` arranges the IDE for a frame on another site.

1. Add the host function `ide_embedded()`. The page answers from the
   query.
2. In `main`, when it is true, set `explorer = false` and
   `panel = false` (`examples/ide.x:65`). The sidebar and Build start
   closed. The visitor can open both. Nothing is removed.
3. The page does not call `canvas.focus()` on load (`Ide.astro:76`).
   It still focuses on pointer down.
4. The page does not start offline preparation. Skip the `ide-ready`
   listener at `ide-tools.mjs:92`.
5. Send no response header and no meta tag that forbids framing.
6. Embed mode must not depend on storage. A browser partitions or
   blocks storage in a frame from another site. Run and Edit work with
   `localStorage`, IndexedDB and the Cache API unavailable.

**Checks.** Serve a test page on a second local port that frames
`/ide/?embed=1&name=values#src.PAYLOAD`.

- The parent keeps keyboard focus and its scroll position after load.
- Keys typed in the parent do not reach the IDE.
- The sidebar and Build are closed. Run builds and prints output.
- No service worker is registered from the frame.
- At a frame size of 720 x 640 the layout is stacked. At 375 x 700 it
  shows the Code, Output and Build tabs.
- Run works in a Chromium context that blocks third-party storage.
- The local test is same-site, because both pages are on `127.0.0.1`.
  The first cross-site test is change A7 of the site revision on
  staging.

### B4. The wrapper and publication (in `gwf/x2c-build-pages`)

**Result.** x2c.build serves the bundle from B1 to B3 inside a small
wrapper.

**Where to work.** Clone `gwf/x2c-build-pages` beside the `gwf/x2c`
checkout. Work on a branch named `wrapper`. Never push its `main`: the
Pages source is the `main` branch, so a push there is published at
once. Only Gary merges the branch.

**Wrapper files** (plain HTML, no build tool).

1. `site/index.html`. It runs
   `location.replace("./ide/" + location.search + location.hash)` and
   shows a plain link for browsers without scripts.
2. `site/docs/index.html`. Draft it from the user-facing sections of
   `examples/ide/README.md` in `gwf/x2c`: requirements, Run and Stop,
   terminal input, sharing, install on iPhone, offline use, and
   limits. Link to x2c-lang.dev for the language and to
   `../ide/ui/notices.txt` for notices. It must read well at 390 px.
3. `site/404.html` and `site/robots.txt`.
4. Delete the root `index.html` ("Coming soon") on the branch. Leave
   `CNAME` in place.

**Assembly.**

5. `tools/assemble.py BUNDLE OUT`, standard library only. It copies
   `BUNDLE/ide`, `BUNDLE/app` and `site/` into `OUT`. It fails if
   `site/` contains a path named `ide` or `app`. It writes
   `OUT/publication.json` with the `gwf/x2c` commit, the wrapper
   commit and the SHA-256 of every file.

**Publication.**

6. `.github/workflows/publish.yml`, modeled on
   `etc/release/staging-pages.yml` in `gwf/x2c`. It runs only on
   `workflow_dispatch` with one input, `source_sha`.
   - Check out the wrapper. Check out `gwf/x2c` at `source_sha` into
     `source/`. No token is needed for a public repository.
   - Refuse a `source_sha` that is not an ancestor of `dev`:
     `gh api repos/gwf/x2c/compare/SHA...dev --jq .status` must print
     `ahead` or `identical`.
   - Set up Node 24, clang, `libx11-dev` and emsdk 6.0.13, as
     `.github/workflows/staging-website.yml:59-80` does. Use
     `./source/.github/actions/select-clang`. Leave out mdBook, cloc
     and Playwright.
   - Run `npm ci --prefix source/site`, `make -C source build-safe`,
     `make -C source wasm-runtime` and
     `make -C source ide-bundle SITE_SOURCE_REF=SHA`.
   - Run `tools/assemble.py source/site/ide/dist out`, then
     `actions/upload-pages-artifact` and `actions/deploy-pages`.
   - Run the verifier.
7. `tools/verify-live.py URL OUT`. It fetches `publication.json` and
   compares the live bytes of `index.html`, `ide/index.html`,
   `ide/ide.wasm`, `ide/compiler.wasm`, `app/index.html` and every
   `ide/app/*.wasm.gz` with `OUT`. Cloudflare proxies the domain and
   may serve a cached copy, so each request carries a unique query
   string, and the script retries for up to ten minutes.
8. Rewrite `README.md`: what the repository is, how to publish, verify
   and roll back, and the rule that `main` is deployed only by the
   workflow.

**Checks before Gary merges.** These use a local bundle from the
`gwf/x2c` checkout.

```sh
BUNDLE=/path/to/x2c-checkout/site/ide/dist
python3 tools/assemble.py "$BUNDLE" /tmp/x2c-build-out
python3 -m http.server 8100 --bind 127.0.0.1 --directory /tmp/x2c-build-out
python3 tools/verify-live.py http://127.0.0.1:8100 /tmp/x2c-build-out
```

- `http://127.0.0.1:8100/?a=1#b` lands on `/ide/?a=1#b`.
- The three browser suites from B1 pass against this server.
- The IDE's Help item opens `/docs/`. The page reads well at 1280, 820
  and 390 px.
- Evidence limit: the workflow cannot run before it is on `main`. Its
  first dispatch is its first test.

**Gary's steps, in this order.**

1. Switch the Pages source of `gwf/x2c-build-pages` to GitHub Actions.
   Not verified: whether "Coming soon" stays up between this step and
   the first deployment.
2. Merge the `wrapper` branch into `main`.
3. Ask for each publication in words, naming the `gwf/x2c` commit.
   Approval of this plan is not a request to publish.

**After the first publication.**

- `https://x2c.build/` opens the IDE. Run on `hp.x` works.
- The three browser suites pass against `https://x2c.build/`.
- Gary checks one iPhone and one iPad: open, Run, Share, Install, and
  relaunch offline. Record the device and OS version.

### B5. Records (in `gwf/x2c`)

1. Rewrite [examples/ide/README.md](../examples/ide/README.md) for the
   new paths, the name, Share and the bundle contract. Remove the
   classic and `/flight/` text.
2. Update [site/README.md](../site/README.md) (lines 63-70),
   [wasm/ui/README.md](../wasm/ui/README.md),
   [wasm/editor/README.md](../wasm/editor/README.md),
   [examples/cbn/README.md](../examples/cbn/README.md) (line 4) and
   `wasm/bootstrap/index.html:17`.
3. Add one paragraph to [etc/release/README.md](../etc/release/README.md)
   and [agents/releasing.md](../agents/releasing.md): x2c.build is
   published from `gwf/x2c-build-pages`, and this repository only
   builds the bundle with `make ide-bundle`.
4. Update the status blocks of `try-ide.md`, `try-apps.md` and
   `try-install.md`. Name what this plan replaces: the "no new
   publishing format" clause of D5 in `try-ide.md`, and the old-scope
   player in `try-install.md`.
5. When all changes are published, fold this plan into
   [HISTORY.md](HISTORY.md).

## 7. Copy

Agents draft and Gary edits. All new sentences live in these files.

| Repository | File | New copy |
| --- | --- | --- |
| `gwf/x2c-build-pages` | `site/docs/index.html` | The documentation page |
| `gwf/x2c-build-pages` | `site/index.html` | One sentence and one link |
| `gwf/x2c` | `site/ide/src/pages/index.astro` | Share dialog, notices, page title and description |
| `gwf/x2c` | `examples/ide/app/index.html` | "Edit a copy" |
| `gwf/x2c` | `examples/ide.x` | Menu items "Share link", "Help", "x2c language"; group "Shared" |

Each pull request lists its new sentences in one table in its body.

## 8. Working rules for the executing session

- **Skills.** Load `execute-x2c-plan`. Load `orchestrate-x2c-work`
  before using implementation workers. Use `fix-x2c-bug` for the
  "Download failed" observation.
- **Delivery in `gwf/x2c`.** One ready pull request per change (B1, B2,
  B3, B5), targeting `dev`, enrolled with `tools/integrate-dev.py
  submit`. Do not merge `dev`, run the gate or push `dev`.
- **Delivery in `gwf/x2c-build-pages`.** One pull request from the
  `wrapper` branch to `main`. Do not merge it. Do not push `main`. Do
  not change the repository's settings. Do not touch `gwf/x2c-build`.
- **Evidence.** Each pull request reports the commands under "Checks"
  and their results. `site/` is not gated, so these checks are the
  proof.
- **Preview.** Before submitting a change that alters what a visitor
  sees, give Gary screenshots at 1280, 820 and 390 px wide.
- **Shared files.** B1 edits `site/astro.config.mjs`,
  `site/src/lib/example-catalog.ts`, `site/site-config.mjs`,
  `site/scripts/build-book.mjs`, `site/package.json`, `site/README.md`
  and `.github/workflows/staging-website.yml`. The site revision plan
  edits the same files. B1 lands first. If the site revision is in
  flight, tell its session when B1 is enrolled.
- **Stop conditions.** Stop and report if a browser suite that passed
  before B1 fails after it for a reason other than a renamed path; if
  the trust boundary review fails; or if a step would change a
  repository setting or publish a site.

## 9. Not in this plan

- A catalog of user programs, submissions, moderation and accounts.
- Network access, authentication, blob or key-value storage for apps.
- x2c.app, x2c.site and per-app hostnames.
- The private repository `gwf/x2c-build`.
- A separate staging copy of x2c.build.
- Analytics on x2c.build.
- Removing the classic editor's modules under `wasm/`.
- New IDE features beyond Share, Help and embed mode.

## Plan review

- **Trusted facts.** The player already verifies install links by
  digest and runs every program in a sandboxed frame. This plan adds no
  second check to those paths. The IDE already holds each document's
  text; the graphical test reads that text and stores no kind flag. The
  one bound this plan adds is the decompressed size of a link payload.
  It protects the editor's fixed 65,536-byte buffer from untrusted
  input at the site boundary.
- **Deleted and reused.** B1 moves the mount page, four scripts and
  five tests, and reuses the Astro build, the packaging scripts, the
  player and the three existing layouts. It deletes the classic page,
  the old-scope player, `/flight/`, `editable`, and the staging-only
  toolchain steps. New lasting pieces in `gwf/x2c` are: the second
  Astro project (the IDE needs a build of its own), the `shared/`
  document range (a link needs a place in the IDE that is neither
  catalog nor draft) and four host functions (`ide_link`, `ide_share`,
  `ide_embedded` and `ide_request`). New lasting pieces in
  `gwf/x2c-build-pages` are four static files, one assembly script,
  one workflow and its verifier (publication has no path today).
- **Idiomatic x2c.** The IDE changes are index ranges, one string test
  and two statics set at startup, in the style of the existing file.
  No catalog framework, document kind enum or plugin layer is added.
- **Validators and diagnostics.** One: a link payload that is malformed
  or too large shows a notice and is ignored. It protects against
  corrupted state from untrusted input. `verify-live.py` checks that
  the live bytes equal the reviewed build, which the hosting record
  requires. `assemble.py` fails on a wrapper path that would overwrite
  the bundle. There are no negative fixtures and no new gate.
