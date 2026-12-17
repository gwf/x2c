# Wave 4. Reuse, portability and browser translation

The largest measured saving came from using the interface the package
already writes. Wasm made two other things possible. One precompiled
project helper ran on two operating systems. A browser translated x2c
source to C without sending the source to a server.

## Why four UI applications repeated 1,956 calls

The [package recipe](../../packages/x2cui/Makefile#L17-L21) passes
`-I $(CUI_INCLUDE)` in both `PACKAGE_X_FLAGS` and `PACKAGE_C_FLAGS`.
[Package translation](../../packages/package.mk#L142-L146) uses the first
set. The [consumer build](../../packages/package.mk#L195-L197) uses both.

The compiler records the [ordered include roots](../../src/collect/interfaces.x#L391-L412)
in each .xi file. With two entries for CUI, the consumer misses the
interface built with one. The [package import](../../src/collect/packages.x#L78-L92)
then walks the package entry again. This calls `x2cui_method` 372 times
and `x2cui_form` 117 times for each consumer.

The [candidate patch](project/x2cui.patch) removes the second shared
`-I` from the package Makefile. The first one and the explicit C include
directory remain. The patch is a separate file. The experiment does not
apply it to the checkout.

| Application | Original calls | Single CUI root |
| --- | ---: | ---: |
| counter | 495 | 6 |
| todo | 513 | 24 |
| mail | 515 | 26 |
| orders | 515 | 26 |
| Total | 2,038 | 82 |

The [comparison](project/reuse.py) prepares a disposable x2cui package.
It gets each build command from Make, then compares it with the same
command minus the repeated pair. A temporary helper counts calls in
separate runs. For timing, the driver restores the exact helper from
[PR 867](https://github.com/gwf/x2c/pull/867) and warms both project caches.
Each sample starts four fresh consumer builds in order, with no previous
consumer objects. It includes translation, C compilation and linking.
Package preparation and screenshot checks are outside the timer.

| Pair | Original, seconds | Single CUI root, seconds | First variant |
| --- | ---: | ---: | --- |
| 1 | 8.472 | 6.795 | Original |
| 2 | 8.506 | 6.865 | Single |
| 3 | 8.500 | 6.896 | Original |
| 4 | 8.371 | 6.893 | Single |
| Median | 8.486 | 6.879 | |

The generated C and headers matched byte for byte at identical output
paths in every run. The offscreen PNGs for todo, mail and orders also
matched. The counter executable was built only. These are macOS arm64
measurements of four examples with one prepared package.

We also applied the patch to a fresh temporary package and rebuilt it.
The x2cui `make check` target passed, including 55 tests with 252
assertions, the rejected literal checks and all 233 scenes. Every scene
rendered and matched its corresponding component.

There is a separate rule for ordinary source includes. A declaration
can change `meta static` state. The [collection cache](../../src/collect/cache.x#L82-L94)
repeats that work to reproduce its effects. The existing
[counter probe](../../unittest/probes/run-header-cache.sh#L1421-L1456)
still returned 4 in both translation units. Do not generalize the
package result into a rule that skips arbitrary compile-time code.

## One project helper on macOS and Linux

[The portable helper test](project/prepared.py) deliberately omits the
prepared package interfaces so the consumer has to call the generators.
It compiles the project helper once on macOS arm64. The same 556,981-byte
file loaded in Wasmtime 50 on macOS and Ubuntu 24.04 arm64. Its SHA-256
was `7552be2c7a83f4fe808309ea6fb7f35e0778d6df414eeed69ffcf11dd61bb91c`.
The digest identifies this run. Temporary source paths affect the bytes.

The private compiler still scans the project sources. For the prebuilt
path it uses each provider's position in the scan as its table number
and skips the native project build. A failing meta C compiler records any
invocation. None occurred and no native meta cache appeared on that path.
The harness itself needs a host toolchain for setup and the native control.

| Example | Calls | Live compiler queries | Values with a different source path on Linux |
| --- | ---: | ---: | ---: |
| counter | 495 | 3,561 | 342 |
| todo | 513 | 3,743 | 342 |
| mail | 515 | 3,763 | 342 |
| orders | 515 | 3,730 | 342 |

On each host, the native and Wasm translations produced identical C,
headers, compiler requests and diagnostics. Inside quoted syntax, some
Wasm replies still refer to the producer's absolute source directory.
After replacing only that directory in file fields, all reply bodies
matched. The driver performs this comparison after translation. It does
not rewrite what the compiler receives.

A distributable artifact would need stable source references and a way
to match provider tables, source revisions and build options to the
consumer. This probe uses trusted, fixed sources and the successful
tables of one project. It does not implement package installation,
foreign dependencies, arbitrary provider order or a general fallback.

## Editing x2c inside the browser

[The builder](browser/build.py) compiles stage zero's generated C and
the runtime to Memory64 with Emscripten. It packs the compiler, library
sources, headers and [editor](browser/editor.html) into one HTML file.
The tested module was 10,537,769 bytes. The page was 14,130,643 bytes.

Each translation runs in a new Web Worker. The worker writes the editor
contents into an in-memory filesystem, runs serial `x2c translate` and
reads the generated files. Stop terminates the worker. Reset restores
[foreach.x](../../examples/foreach.x) and translates it again.

A Linux x86-64 probe first translated the example under Node. On macOS
we loaded the self-contained page over loopback in headless Chromium 159.
The browser produced the same 917-byte C file and 192-byte header as
native stage zero. With networking disabled we changed 3 to 97 in the
List. The resulting 918-byte C file and 192-byte header again matched.
An incomplete function produced the native parse diagnostic. Reset,
Stop and a subsequent translation all worked.

The page reported 1,009 ms for the first translation and 992 ms for the
edit. These are single observations including worker startup and excluding
the initial page load. The page translates a single source to C. It has
no C compiler or linker for running that output. The test did not use
host preprocessing, project helpers, native libraries or parallel builds.

## Reproduce

Use the [Wave 3 prerequisites](project/README.md#reproduce), including
a stage zero build and the Git object for the corrected query cache.
Use an already installed CUI dependency for the package runs. Run these
commands from the checkout root on the Mac.

```sh
p=$(python3 -B packages/tools/deps.py path packages/x2cui/dependency-darwin.json prefix)
api=/opt/homebrew/opt/wasmtime
d=$(mktemp -d /tmp/x2c-wave4.XXXXXXXX)
python3 -Bu experiments/wasm/project/reuse.py "$p"
python3 -Bu experiments/wasm/project/prepared.py "$api" "$p/include" --emit "$d/project.wasm"
python3 -B experiments/wasm/browser/build.py "$d/x2c-translator.html"
```

On the second host, use the same sources and the same four pinned CUI
headers. Set `api` to the local Wasmtime C API prefix and `include` to
the directory containing `cui/`. Copy the original module there unchanged.

```sh
python3 -Bu experiments/wasm/project/prepared.py "$api" "$include" --use /tmp/project.wasm
```

Open the generated HTML in a browser with Memory64 and Wasm exception
support. To reproduce the loopback test, serve only the directory
containing the HTML and visit the local address printed by Python.

```sh
mkdir "$d/site"
cp "$d/x2c-translator.html" "$d/site/index.html"
python3 -m http.server 0 --bind 127.0.0.1 --directory "$d/site"
```
