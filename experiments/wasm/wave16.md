# Wave 16. Reduce browser compiler memory

The [site editor](wave7.md) and [Safari kit](phone/README.md) now load
the ordinary unit interfaces that x2c writes for the runtime and x2cui.
Each edit still starts a fresh translator with its own filesystem.
No compiler, library, package source or project helper protocol changed.

## Results on December 13, 2026

I compared the Wave 15 kit with this build in Chromium 159 on macOS arm64.
The first input was the two-element List in the phone test. The second
was [counter.x](phone/counter.x) with the increment changed from 7 to 9.
Both counter builds used the packaged project helper.

| Measurement | Wave 15 | Wave 16 |
| --- | ---: | ---: |
| List translation, x2c linear memory | 184.38 MiB | 48 MiB |
| Counter translation, x2c linear memory | 265.50 MiB | 144 MiB |
| Counter, separate helper linear memory | 64 MiB | 64 MiB |
| Counter, queries to x2c | 3,575 | 232 |
| List translation, median elapsed time | 1,076 ms | 353 ms |
| Counter translation, median elapsed time | 2,892 ms | 1,331 ms |

Each pair used a new browser context for each version on a loopback HTTP
server. I alternated which version ran first across five pairs. Times
start before worker construction and end at receipt of the generated C
and header. They include tool loading and exclude compiling the application
and running it. The counter ranged from 2,633 to 3,055 ms in Wave 15
and 1,269 to 1,362 ms in Wave 16. These are desktop measurements.

The [kit](phone/memory.mjs) samples the exported Wasm memory size when
each stage finishes. This includes unused capacity. It excludes JavaScript,
compiled machine code and other browser allocations. The sizes cannot
establish peak process memory or whether iOS will retain the tab.

## Why memory fell

The previous build started at 128 MiB and normally grew by 20 percent.
The [builder](browser/build.py) now starts at 48 MiB and requests 8 MiB
growth steps. A larger single request can grow it further. The 16 MiB
stack and growth limit are unchanged. Without interfaces, this new build
still reached 168 MiB for the List and 252.75 MiB for the edited counter.

The larger saving came from skipping repeated collection of declarations.
In a separate Node diagnostic build I enabled `X2C_SCOPE_ACCOUNTING=1`
before runtime initialization and sampled `Scope_stats()` after translation.
With the old growth settings, the peak live payload requested through
Scope fell from 102.51 to 16.80 MiB for the List. For the original
step-7 phone counter, it fell from 147.81 to 75.57 MiB. These counter
runs rebuilt the project helper. Scope excludes allocator overhead and
unmanaged storage. The diagnostic exports stay out of the packaged SDK.

The [worker](browser/translate.mjs) also compiles the downloaded byte
array directly. MEMFS uses the same array for the executable that x2c
hashes. This removes the Blob URL and a separate copy of 10,537,081
bytes. Those bytes were outside the linear memory readings.

## Packaging and fallback

Follow the [UI preview build](ui/README.md#build-the-local-experiment).
The optional site build uses Node to run the exact Wasm compiler on the
units listed by `tools/sources.sh`. Packaging adds translation work on
the host and an extra compressed download for each kind of editor input.

| Requested archive | Contents | Gzip bytes |
| --- | --- | ---: |
| `interfaces.gz` | 81 runtime units | 374,157 |
| `ui/interfaces.gz` | 81 runtime units and eight x2cui units | 500,137 |

The [packager](browser/interfaces.mjs) generates the runtime interfaces
twice because the UI has different include roots. x2c checks those roots,
compiler identity, source and dependencies through the existing
[interface reader](../../src/collect/interfaces.x). The UI build reads
its own runtime interfaces before translating the package. Applications
still use the original sources and the existing helper manifest.
**Run All** rebuilds the project helper. The packaged interfaces remain
available as they would in a normal stage directory.

When the archive was missing, failed gzip decoding or contained interfaces
from a different compiler identity, x2c translated the sources. Both
test inputs produced the same C and headers as Wave 15 in all three cases.
The [optional editor test](../../site/tests/try-browser.mjs) also compares
an edited counter with and without the UI archive.

## Other checks

- The stock counter, orders, mail and todo produced byte-identical C and
  headers across versions. Their x2c linear memory sizes were 144, 152,
  152 and 144 MiB respectively, down from 265.50 MiB each.
- All 46 editable examples matched expected output. Lisp state and restart,
  meta globals, helper replacement, offline UI export and diagnostics passed.
- The [host-assisted proof](bootstrap/README.md#rebuild-with-host-emscripten)
  ran two complete translations with the smaller initial memory. Each
  stage matched all 342 bootstrap C and header files. Both Wasm compiler
  images were byte-identical at 10,537,678 bytes.
- The separate [browser bootstrap](bootstrap/README.md#rebuild-in-a-browser)
  used its existing seed and linker settings with the updated preview.
  Chromium matched the reference translations and linked 147 objects
  per generation. Both generations finished in 128.1 seconds total and
  produced byte-identical 6,271,081-byte compilers.
- I extracted the updated Safari kit on the Mac, ran the launcher with
  `--local` and decoded the QR code. It matched the printed URL.
  Chromium passed both edited builds, touch and keyboard simulations,
  diagnostics and reset. I stopped the kit server after the checks.
- The standalone translator embeds its compiler and reads sources without
  interface archives. It translated an edit offline after loading over
  loopback. Direct `file:` loading failed to start the module worker in
  both the earlier and current Chromium tests. Use the local server.
