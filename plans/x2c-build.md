# x2c.build: a separate project that uses x2c

> Status: Gary decided on 2026-12-22 that x2c.build is a separate
> project. This record replaces the plan that split the work between
> `gwf/x2c` and `gwf/x2c-build-pages`. The interface in section 2 is
> implemented, and section 3 removed the IDE from this repository.
> Companion: [site-revision.md](site-revision.md).

## 1. Repositories

| Repository | Visibility | Holds |
| --- | --- | --- |
| `gwf/x2c` | Public | The language, runtime, x2cui, browser toolchain, app packager and example programs |
| `gwf/x2c-build` | Private | The IDE, player, site pages, tests, and the build and publish commands |
| `gwf/x2c-build-pages` | Public | The built site |

The dependency goes one way. `gwf/x2c-build` names one `gwf/x2c` commit
and builds against it. Nothing here refers to a file there. Its plan
owns the IDE, the player and publication.

## 2. Interface

[wasm/README.md](../wasm/README.md) describes what a browser project in
another repository uses: `make browser-sdk`, `APP_DIR` in the x2cui
Makefile, the Home Screen packager and the example catalog.

**Trust review, 2026-12-22.** The loaders passed ordinary
JavaScript objects as imports, so a program could also import names that
every object inherits. Gary chose an import
check over a sandboxed frame. `wasm/ui/display.mjs` and
`wasm/editor/engine.mjs` now refuse a program that imports anything but
the functions they provide. The check covers graphical programs, console
programs and the project helper that runs meta functions during
translation.

With the check, a graphical program reaches 400 named functions plus
`__ide_poll` and `__ide_yield`. A console program reaches the WASI
functions in `engine.mjs` and stubs that throw. A project helper adds
`push` and `pull`. From reading the source, none evaluates a string as
JavaScript, opens a window, or uses origin storage. The two `fetch(`
sites in `ui/host.mjs` load the program file and are not imports. File
calls use an in-memory file system. A program can still show a browser
prompt, ask for the microphone (the browser asks the visitor first),
and set a cursor image, whose address the browser may request.

## 3. Remove the IDE from this repository

Done on 2026-12-22, after the first publication of x2c.build.

1. Delete `examples/ide.x`, `examples/ide/`, its manifest row, and its
   page, scripts and suites under `site/`.
2. Stop building `/try/`, `/try/classic/`, `/app/`, `/try/app/` and
   `/flight/`. Existing staging links and Home Screen icons stop
   working. Keep the classic editor's modules under `wasm/`.
3. Remove `X2C_TRY_DIR` and its steps in `staging-website.yml`.
4. Keep `home-screen-browser.mjs` and `paired-home-screen.mjs`. They
   test the packager.
5. Update the READMEs, the release documents and the status blocks of
   `try-ide.md`, `try-apps.md` and `try-install.md`.

## 4. Site revision

[site-revision.md](site-revision.md) needs these edits.

- Read program titles from `examples/cbn/labels.json`.
- Follow the second makefile described in `wasm/README.md`, because
  `examples/ide/build.mk` leaves the repository.
- Use a local x2c.build site for the Edit checks, in place of
  `make ide-bundle` and `site/ide/dist`.

## 5. URL contract

Both plans rely on these forms. Other sites may use them.

| Form | Meaning |
| --- | --- |
| `/ide/` | The IDE with its catalog. |
| `/ide/?open=PATH` | Select a built-in starter such as `packages/x2cui/examples/counter.x`. The other two starters are `hello.x` and `foreach.x`. |
| `/ide/?name=NAME#src.PAYLOAD` | Open one extra document. The visitor chooses when to run it. |
| `/ide/?name=NAME#bundle.PAYLOAD` | Import a copy of a project and select its entry point. The visitor chooses when to run it. |
| `/ide/?embed=1` (with any form above) | The same, arranged for a frame. It starts with the sidebar and Build closed. |
| `/app/?app=NAME` | The player with the current catalog build of `NAME`. |
| `/app/?app=NAME#src.PAYLOAD` | The player with a shared program. It builds after the visitor accepts the trust notice. |
| `/app/?app=NAME&build=DIGEST` (with or without a fragment) | An install link. The player checks the digest. |

- `NAME` matches `^[a-z0-9_-]{1,32}$`.
- Encode source as UTF-8, gzip it and use base64url without padding.
  Each file is limited to 65,535 bytes.
- For a project, encode the JSON object `{format:"x2c-source-1", input, files}`
  the same way. Use `local/` paths ending in `.x` as keys in `files` and
  set `input` to the entry path. Include only the sources the app needs.
  Limit the JSON to 990,000 bytes and 1,024 files.
- [The SDK manifest](../wasm/ui/README.md#embed-the-sdk) identifies
  downloadable assets, the runtime and the binding data used by the player.

## Plan review

- **Trusted facts.** Git records the commit that `gwf/x2c-build` uses.
  No version file repeats it.
- **Deleted and reused.** `browser-sdk` runs two existing commands.
  `APP_DIR` extends the existing browser rule. Section 3 deletes the
  IDE and both old editors.
- **Idiomatic x2c.** No x2c source is redesigned.
- **Validators and diagnostics.** The import check protects the page
  from a program that names a function it was not given. There is no new
  gate.
