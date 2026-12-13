# Wave 10. Use the packaged x2cui helper on the first run

Build the [UI preview](ui/README.md) and open
`/try/?example=x2cui/counter`. Change `clicks++` to `clicks += 7` before
the first **Run**. Click **Add one**. The counter advances by seven.

| Footer | What the browser did |
| --- | --- |
| Packaged helper | Loaded the SDK helper for the first translation. |
| Reused helper | Used the helper saved by a previous translation in this tab. |
| Built helper | Compiled and linked the helper from source. **Run All** always takes this path for the counter. |
| Reused executable | Ran the last compiled program again with fresh state. |

## What ships with the SDK

The [packager](ui/package.mjs) uses Node to translate the stock counter
with the same [Wasm translator](browser/translate.mjs), compiler bytes,
options and virtual paths as the browser. It saves the helper, its
directory, the dependency manifest and the toolchain identity in
`ui/helper.gz`. The 749,805-byte module and metadata occupy 319,787 bytes
together after gzip. All four UI examples use this helper.

The browser loads this file only for an x2cui translation without a
current saved helper. **Run All** bypasses both. The [project host](browser/project.mjs)
applies the [Wave 9 checks](wave9.md). x2c still selects the directory
and verifies the dependencies. Each translation instantiates the helper
afresh and resolves queries against the edited source. Wave 10 loaded
Clang and LLD before translation. [Wave 17](wave17.md) defers that work
when the compiler accepts the helper.

## First run on December 13, 2026

I packaged the SDK with Node 26.12.1. In headless Chromium on macOS,
I tested five counter variants with
different headings and increments. Each run used a new browser context
on a local HTTP server. I alternated which button I pressed first in
each pair. The generated C and headers matched within every pair.
Both paths made 3,561 compiler queries per counter. Orders, Mail and
To Do also produced identical C and headers in one pair each.

| Median of five first runs | Run All | Run |
| --- | ---: | ---: |
| Translate | 6,818 ms | 2,584 ms |
| Translate through runtime initialization | 7,468 ms | 3,226 ms |

The second row sums the four editor timings per run before taking the
median. It excludes painting. Totals ranged from 7,352 to 7,780 ms with
**Run All** and 3,200 to 3,266 ms with **Run**.

The optional [browser test](../../site/tests/try-browser.mjs) checks
on-demand loading, edits, button clicks, a complete rebuild and a missing
helper. I also changed the toolchain identity, a dependency digest and
the encoded module separately in memory. Each case rebuilt the helper
and produced the same C and header. A second translation reused that build.

Adding `meta int hop(void) => 17;` to the counter forced a new helper
build. The application ran. Calling `$hop()` in the button handler
exposed an existing limitation. Both Wave 9 and Wave 10 reported
`package 'x2cui' has no public name 'App'` while translating the helper
unit. **Run** and **Run All** gave the same diagnostic in Wave 10.

## Separate check of the LLVM resource archive

In a local test I replaced the 29,634,560-byte `llvm-resources.tar`
response with a 1,024-byte empty tar. Both [bootstrap generations](bootstrap/README.md)
matched the recorded 6,271,081-byte compiler's SHA-256. The Wave 10
browser test passed with both archives, including 46 console examples,
Lisp and all four x2cui examples. A scratch copy of the SDK using the
empty tar also produced an identical `helper.gz` with the original
toolchain identity. The preview still serves the complete archive.
These checks cover the tested inputs only.
