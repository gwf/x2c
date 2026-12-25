# Language site revision: run first, four destinations

> Status: Proposed 2026-12-21. The Board gallery now offers a link to
> edit a copy of the planner. Section 4.6 describes the wider rollout.
> Facts below were checked at dev `9901f4403` and against the live sites
> on 2026-12-21. Gary settled the direction in conversation that day:
> a home page that runs prebuilt programs and is not editable; no Try
> destination; the IDE inside the Tour; four destinations. He also
> decided that agents draft new copy for his edit. Section 3 lists five
> decisions that still need his answer. Each has a default that applies
> if he gives none. Companion: [x2c-build.md](x2c-build.md), which owns
> the IDE and its site. That plan was revised on 2026-12-21: the IDE
> builds with `make ide-bundle` into `site/ide/dist`, and the x2c.build
> wrapper lives in another repository. Changes A1 to A6 are unaffected.

## 1. Outcome

A visitor to x2c-lang.dev sees a program, presses Run, and watches it
run. Every code sample on the site that can run in a browser has a Run
button. Run plays a binary built with the site. It downloads no
compiler.

The site has four destinations and one action.

| Header item | What it holds |
| --- | --- |
| `tour` | 27 lessons in three parts: love, power, magic |
| `examples` | Four shelves: nature, apps, packages, in depth |
| `docs` | The book, with the cheatsheet |
| `about` | Backstory and FAQ |
| `install` | The install section of the home page |

On Tour lessons and on nature and app programs, an Edit button opens
the IDE in place with that source. The IDE is served by x2c.build. The
language site builds and serves no IDE, compiler or player.

## 2. Verified facts

### The site today

- **Home.** `site/src/pages/index.astro` (312 lines) renders seven
  blocks: `#top`, `#love`, `#power`, `#magic`, `#install`, `#packages`,
  `#source`. It shows 37 code slides in four carousels and no Run
  button. On staging it is 6,708 px tall in a desktop viewport.
- **Lessons.** 58 lessons in five chapters: Essentials 9, Language
  walkthrough 12, Love 13, Power 12, Magic 12.
- **Curated set.** `inSection()` (`site/src/lib/examples.ts:11-13`)
  returns the slides the home carousels show: nine each for love, power
  and magic. Each has an `order`, a title and prose.
- **Console Run.** Lesson pages run a prebuilt Emscripten module per
  lesson from `/playground/programs/`
  (`site/src/components/ExamplesTopic.astro:25-27`,
  `site/src/lib/example-runner.ts`). 50 lessons run this way. Four use
  a threaded build. Four are native only.
- **Graphical programs.** `/demos/` holds four apps. Two are built by
  `make -C packages/x2cui web` (`packages/x2cui/Makefile:125`) and
  installed by `site/scripts/cui-demos.mjs`. The loader page is
  `packages/x2cui/web/index.html`. It checks WebAssembly, Memory64,
  JSPI and WebGL 2 before it downloads anything (lines 60-68).
- **Nature programs.** The 39 programs in `examples/cbn/` have no site
  page. Only the staging IDE shows them.
- **Header.** `site/src/components/SiteHeader.astro:60-73` has eight
  links in two groups. `docs/theme/index.hbs:170-183` repeats them by
  hand for the book.
- **No Try link.** No page links to `/try/`. Production has no `/try/`.

### Release contracts that constrain the change

- **Live verifier.** `etc/release/verify-website.py:27-28` compares
  `index.html`, `demos/`, `demos/gallery/`, `demos/stress/`,
  `demos/gallery.png` and `demos/stress.png` with the built site. Lines
  38-46 require a nonempty `playground/programs/programs.json` and
  every file it lists. A production promotion runs the copy on `main`.
- **Book links.** `site/scripts/check-built-site.mjs:387` requires
  every indexed book page to link to `/`, `/#packages` and `/#install`.
- **Home install.** `check-built-site.mjs:366-373` requires exactly one
  `<section id="install">` on the home page.
- **Section colors.** `.landing-section:nth-of-type(odd)` is dark and
  `even` is light (`site/src/styles/global.css:656,661`). Nineteen
  rules in that file use `.landing-section:nth-of-type`.
