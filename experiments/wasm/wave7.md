# Wave 7. Interactive programs and self-hosting

The [site editor](../../site/src/components/Try.astro) and standalone
[playgrounds](browser/README.md) share the editor controller, translator,
project helper host and execution worker. The site downloads the compiler
and LLVM assets on first use. Opening an example only loads its source.
The original Run action on an example page still uses the prebuilt module.

The [bootstrap proof](bootstrap/README.md) ran entirely in Chromium
after initial packaging. Both browser-built compilers were byte-identical.
The [x2cui experiment](ui/README.md) used Wasm build tools under Node
and ran the resulting counter in Chromium. That test used a reduced package
interface and prebuilt UI libraries. [Wave 8](ui/README.md) uses the full
package and builds edited programs in the browser.

## Build a local preview

Keep the generated files in a separate local output directory. Do not use
the same output for a public build. The editor has no navigation link.
Open its URL directly. The browser SDK build uses npm pack and tar for
the pinned YoWASP Clang archive. The optional UI export also needs fflate
0.8.2. Set `npm_config_offline=true` to require the cached archives.

Use the [Wave 6 prerequisites](browser/meta.md) and the
[site prerequisites](../../site/README.md). From a fresh worktree, run
the following commands at the root. Use an absolute path for the assets.

Use a fresh Git checkout with the site dependencies available. The SDK
and bootstrap scripts use `git ls-files`. A source archive alone will fail.
If the gallery reports that another compiler built `autodiff`, the package
build below uses the checkout's stage-zero compiler. Run the sequence in
a separate clone to leave existing package builds untouched.

The editor lists console examples from the precompiled program manifest.
Require precompilation so missing tools stop the build before Astro runs.

```sh
mkdir -p debug
make build-safe >debug/bootstrap.log 2>&1
make -C packages/autodiff build
d=$(mktemp -d /tmp/x2c-preview.XXXXXXXX)
python3 -B experiments/wasm/browser/build.py --site "$d/assets"
make wasm-runtime
(cd site && PLAYGROUND_REQUIRED=1 node scripts/playground-programs.mjs compile) &&
(cd site && X2C_TRY_DIR="$d/assets" node_modules/.bin/astro build --outDir "$d/preview")
python3 -B experiments/wasm/bootstrap/package.py "$d/preview/bootstrap"
python3 -B -m http.server 0 --bind 127.0.0.1 --directory "$d/preview"
```

The normal site build omits the editor and its links. Packaging the
[bootstrap experiment](bootstrap/README.md) is optional. Its worker loads
LLVM and the system headers from the sibling `try/` directory.
The [x2cui counter](ui/README.md) has separate build instructions.

Open `/try/`. Change `gusts` to `wind` and click **Run All**.
The field name in the output changes because the meta function reads
the struct fields during translation. **Translate** generates C and the
header. **Compile** stops after linking. **Run** reuses the executable
and builds any missing stages first.

For an optional headless check, run
`node site/tests/try-browser.mjs http://127.0.0.1:PORT/` with the server's
port. The test compares the output of each editable program against its
manifest entry. On this checkout 46 examples matched. The four prebuilt
examples that use data directories stay on the existing file-aware
runner. The editor has no general filesystem, packages or threads.

## Keep a program running

Open `/try/?example=lisp` and press **Run All**. Evaluate each line in
the same session.

```lisp
(defun square (x) (* x x))
(square 7)
(missing 1)
(square 8)
(print "hello")
```

The results include 49, an unbound-name error, 64 and a printed line.
Use up and down arrows to recall recent expressions. **Restart** creates
a fresh instance from the cached module. **Stop** terminates the worker.
Editing or switching source clears the executable and ends the session.

The [x2c program](browser/lisp.x) uses the existing Lisp implementation.
The [worker](browser/execute.mjs) keeps the Wasm instance between calls.
For each line it copies a UTF-8 string into the instance, calls
`lisp_eval`, reads the result and frees the two strings. Each call
returns control to the browser. There is no input pipe or blocking
`stdin` emulation. Regular console programs still receive EOF on stdin.
The worker streams output and limits writes to 1 MiB per action.

In a separate Node run, native x2c translated the same entry point.
Wasm Clang and LLD built the reactor. One instance evaluated 100,000
calls to `(square x)` with 500 interleaved unbound-name errors. Its
linear memory stayed at the initial 64 MiB. This test repeats the same
forms. Distinct forms and retained values can grow the heap.

Use trusted input. The [current build](wave11.md) packages about 89 MB of tools.
Review the browser distribution and third-party notices before any
public deployment. This experiment changes no production compiler,
runtime, package, release or CI files.
