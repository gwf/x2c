# x2c packages

These optional packages provide libraries and shared application capabilities
through x2c types and methods. C library packages preserve their native APIs. Choose a package for
its examples, then follow its README to install it or to prepare its
dependencies and run it from this checkout.

Releases publish prebuilt bundles for PCRE2, yyjson, libcurl, termbox2,
libuv, and BLIS on macOS (arm64, x86_64) and Linux (arm64, x86_64), and for
torch on macOS arm64 and Linux x86_64. Releases also include
[app_update](app_update/README.md), Autodiff, and the
[greet](../examples/packages/greet/) example as source packages.
SQLite and raylib have no release bundle. Build experimental `x2cui`,
`file_store`, and `gpu` from this checkout. `gpu/cui` combines the GPU
and x2cui presenters. Also build `app_crash` and `app_native` from this
checkout. Install the `file_store` bundle before building
[app_crash](app_crash/README.md). Install the x2cui, app_update,
file_store and app_crash bundles, in that order, before building
[app_native](app_native/README.md). Use `make python-wheel` to build
the [Python bridge](python/README.md).
[The package index](https://x2c-lang.dev/packages/index.txt) lists
each release's archives, and `x2c install <name>` installs one.

| Package | What it provides |
| --- | --- |
| [Autodiff](autodiff/README.md) | Dual numbers, generated derivatives, and a runtime tape; no external dependency |
| [PCRE2](pcre2/README.md) | Regular expressions, captures, and replacement |
| [yyjson](yyjson/README.md) | JSON documents, parsing, and writing |
| [SQLite](sqlite/README.md) | Databases, prepared parameters, and copied row Lists |
| [libcurl](libcurl/README.md) | HTTP requests and transfers |
| [termbox2](termbox2/README.md) | Interactive terminal applications |
| [BLIS](blis/README.md) | Matrix and vector operations |
| [libuv](libuv/README.md) | Event loops, processes, files, and networking |
| [raylib](raylib/README.md) | Images, charts, and optional desktop windows |
| [torch](torch/README.md) | Tensors, autograd, modules, optimizers, checkpoints, and TorchScript over libtorch |
| [app_crash](app_crash/README.md) | Local previews and dismissal of native OS crash reports, with an optional x2cui notice; built from a checkout |
| [app_native](app_native/README.md) | Single-window x2cui menus, About, native updates and crash notices; built from a checkout |
| [app_update](app_update/README.md) | Native app updates from GitHub Pages |
| [file_store](file_store/README.md) | Named byte files with conditional native and IndexedDB saves; built from a checkout |
| [x2cui](x2cui/README.md) | Windows and drawn UI components over CUI; built from a checkout on macOS and Linux |
| [gpu](gpu/README.md) | Experimental native and WebGPU rendering; built from a checkout |
| [gpu/cui](gpu/cui/README.md) | Experimental GPU presenter for x2cui; built from a checkout |

torch links libtorch dynamically, so its programs are not self-contained;
its README explains the required runtime libraries.

From the repository root, build x2c and the standard example executables for
the external library packages, without running tests:

```sh
make packages
./packages/termbox2/builds/game-of-life
```

Some examples read data files by paths relative to their package directory.
Run those with `make -C packages/<name> run`, or from that directory.

The first build fetches and prepares pinned dependencies in the shared cache.
It downloads large archives, including libtorch (about 77 MB on macOS
arm64), and builds OpenSSL from source for libcurl.
Preparation verifies dependency hashes and profiles. The standard raylib
examples use the headless profile; `make -C packages/raylib run-interactive`
opens a desktop window.

To report prerequisites without building or downloading anything:

```sh
./configure --packages
```

`make configure-packages` runs the same report; `make packages` runs it
before building x2c or native dependencies. To check only Game of Life's
package, use `./configure --packages termbox2`.

The report lists missing commands together and gives Fedora, Debian or
Ubuntu, and macOS installation commands. Core compilation needs a C
compiler, `ar`, Make, and Bash.
Package builds also need Python 3 and check their own profile tools, such as
`shasum` and BLIS's `jq`. Preparation tools are required only when the selected native
dependency is not already cached and no native prefix override was supplied.
For example, a fresh OpenSSL build needs Perl's `FindBin` and `IPC::Cmd`
modules; fresh libuv needs Autotools. Dependency preparation also checks these
requirements before downloading sources when invoked directly.

On macOS, install the Xcode command-line tools and use Homebrew for missing
Python, Autotools, or `jq`. On Fedora, the report names the packages to install;
`perl-Digest-SHA` supplies `shasum`, `perl-FindBin` supplies `FindBin`, and
`perl-IPC-Cmd` supplies `IPC::Cmd`. The report checks availability rather than
compiling capability probes; native configure scripts retain platform checks.
Terminal validation requires Expect, but build-only reports do not require it.

To build just Game of Life after building x2c:

```sh
make -C packages/termbox2 short-example
./packages/termbox2/builds/game-of-life
```

`make packages-check` runs each package's `check` target, its tests and
applications; it is separate from normal compiler checks. Its terminal
checks require Expect. Expect is not needed to build packages or run Game
of Life interactively. See
[using packages](../docs/src/guide/packages.md) for imports and
[wrapping C libraries](../docs/src/guide/wrapping-c-libraries.md) for writing
an adapter.

## The applications

Each package carries a short application and a broader one, and the five
with a value-oriented Lisp surface carry a Lisp one. Libuv also carries four
focused reports for thread notification, TCP, named pipes, and UDP. `make
short-example`, `make example`, and `make lisp-example` build them; `make run`
runs every standard application for that package.

- [pcre2/examples/parse-log.x](pcre2/examples/parse-log.x): short. Named captures and `Regexp.split`
  summarize a syslog batch.
- [pcre2/examples/request-report.x](pcre2/examples/request-report.x): broad. Compiled expressions, named and
  numbered captures, iteration, aggregation, and replacement.
- [yyjson/examples/service-health.x](yyjson/examples/service-health.x): short. Reads a JSON file, reports the
  unhealthy services, and writes the failures back out.
- [yyjson/examples/release-catalog.x](yyjson/examples/release-catalog.x): broad. Lossless document views, ordered
  and duplicate object members, exact numeric intent, explicit x2c-value
  conversion, Patch, and serialization.
- [sqlite/examples/observations.x](sqlite/examples/observations.x): short.
  Stores endpoint observations in memory and reports the slow or failed
  ones.
- [sqlite/examples/observation-history.x](sqlite/examples/observation-history.x):
  broad. Imports a file batch in one transaction, then reopens the database
  and reports counts, failures, and latency by URL.
- [libcurl/examples/page-titles.x](libcurl/examples/page-titles.x): short. Fetches three pages and prints
  their titles.
- [libcurl/examples/endpoint-report.x](libcurl/examples/endpoint-report.x): broad. Surveys six endpoints with
  GET, HEAD, and POST, then downloads an artifact straight to a file.
- [termbox2/examples/game-of-life.x](termbox2/examples/game-of-life.x): short. Conway's life on the terminal.
- [termbox2/examples/incident-filter.x](termbox2/examples/incident-filter.x): broad. A filtered incident list with
  per-severity color, mouse selection, resize, and Unicode column widths.
- [blis/examples/page-rank.x](blis/examples/page-rank.x): short. Power iteration where the whole
  algorithm is `rank = links * rank` normalized until it converges.
- [blis/examples/risk-report.x](blis/examples/risk-report.x): broad. Column views, mixed storage and
  computation precision, and a destination-mutating `gemm`.
- [libuv/examples/process-report.x](libuv/examples/process-report.x): short. Two children, piped stdin, exit
  status.
- [libuv/examples/thread-notify.x](libuv/examples/thread-notify.x): an x2c `Thread` wakes the loop and exports
  its result through `Thread.join`.
- [libuv/examples/network-report.x](libuv/examples/network-report.x): three loopback TCP clients exchange
  copied binary data and observe EOF.
- [libuv/examples/ipc-report.x](libuv/examples/ipc-report.x): a named-pipe client and server exchange one
  binary report through a unique filesystem path.
- [libuv/examples/datagram-report.x](libuv/examples/datagram-report.x): connected and unconnected UDP preserve
  empty, binary, and deliberately truncated datagrams.
- [libuv/examples/release-checks.x](libuv/examples/release-checks.x): broad. Four supervised checks with
  deadlines, working directories, and environments; one times out, and the
  resulting artifacts are read asynchronously.
- [raylib/examples/climate-trends.x](raylib/examples/climate-trends.x): short. A deterministic PNG chart with
  no GPU and no display.
- [raylib/examples/texture-sheet.x](raylib/examples/texture-sheet.x): broad. Loads tiles, filters their pixels
  as x2c values, composites a sheet, and refuses an unreadable file.
- [raylib/examples/chart.x](raylib/examples/chart.x) and [raylib/examples/live-chart.x](raylib/examples/live-chart.x): shared chart
  drawing and its optional desktop-window front end. The package checks compile both;
  only `make run-interactive` launches the window.
- [torch/examples/fit-line.x](torch/examples/fit-line.x): short. Fits a
  line by gradient descent through libtorch autograd.
- [torch/examples/mlp.x](torch/examples/mlp.x): broad. Trains a composed
  4-8-1 model with Adam, saves it, and reloads it.
  [mnist.x](torch/examples/mnist.x) trains a convolutional network on MNIST,
  and [jit-infer.x](torch/examples/jit-infer.x) runs a TorchScript model.
- [autodiff/examples/autodiff.x](autodiff/examples/autodiff.x): short.
  Differentiates one function with dual numbers, a forward-mode tangent, and
  a reverse-mode gradient.
  [energy-gradient.x](autodiff/examples/energy-gradient.x) checks a
  reverse-mode gradient through a loop against a finite difference.
- [autodiff/examples/autodiff-fit.x](autodiff/examples/autodiff-fit.x):
  broad. Fits a growth model by gradient descent through a checkpointed
  4000-step simulation.
- [pcre2/examples/inline-lisp.x](pcre2/examples/inline-lisp.x), [yyjson/examples/inline-lisp.x](yyjson/examples/inline-lisp.x),
  [libcurl/examples/inline-lisp.x](libcurl/examples/inline-lisp.x), [sqlite/examples/inline-lisp.x](sqlite/examples/inline-lisp.x), and
  [torch/examples/inline-lisp.x](torch/examples/inline-lisp.x): each installs its package's Lisp surface
  into a session and drives it.
- [x2cui/examples/todo.x](x2cui/examples/todo.x): short. A to-do list in a
  window, with a text field, a filter, a confirmation dialog, and a saved
  file. [mail.x](x2cui/examples/mail.x): a mail message list of
  interactive rows with `ui.each` and `ui.item`.
  [orders.x](x2cui/examples/orders.x): a sortable table of orders whose
  columns are a Map literal. [gallery.x](x2cui/examples/gallery.x): broad.
  Browse 28 pages in a window or draw them off screen.
  The [builder in x2c-ux](https://github.com/gwf/x2c-ux/tree/main/builder) edits a live View by direct
  manipulation. [stress.x](x2cui/examples/stress.x) measures frame rate
  while animating shapes or components.
- [http-json-releases](../examples/packages/http-json-releases/http-json-releases.x):
  two packages in one program, importing libcurl and yyjson and linking both
  archives.

x2cui supplies `ViewLisp.install` for drawing and editing a UI from Lisp.
termbox2, blis, libuv, and raylib provide x2c interfaces but no Lisp
bindings.
Their objects represent native terminal state, matrices, event loops, and
images. See each package's README for ownership rules and raw API access.

## Package layout

Packages use the following layout:

- `src/<name>.x` is the entry unit named for the package. It contains the
  hand-written x2c methods, protocols, values, operators, and callback
  boundary used by normal applications, and `import "<name>"` reaches
  its nonstatic declarations and their required type definitions.
- `src/<library>-<version>.h` includes the real pinned upstream header. This is
  the complete raw API, not a copied declaration or list of aliases.
- `examples/` contains both short showcases and broader applications when the
  package needs both, not ABI probes or substitutes for tests.
- `tests/` covers the x2c surface and direct use of the pinned raw API.
- `dependency.json` pins upstream source and the native build profile.
  `tools/deps.py` prefers `dependency-<os>-<arch>.json`, then
  `dependency-<os>.json`, when one exists for the host.
- `LICENSES/` and, when useful, a compact `PROFILE.md`
  retain terms and reviewed facts that cannot be replaced by a generated
  inventory.
- `Makefile` sets `PACKAGE`, includes `package.mk`, and names the package's
  example and run targets and its `check`. `packages/Makefile` lists the
  packages. `package.mk` builds `builds/lib<package>.a` plus
  the generated headers, objects, and the `builds/<package>.native.rsp`
  native arguments a consumer needs, checks `headers.sha256` and `licenses.sha256` with
  `verify-pins` before archiving, and builds `builds/<name>` from each
  `examples/<name>.x`; tests and examples link that archive.

Custom consumer rules put their source first, then `$(PACKAGE_CONSUMER_DEPS)`.
That shared prerequisite prepares the archive and native module and invokes
the existing build driver on every request. The driver reuses translations
and native objects when possible; executable requests still preprocess and
link so changed package arguments and modules take effect.

Opaque handle declarations and callback signatures are kept only when the C
ABI requires them. Method declarations are emitted from their x2c definitions;
packages do not maintain a second hand-written prototype list.

Applications that demonstrate two or more packages together are under
`examples/packages/`. `http-json-releases` imports libcurl and yyjson and
links both archives.

## Dependency terms

x2c-owned client code, examples, tests, and specifications use
[Apache License 2.0](../LICENSE). Upstream libraries retain their own permissive terms
under each package's `LICENSES/` directory. `LICENSE-POLICY.md` defines the
intake rule for the complete compiled and distributed dependency profile,
including optional TLS, compression, graphics, and numerical backends.

## Shared dependency cache

Package Makefiles prepare their pinned dependencies through `tools/deps.py`.
By default it stores downloads, extracted source, and installed prefixes below
the clone's common Git directory, at
`$(git rev-parse --path-format=absolute --git-common-dir)/x2c-integrations`.
All worktrees of that clone therefore reuse the same completed build.

```sh
make -C packages cache-path
make -C packages prepare
make -C packages/pcre2 test
make -C packages/yyjson test
```

Set `X2C_DEPS_DIR` to share another cache location across clones. A package's
package-specific prefix variable, such as `PCRE2_PREFIX`, can point at an
external installation for diagnosis. `make clean` removes only local package
outputs; it never removes the shared cache.

A dependency manifest may list local `inputs` with a `path` and `sha256`.
The helper verifies these bytes before using a cached build; the manifest's
existing cache key includes their expected hashes. Build steps can refer to
`{package}` for the manifest directory. Raylib uses this to apply its pinned
image/text patch with the ordinary `patch` command. Changing a dependency
manifest rebuilds the package and its recorded native link flags.

Build movable native bundles with `make -C packages/yyjson bundle`. See the
[package guide](../docs/src/guide/packages.md#movable-native-bundles) for
relocation, admitted profiles, compiler compatibility, and source distributions.