- **Slides and programs.** `tools/check-gallery-examples` requires
  `examples/gallery.json` and `site/src/content/slides/` to list the
  same files.
- **Isolation headers.** The live site sends
  `Cross-Origin-Embedder-Policy: require-corp` on the five lesson
  routes and nowhere else. No file in the repository sets them. The
  rule lives in the host's configuration.

### Probe: Nature programs as site binaries (2026-12-21, local Mac)

I built two Nature programs with the existing x2cui web rule and ran
them in a frame beside page text.

| Measure | Result |
| --- | --- |
| Rule used | `make -C packages/x2cui -f Makefile -f ../../examples/ide/build.mk builds/web/cbn/hp.js` |
| First attempt | Failed. The rule does not create `builds/web/cbn/hp/obj/cbn/` (`packages/x2cui/Makefile:167`). |
| After creating that directory | Built. `hp` took 5.1 s and `lorenz` 7.4 s. |
| `hp.wasm` | 1,808,208 bytes, 679,575 gzip |
| `hp.js` | 204,286 bytes, 45,870 gzip |
| In the browser | Both ran in the loader page, with their controls. |
| Not established | A wheel gesture over a `<pre>` beside the frame did not scroll the page. A gesture below the frame did. |

One Run therefore costs about 0.73 MB. Building 43 more programs adds
about 4 to 5 minutes to a local site build and about 86 MB to the built
site. CI time is not measured.

## 3. Decisions for Gary

Each row has a default. The default applies unless Gary changes it
before the named change starts.

| ID | Default | Consequence and alternative |
| --- | --- | --- |
| A-1 | The Tour is the 27 curated lessons, in their current order (section 5). | Every lesson the home page shows today stays, and no new lesson is written. The 21 Start here lessons and 10 extras leave the site. Their programs stay in `examples/`. Topics that lose their own lesson: functions and closures, methods, operators, quoting, sharing, threads. Alternative: Gary edits the table. Any slide with a `section` and an `order` joins. |
| A-2 | Edit opens the IDE from x2c.build in a frame. | The language site ships no toolchain, which keeps the 2026-12-21 decision that releases omit `/try`. Edit needs x2c.build to be live. Alternative: build the IDE into the language site. That adds the browser toolchain to the release build. |
| A-3 | The 39 Nature programs become runnable examples on the production site. | This changes the same decision for those programs only. The IDE and the player stay off the language site. Alternative: keep Nature on x2c.build and link to it. |
| A-4 | Delete the threaded browser build if the lesson list has no threaded lesson. | The default list has none. Four lessons that run threads in the browser today leave with A-1. The isolation rule on the host becomes unused. Alternative: keep one threaded lesson on a page of its own. Gary then moves the header rule to that page. |
| A-5 | Accept a longer site build and a larger site. | About 43 more program builds and 86 MB in every site build, including the release candidate. The process ceiling requires this approval. Alternative: build only the three home programs and the four apps. |

## 4. Design

### 4.1 One run panel

One component shows source, a Run button and output.

- **Console.** The existing lesson markup and runner. Output prints as
  text beside the expected output.
- **App.** A still image and a Run button. Run replaces the image with
  a frame that loads the program's loader page. Stop restores the
  image. A link opens the program in a full tab.
- **Edit.** Present where the program can be edited (4.6).
- **Nothing runs on arrival.** A page load fetches no WebAssembly.
  This follows `plans/try-ide.md` D3.
- **Unsupported browsers.** The loader page already shows a reason, the
  still image and a native command.

### 4.2 Routes

