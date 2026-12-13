# Wave 9. Reuse a compiled helper across browser edits

Build the [x2cui preview](ui/README.md) and open
`/try/?example=x2cui/counter`. Press **Run All** once. Change `clicks++`
to `clicks += 7`. Press **Run** and click **Add one**. The count is 7.
The footer shows **Reused helper** and the number of compiler queries.

| Action | Work performed |
| --- | --- |
| Translate | Translate the source again. Check the previous helper if available. |
| Compile | Use the current C or translate first, then compile and link. |
| Run after editing | Translate, compile, link and run. Reuse the helper if x2c accepts it. |
| Run or Restart without edits | Use the saved executable with fresh state. |
| Run All | Start from source and build the helper again. |
| Reset | Restore the example and clear the saved helper and executable. |

## What can cross a translation boundary

The [editor](browser/editor.js) keeps at most one compiled
`WebAssembly.Module` for a helper, its byte count, the manifest, the
compiler-selected directory and the toolchain identity. The browser
copies this entry into the next translation worker. A successful
translation returns the helper it used. A failed translation or one
without a helper clears the entry. Nothing is written to browser storage.

1. At packaging time [toolchain.py](browser/toolchain.py) hashes the
   Clang distribution, build scripts, headers, startup objects and runtime
   archives. The optional [UI package](ui/package.mjs) also identifies
   its helper headers and package sources. A change to either identity
   prevents reuse. The application still links with the UI libraries
   after every edit.
2. [project.mjs](browser/project.mjs) restores just the manifest in a
   fresh filesystem. The existing [compiler](../../src/meta-project.x)
   chooses the directory from the compiler identity, options, packages
   and source files that supply meta code. Its `_current` function checks
   coverage and dependency digests, including missing search candidates.
3. If x2c rebuilds the helper, the [private adapter](browser/meta.py)
   writes a new `sources` file. On the first call, the browser compiles
   those groups and the dispatch table. It uses the previous module only
   when the directory matches and x2c skipped that build.
4. Each translation creates new compiler and helper instances. Calls in
   that translation share helper globals. The next translation starts
   with fresh globals and asks its own compiler for type information.
   **Stop** can still terminate the worker during a meta call.

The four UI examples use the same package helper. Editing a file that
itself defines meta code can invalidate the entire helper even if only
the program body changed. The browser does not cache individual objects.

## Checks on 2026-12-13

In headless Chromium on macOS, I started the counter once, then changed
its heading and increment five times. For each edit I used **Run**, then
**Run All** on the same text. Both paths produced identical C and headers
for all five edits and made 3,561 compiler queries per translation.
The two paths also agreed for Orders, Mail and To Do.

| Median for five counter edits | Run All | Run |
| --- | ---: | ---: |
| Translate, including the helper | 8,982 ms | 3,077 ms |
| Translate through runtime initialization | 9,886 ms | 3,800 ms |

The second row sums the four editor timings per run before taking the
median. It excludes painting. Totals ranged from 8,002 to 10,538 ms for
full builds and 3,450 to 4,682 ms with reuse. The first build still
requires the entire helper. These measurements apply to the browser.

An earlier prototype kept the translation worker alive. After six
heading translations and four seconds idle, its Chromium child processes
had 1,809 MiB of combined resident memory. The same check with disposable
workers measured 1,182 MiB. These are single process-tree observations.
They include browser overhead and can count shared pages more than once.

The optional [browser test](../../site/tests/try-browser.mjs) runs the
existing [meta globals fixture](../../unittest/compiler-fixtures/meta-globals.x)
twice. The first three compile-time increments return 11, 12 and 13
both times. Editing the initializer from 10 to 20 forces a build and
returns 21, 22 and 23. The test also changes a running counter from
steps of seven to steps of nine and checks a full rebuild.

The [query example](callbacks/score.x) made eight compiler queries on
both translations. Changing `String Name` to `int Name` changed the
output from `1 128 128 128` to `0 0 0 0`. Switching between two packaged
system archives forced a build after each switch. The next translation
with the same archive reused the helper.
