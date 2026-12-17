# Wave 17. Translate without loading LLVM

**Translate** now produces C and a header for the edited x2cui counter
without downloading Clang, LLD or the C headers and libraries in
`sysroot.gz`. The same applies to ordinary console programs and to
metaprograms with a reusable helper. **Compile** still needs the C tools.
**Run All** still builds the helper from scratch when the program uses one.

## Site editor on December 13, 2026

I compared [Wave 16](wave16.md) with this build in Chromium 159 on
macOS arm64. Each row covers five pairs of translations. I alternated
which version ran first and used a fresh browser context for every run.
Elapsed time starts before worker construction and ends when the editor
receives the C and header. Both outputs matched byte for byte in every pair.

| Input | Wave 16 files | Wave 17 files | Wave 16 bytes | Wave 17 bytes | Wave 16 median | Wave 17 median |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Foreach](../../examples/foreach.x), no helper | 12 | 5 | 89,685,731 | 10,999,996 | 448 ms | 337 ms |
| [Counter](../../packages/x2cui/examples/counter.x), packaged helper | 15 | 8 | 90,301,451 | 11,615,731 | 1,224 ms | 1,109 ms |
| [Fields](../../examples/magic/fields.x), new helper | 12 | 12 | 89,685,731 | 89,686,688 | 962 ms | 1,231 ms |

The counter increment ranged from 7 through 11. Each translation made
218 queries. The byte counts sum the requested files on a loopback server
without HTTP compression. They include the gzip archives as stored, exclude
the editor page and HTTP headers, and stop before compiling the application.
The seven files omitted in the first two cases totaled 78,686,760 bytes
in Wave 16. They include the JavaScript loader itself.

## Cost of a new helper

The [packager](browser/toolchain.py) now writes the identity of the C
toolchain into the [project host](browser/project.mjs). This lets the
worker compare a saved or [packaged helper](wave10.md) against the build
and UI headers before downloading LLVM. x2c still checks the manifest
and determines which helper to use. The two builds used byte-identical
`compiler.wasm` files. No compiler or library source changed.

The first project call is synchronous. If the UI package is unavailable,
the worker prepares the tools up front. Otherwise, if x2c requests a new
helper while the tools are absent, the [worker](browser/translate.mjs)
stops before executing the helper. It starts translation once more with
fresh memory and files, this time with the tools ready. It retains the
compiled x2c module, bytes, interfaces and UI headers. No user helper
runs twice. Ordinary diagnostics do not trigger a retry.

This extra work cost 269 ms in the Fields comparison. The worker cannot
tell from the selected example whether an edit needs a new helper.
Loading the tools for every edit would lose the savings for Foreach.
Suspending the call would require a different compiler host interface.

## Compressed Safari kit

I ran both [kits](phone/README.md) on the Mac over loopback in separate
Chromium contexts with the step changed to 9. The server compresses Wasm.
I summed the response body lengths once per distinct asset URL, including
the page and the initial List probe. These are desktop measurements.

| Cumulative unique file bytes | Wave 16 | Wave 17 |
| --- | ---: | ---: |
| Through counter translation | 33,791,306 | 4,838,524 |
| Through application startup | 40,872,343 | 40,873,521 |

The cost moves to **Compile C** for a complete build. Someone opening
an [exported application](ui/export.md) needs neither compiler.
This test did not run the compiler on an iPhone.

## Reproduce and check

Follow the [UI build](ui/README.md#build-the-local-experiment). Open
the network panel, change the increment and press **Translate**.
Check for **Packaged helper** and no requests for `clang/` or `sysroot.gz`.
Press **Compile** to see the first tool requests. The
[optional browser test](../../site/tests/try-browser.mjs) also checks
ordinary source, saved helper reuse and a same-length edit that requires
a new helper.

- With all seven C tool requests blocked, the edited counter translated
  twice, first with the package and then with the saved helper.
- I separately removed the package, changed its toolchain identity,
  damaged its manifest, damaged its Wasm and changed the UI header
  identity. In each case the first translation rebuilt the helper and
  the second reused it. Across the pair the worker requested the seven
  C tool files once each. Both translations returned identical C and
  headers to the working package and made 218 queries each.
- All 46 editor examples matched expected output. The Lisp session,
  Stop, diagnostics, helper replacement, four UI applications and
  offline HTML export passed. In the standalone [meta editor](browser/meta.md),
  Score built a helper, reused it without tool requests and printed
  `1 128 128 128`.
- I extracted the new kit, checked the QR code against the local URL and
  ran the [phone test](../../site/tests/phone-browser.mjs) in Chromium.
  Both edited builds used the packaged helper and made 232 queries each.
  Simulated touch, keyboard input, diagnostics and reset passed.