| Route | Content |
| --- | --- |
| `/` | Home (4.5) |
| `/tour/` | The three parts and their lessons |
| `/tour/love/`, `/tour/power/`, `/tour/magic/` | Nine lessons each, one under another |
| `/examples/` | The four shelves |
| `/examples/nature/` | 39 programs in five groups |
| `/examples/nature/NAME/` | One Nature program |
| `/examples/apps/` | Eight apps |
| `/examples/apps/counter/`, `orders/`, `mail/`, `todo/` | One x2cui example each |
| `/examples/apps/gallery/` and `gallery/PAGE/` | The component gallery, moved |
| `/examples/apps/stress/`, `mdedit/`, `mset/` | Moved |
| `/examples/packages/` | Unchanged |
| `/examples/in-depth/` | Index of eight articles |
| `/examples/SLUG/`, `/examples/from-c/`, `/examples/shootout/` | Unchanged |
| `/examples/run/NAME/` | Loader page and binary for one graphical program. Not indexed. |

Lesson anchors keep their ids, such as `#love-values`.

### 4.3 Old routes

Each old public route becomes a small page that is not indexed, has no
canonical link, and forwards with a meta refresh and a script.

| Old route | Forwards to |
| --- | --- |
| `/examples/love/`, `power/`, `magic/` | The same part of the Tour. A fragment that names a Tour lesson is kept. |
| `/examples/essentials/`, `/examples/language/` | `/tour/` |
| `/examples/programs/` | `/examples/in-depth/` |
| `/demos/` | `/examples/apps/` |
| `/demos/gallery/`, `/demos/gallery/PAGE/` | The same path under `/examples/apps/` |
| `/demos/stress/`, `mdedit/`, `mset/` | The same name under `/examples/apps/` |
| `/secret/...` | Retargeted to the new app routes |

`/playground/` is deleted. `/examples/?example=ID` is no longer
honored.

### 4.4 Compatibility with the verifier on `main`

Until a release puts a changed verifier on `main`:

- keep `site/public/demos/gallery.png` and `site/public/demos/stress.png`;
- keep pages at `demos/`, `demos/gallery/` and `demos/stress/` (the
  forwarding pages satisfy this);
- keep console binaries under `/playground/programs/`.

The copy of the verifier on `dev` changes to check `tour/`,
`examples/`, `examples/apps/gallery/` and `examples/apps/stress/`. The
built site satisfies both copies.

### 4.5 Home

| Block | Change |
| --- | --- |
| `#top` | Keep the title and kicker. Add the hero run panel. Add the "what just ran" strip as the last row of this block. Render the essay from `site/src/content/home.md` below them, unchanged. |
| `#love`, `#power`, `#magic` | Keep the heading, statement and documentation links. Replace the carousel with one run panel and a link to that part of the Tour. |
| `#install` | Unchanged. |
| `#packages` | Keep the introduction and setup window. Replace the carousel with a list of the ten packages. Each links to its lesson. |
| `#source` | Unchanged. |

- **Section order is unchanged**, so the color rules still apply. The
  strip sits inside `#top` for that reason.
- **Hero panel.** Three tabs: `hodgepodge` (`examples/cbn/hp.x`),
  `counter` (`packages/x2cui/examples/counter.x`) and `lorenz`
  (`examples/cbn/lorenz.x`). Source is on the left and the app on the
  right. On a narrow screen the app is above the source.
- **Dare.** When a source has a comment that starts with `// Try `,
  the panel scrolls to it and repeats it as a caption. `hp.x:18` has
  one. A link "Edit this program" goes to the program's page.
- **Strip.** Three figures computed at build time for `hp`: lines of
  x2c, lines of generated C, and bytes of WebAssembly. It links to the
  Generated C view on the program's page.
- **Value panels.** The first lesson of each part: `love/values`,
  `power/classes`, `magic/runtime`.
- **Unrendered copy.** The three `<!-- example: -->` blocks in
  `home.md` are no longer rendered. Leave the file intact. List them in
  the pull request for Gary to cut or reuse.

### 4.6 Edit

- **Where.** A Tour lesson that runs in the default browser profile and
  reads no data file, and every nature and app program built from one
  source file. Packages and in-depth articles have no Edit.
- **What it does.** The panel's source and output are replaced by a
  frame. `IDE` is `https://x2c.build/ide/` unless the build sets
  `SITE_IDE_URL`. [x2c-build.md](x2c-build.md) section 5 defines the forms.
  - A console lesson or a single-file example loads
    `IDE/?embed=1&name=NAME#src.PAYLOAD` with the program it shows.
    Reserve `?open=PATH` for a built-in starter.
  - A project such as the Board planner uses `?name=NAME#bundle.PAYLOAD`
    with its entry point and helper sources. The IDE opens a copy.
    The visitor chooses when to run it.
- **One editor per page.** Opening Edit on another lesson closes the
  first. Close restores the static panel. Edits are not kept.
- **Size.** The frame is as wide as the reading column and
  `min(80vh, 720px)` tall. An Expand control makes it fill the
  viewport. On a screen narrower than 765 px, Edit opens expanded.
- **Prompt.** Each editable lesson shows one sentence that suggests an
  edit. It comes from a `prompt` field in the slide's frontmatter.
- **Cost to the visitor.** The frame downloads the IDE shell, about
  0.8 MB. The first edit loads the translator, about 3.5 MB. Run on an
  edit loads the C toolchain, about 27 to 34 MB more. A visitor who
  only presses Run downloads none of it.

### 4.7 Header and footer

- Header: `tour`, `examples`, `docs`, `about`, then `install`.
- Footer: add `source` and `cheatsheet`.
- The book theme repeats both by hand and changes with them.
- The Tour index and the book's first page link to the cheatsheet.

## 5. Lessons

The Tour uses `inSection()` unchanged. State: E means Run and Edit, R
means Run only, N means native output only.

| Part | Slide file (its `slug`) | Program | State |
| --- | --- | --- | --- |
| love | `love-01-var` (var) | `love/values` | E |
| love | `love-03-symbols` (symbols) | `love/symbols` | E |
| love | `love-02-strings` (strings) | `love/strings` | E |
| love | `love-refresh-collections` (collections) | `love/collections` | E |
| love | `love-06a-literals` (literals) | `love/literals` | E |
| love | `love-refresh-two-kinds` (two-kinds) | `love/two-kinds` | E |
| love | `love-07-files` (files) | `love/files` | R, reads sample data |
| love | `love-refresh-loops` (loops) | `love/loops` | R, reads sample data |
| love | `power-04-j-scopes` (scopes) | `power/scopes` | E |
| power | `power-refresh-classes` (classes) | `power/classes` | E |
| power | `power-refresh-protocols` (protocols) | `power/protocols` | E |
| power | `power-04-indexing` (indexing) | `power/indexing` | E |
| power | `power-refresh-destructuring` (destructuring) | `power/destructuring` | E |
| power | `power-04-match` (match) | `power/match` | E |
| power | `power-refresh-iterators` (iterators) | `power/iterators` | E |
| power | `power-06-exceptions` (exceptions) | `power/exceptions` | R, reads sample data |
| power | `power-refresh-channels` (tasks) | `power/tasks` | N |
| power | `power-10-imports` (imports) | `power/imports` | N |
| magic | `magic-06-runtime-lisp` (runtime-lisp) | `magic/runtime` | E |
| magic | `magic-refresh-derive` (derive) | `magic/derive` | E |
| magic | `magic-01-macros` (templates) | `magic/templates` | E |
| magic | `magic-02-decorators` (decorators) | `magic/decorators` | E |
| magic | `magic-03-keywords` (keywords) | `magic/keywords` | E |
| magic | `magic-refresh-extensions` (extensions) | `packages/x2cui/examples/counter.x` | E, app panel |
| magic | `magic-refresh-fields` (fields) | `magic/fields` | E |
| magic | `magic-05-compile-time-lisp` (compile-time-lisp) | `magic/compile-time` | E |
| magic | `magic-04-autodiff` (autodiff) | `packages/autodiff/examples/energy-gradient.x` | N |

The State column is from a classification of each source on
2026-12-21. Confirm it in A3 against `nativeReason` and
`embeddedData` in `site/scripts/playground-examples.mjs`.

Totals: 21 Run and Edit, 3 Run only, 3 native.

**Slides that leave** (31 files in `site/src/content/slides/`, with
their entries in `examples/gallery.json`):

- `tour-essentials-*.md` (9) and `tour-language-*.md` (12);
- `love-04-lists`, `love-05-arrays`, `love-06-maps`, `love-11-methods`;
- `power-01-counting`, `power-05-contexts-threads`,
  `power-refresh-thread-channels`;
- `magic-00-operators`, `magic-01-json-macros`,
  `magic-06a-ways-to-agree`.

`magic-07-selfhost.md` is rendered nowhere today and stays as it is.
No file under `examples/` is deleted or moved.

## 6. Changes

Each change is one reviewable unit and leaves the site coherent. Do
them in order.

### A1. Build graphical programs for the site

**Result.** The site build produces a loader page and binary for 45
graphical programs under `/examples/run/NAME/`.

1. In `packages/x2cui/Makefile:167`, create the directory of the
   object file, not only `builds/web/$*/obj`.
2. Add `examples/cbn/web.mk`, used beside the package Makefile as
   `examples/ide/build.mk` is. It sets `vpath examples/%.x ../..` and a
   target `cbn-web` for every `examples/cbn/*.x` except `chrome.x`.
3. Rename `site/scripts/cui-demos.mjs` to `site/scripts/app-programs.mjs`.
   Drive both steps from one list: `gallery`, `stress`, `counter`,
   `orders`, `mail`, `todo` and the 39 Nature programs.
   - `compile` runs `make wasm-runtime`, the package rule
     `builds/web/NAME.js` for each of the six, and `cbn-web`.
   - `install` writes `dist/examples/run/NAME/index.html` with
     `NAME.js` and `NAME.wasm`, as `cui-demos.mjs:28-44` does today.
     Titles come from `examples/cbn/labels.json`.
4. In `packages/x2cui/web/index.html:40`, read the native command from
   `data-command` when the page sets it. Find how `examples/README.md`
   or `examples/cbn/README.md` tells a reader to run a Nature program
   natively. If neither does, hide the command for those programs.
5. `site/scripts/translate-examples.mjs:13,79` translates only the
   programs in `gallery.json`. Add the 39 Nature programs and `orders`,
   `mail` and `todo`, so `GeneratedSource.astro` finds their C and
   header. They import x2cui; pass the package and include directories
   that the web rule passes (`packages/x2cui/Makefile:168-172`).
6. Add `site/scripts/capture-posters.mjs URL`. It opens each loader
   page in Playwright Chromium at 960 x 600, waits two seconds and
   writes `site/public/examples/posters/NAME.png`. It runs by hand.
   Commit the 45 images.
7. Treat `examples/run/` as not indexed, as `secret/` is
   (`site/site-config.mjs:52`).
8. Update `site/package.json` and the `demos` paragraphs of
   `site/README.md` (lines 72-93).

`/demos/gallery/app/` and `/demos/stress/` keep working in this change.

**Checks.**

```sh
make build-safe && make wasm-runtime
make site-check
make site-serve        # prints the local URL
node site/tests/demos-browser.mjs URL
```

- All 45 loader pages show a running program in Chromium. Check
  `orders`, `mail` and `todo` first. The probe did not build them.
- Report the wall time of `npm --prefix site run build` and the size of
  `site/dist` before and after.
- Stop and report if the local site build grows by more than ten
  minutes.

### A2. The run panel

**Result.** One component renders every Run on the site.

1. Add `site/src/components/RunPanel.astro`. Move the console markup
   from `ExamplesTopic.astro:62-80` into it without changing its
   `data-` attributes. `setupExampleRunner` keeps working.
2. Add the app mode and `site/src/lib/app-panel.ts`: still image, Run,
   Stop, and the full-tab link.
3. Give the panel root `data-example` and `data-surface`. On Run, call
   `trackExampleAction(panel, "play")` (`site/src/lib/analytics.ts:10`).
   Document `play` and `edit` in `site/README.md` (lines 95-117).
4. Use the app mode for the `magic/extensions` lesson on the existing
   `/examples/magic/` page.

**Checks.**

- `npm --prefix site test` and `make site-check` pass.
- Loading `/examples/magic/` requests no file under `examples/run/`.
  Run on the extensions lesson requests `counter.js` and
  `counter.wasm`, and the counter responds to a click.
- With an app running, a wheel gesture over page text scrolls the
  page. Resolve the probe's open observation here.
- Stop removes the frame. A second Run starts a fresh program.

### A3. The Tour

**Result.** `/tour/` and its three parts exist. The five old lesson
routes forward.

1. Add `site/src/pages/tour/index.astro` and
   `site/src/pages/tour/[part]/index.astro` for `love`, `power` and
   `magic`. Reuse `ExamplesTopic.astro` and `ExamplesShell.astro`. On
   Tour pages the sidebar lists the three parts and their lessons.
2. Delete the 31 slides in section 5 and their `gallery.json` entries.
   Run `builds/0/x2c script tools/check-gallery-examples`.
3. Remove `essentials` and `language` from `tourSections`
   (`site/src/lib/example-catalog.ts:82-85`), from `ExamplesTopic`'s
   titles and from the `[topic]` routes. Remove `love`, `power` and
   `magic` from `exampleSections` and send `exampleRoute` to the Tour.
4. Add one forwarding component and the pages in 4.3 for the five
   lesson routes. Add each to `unindexedHtmlFiles`
   (`site/site-config.mjs:14-24`).
5. If A-4 holds, delete the threaded browser build:
   `site/src/lib/threaded-playground-worker.ts`; the threaded branches
   in `site/scripts/playground-programs.mjs:159-175`,
   `site/scripts/playground-examples.mjs:7-10,33`,
   `site/src/lib/examples.ts:38-42,51-53`,
   `site/src/lib/example-runner.ts:31-35` and
   `ExamplesTopic.astro:28-30`; the header plugin at
   `site/astro.config.mjs:111-120`; `PLAYGROUND_THREADS` and
   `make wasm-runtime-threads` in `candidate.yml:191,195` and
   `staging-website.yml:87,94`; and the site sentences at
   `docs/src/internals/building.md:201-203`. Keep the Makefile target.
6. Update links in `site/src/content/faq.md:57,143,145`. Rewrite the
   sentences at `site/src/content/slides/magic-01-macros.md:34-38` and
   `power-refresh-channels.md:34-38`. Each cites one lesson that moves
   and one that leaves. List the rewrites as new copy.
7. Rewrite the route assertions in `site/tests/playground.test.mjs`.
   Update the word set in `site/tests/x2c-highlighting.test.mjs` if the
   deleted slides held the only use of a word.

**Checks.**

- `npm --prefix site test`, `make site-check` and
  `builds/0/x2c script tools/check-gallery-examples` pass.
- Each part shows nine lessons. Run works on every lesson marked E or R
  in section 5, including `magic/extensions`.
- `/examples/love/#love-values` lands on `/tour/love/#love-values`.
  `/examples/essentials/` lands on `/tour/`.
- `grep -rn "essentials\|tours/language" site/src site/scripts
  site/tests` returns nothing.

### A4. The Examples shelves

**Result.** `/examples/` is an index of four shelves. Demos live under
apps. The old demo routes forward.

1. Replace `site/src/pages/examples/index.astro` with the index.
2. Add `site/src/lib/nature.ts`: the five groups from
   `examples/cbn/README.md` (Computation, Fractals, Chaos, Complex
   systems, Adaptation) and the program names in each. Titles come from
   `labels.json`. One-line notes come from the manifest's `note`
   column. A test asserts that the 39 manifest rows that start with
   `cbn/` each appear once.
3. Add `examples/nature/index.astro` and `examples/nature/[name].astro`.
   A program page has the title, the note, an app panel,
   `GeneratedSource` and a link to the program's README section.
4. Add `examples/apps/index.astro` and `examples/apps/[name].astro` for
   `counter`, `orders`, `mail` and `todo`.
5. Move `site/src/pages/demos/` to `site/src/pages/examples/apps/`.
   The gallery frames `/examples/run/gallery/?page=PAGE`
   (`demos/gallery/[page].astro:36`). `stress` becomes a page
   with an app panel.
6. Add `examples/in-depth/index.astro` with the eight cards. Remove
   `programs` from the `[topic]` routes.
7. Add the forwarding pages in 4.3 for `/demos/...` and
   `/examples/programs/`. Retarget `site/src/pages/secret/`. Delete
   `site/src/pages/playground.astro`.
8. Remove the old install paths for `demos/gallery/app/` and
   `demos/stress/` from `app-programs.mjs`.
9. Change `etc/release/verify-website.py:27-28` as 4.4 says.
10. Update links: `README.md:39`, `docs/src/guide/x2cui.md:405-409` and
    `site/src/content/slides/packages-08-x2cui.md:15`.
11. Rename `site/tests/demos-browser.mjs` to `apps-browser.mjs` and the
    `test:demos` script to `test:apps`. Point them at the new routes.

**Checks.**

- `npm --prefix site test`, `make site-check` and
  `node site/tests/apps-browser.mjs URL` pass.
- Run both copies of the verifier's page list against `site/dist`: the
  list on `origin/main` and the new list. Every path exists.
- Each of the 39 Nature pages and four app pages runs its program.
- `/demos/gallery/buttons/` lands on `/examples/apps/gallery/buttons/`.

### A5. Header and footer

1. Change the navigation in `SiteHeader.astro:60-73` and
   `docs/theme/index.hbs:170-183` as 4.7 says.
2. Add `source` and `cheatsheet` to `SiteFooter.astro` and to
   `docs/theme/index.hbs:265-274`.
3. Adjust the media rules in `docs/theme/header.css:114-225` for five
   links.
4. Change the required links at `check-built-site.mjs:387` to `/` and
   `/#install`.
5. Link the cheatsheet from `/tour/` and from `docs/src/index.md`.

**Checks.** `make site-check` passes. The header fits on one line at
1280, 820 and 390 px on the home page, a Tour page and a book page.

### A6. Home

1. Change `index.astro` as 4.5 says.
2. Delete what nothing renders afterward: `FeatureCarousel.astro`,
   `ExamplePanel.astro`, `site/src/lib/carousel.ts`, and the carousel
   rules in `global.css`. Keep `HomeIntroduction.astro` only if it
   still renders the essay.
3. Update `site/tests/x2c-excerpt.test.mjs` and the home assertions in
   `playground.test.mjs`.
4. Update the home paragraphs of `site/README.md` (lines 119-198).

**Checks.**

- `npm --prefix site test` and `make site-check` pass.
- Loading `/` requests no `.wasm` file and nothing under
  `examples/run/`.
- Run on each hero tab shows a running program. Run on each value
  panel prints the expected output.
- Report the height of `/` at 1280 px wide, against 6,708 px today.

### A7. Edit in place

**Precondition.** x2c.build serves embed mode. This command prints 1:

```sh
curl -s "https://x2c.build/ide/?embed=1" | grep -c 'id="canvas"'
```

1. Add `ideUrl` to `site/site-config.mjs`, from `SITE_IDE_URL` or the
   default. An empty value removes every Edit button.
2. Add `site/src/lib/edit-panel.ts` and the Edit, Close and Expand
   controls in `RunPanel.astro`, as 4.6 says. Encode the payload in
   the browser with `CompressionStream`.
3. Add a `prompt` field to the 21 slides marked E. Move the one
   existing prompt, for `magic/fields`, from `Try.astro` if that file
   still exists. Draft the other twenty.
4. Send `Example action` with `edit`.
5. Update `site/README.md`.

**Checks.** Build the IDE bundle locally (`make ide-bundle`), serve
`site/ide/dist` on port 8100, and build the language site with
`SITE_IDE_URL=http://127.0.0.1:8100/ide/`.

- Edit on `love/values` opens the IDE with the lesson's complete
  source. Changing a string and pressing Run prints the change.
- Edit on `magic/extensions` and on `/examples/nature/hp/` builds and
  runs the app.
- Close restores the static panel. Edit on a second lesson closes the
  first.
- The page keeps keyboard focus and scroll position when the frame
  loads.
- At 390 px wide, Edit opens expanded and Close returns to the lesson.
- With `SITE_IDE_URL=` the built pages contain no Edit button.
- The local test is same-site. After Gary asks for staging, repeat the
  first three checks on `staging.x2c-lang.dev` in Chrome and Safari.
  That is the first test with the IDE in a frame from another site.

### Follow-up, not part of this plan

After a release puts the new verifier on `main`: delete
`site/public/demos/`, and decide whether the forwarding pages stay.

## 7. Copy

Agents draft and Gary edits. All new sentences live in these files.

| File | New copy |
| --- | --- |
| `site/src/content/slides/*.md` | 20 `prompt` lines |
| `site/src/pages/tour/index.astro` | Introduction to the Tour |
| `site/src/pages/examples/index.astro` and the three shelf indexes | One or two sentences per shelf |
| `site/src/pages/index.astro` | Strip labels, panel captions, link text |
| `site/src/content/packages.md` | None. The list reuses slide titles. |

Reuse existing titles and prose everywhere else. Each pull request
lists its new sentences in one table in its body. Follow the marketing
design system: lowercase navigation, no "we", no exclamation marks, and
"cheatsheet" as one word.

## 8. Working rules for the executing session

- **Skills.** Load `execute-x2c-plan`. Load `orchestrate-x2c-work`
  before using implementation workers.
- **Delivery.** One ready pull request per change, targeting `dev`,
  enrolled with `tools/integrate-dev.py submit`. Do not merge `dev`,
  run the gate or push `dev`.
- **Evidence.** Each pull request reports the commands under "Checks"
  and their results. `site/` is not gated, so these checks are the
  proof.
- **Preview.** Before submitting a change that alters what a visitor
  sees, give Gary before and after screenshots at 1280 and 390 px.
- **Publication.** Staging and promotion follow the website-only path
  in [agents/releasing.md](../agents/releasing.md). They need Gary's
  request. Approval of this plan is not that request.
- **Shared files.** The x2c.build plan's change B1 edits
  `site/astro.config.mjs`, `site/src/lib/example-catalog.ts`,
  `site/site-config.mjs`, `site/scripts/build-book.mjs`,
  `site/package.json`, `site/README.md` and
  `.github/workflows/staging-website.yml`. B1 also creates `site/ide/`;
  create nothing there. If B1
  is not on `dev` yet, leave the `/try` code in those files untouched
  and rebase when it lands.
- **Stop conditions.** Stop and report if a console lesson that runs
  today fails to run after a change; if the built site fails either
  copy of the verifier's page list; or if A1 exceeds its time limit.

## 9. Not in this plan

- The IDE, the player, share links and x2c.build.
- New lessons, new example programs, or edits to any file under
  `examples/` other than `gallery.json` and `cbn/web.mk`.
- Data files in the editor. Three lessons stay Run only for that
  reason.
- A two-column Tour layout with a fixed panel.
- Rewriting the essay, the FAQ or About.

## Plan review

- **Trusted facts.** `inSection()` already selects and orders the 27
  lessons; the Tour reads it and adds no membership flag.
  `nativeReason` and the playground selection already decide which
  lessons run; the panel reads those results. The loader page already
  checks browser features; the panel does not check them again.
  `tools/check-gallery-examples` already ties slides to programs.
- **Deleted and reused.** The plan deletes 31 slides, two lesson
  chapters, the carousels and their script, the `/playground/` page,
  and, under A-4, the threaded browser build. It reuses the lesson
  renderer, the console runner, the x2cui web rule, the loader page,
  `GeneratedSource` and the demo pages. New lasting pieces are: the
  run panel (one renderer where three pages each had their own), the
  program list for the app build (the two-item table grown to 45), the
  forwarding component (old public URLs), the Nature group table (the
  manifest has no group column), and the poster script with its images
  (the page must show something before any download).
- **Idiomatic x2c.** No x2c source changes. The Makefile change is one
  `mkdir`. `examples/cbn/web.mk` follows `examples/ide/build.mk`.
- **Validators and diagnostics.** One test: every Nature program in the
  manifest appears once in the group table. It protects against a
  program that silently has no page. There are no new runtime checks,
  no negative fixtures and no new gate. A-5 records the one process
  cost: a longer site build.
