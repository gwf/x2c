# Packages

When you include a library's `.x` file, its names share a single namespace
with yours. When you build the library as a package, the compiler prefixes
its public names and compiles the package once into an archive. Programs
that import the package use an alias to refer to those names.

<a id="what-a-package-looks-like"></a>

## Package directory layout

Put the package sources in `src/` under a directory named for the package.
Code elsewhere in that directory uses the package the same way any other
program would. The example in `examples/packages/greet` shows everything you
need for a package without native dependencies.

```text
examples/packages/greet/
  Makefile          PACKAGE := greet, ROOT, and the package.mk include
  src/greet.x       the entry unit; nonstatic definitions are public
```

A package can also hold `tests/` and `examples/` directories of consumers
that import it. One that wraps a C library adds the pin, license texts, and
profile that [Wrapping a C Library](wrapping-c-libraries.md) covers.

The entry unit needs no manifest and no export list:

```x2c
typedef struct GreetingData {
  String subject;
  int count;
} *Greeting;

Greeting Greeting.new(String subject);
String Greeting.line(Greeting greeting);

Greeting Greeting.new(String subject) {
  Greeting greeting = xmalloc(sizeof(struct GreetingData));
  greeting.subject = subject;
  greeting.count = 0;
  return greeting;
}

String Greeting.line(Greeting greeting) {
  greeting.count++;
  return %"hello, $(greeting.subject) ($(greeting.count))";
}
```

`greet.x` spells its own names bare. Compiled as a package they become
`greet__Greeting`, `greet__Greeting_new`, and `greet__Greeting_line`, so a
second package may publish its own `Greeting` in the same program.

## Building one

An installed compiler includes the shared recipe in `etc/package.mk`.
The Makefile that `x2c bind` generates locates this recipe with
`x2c env home`. In a checkout, `packages/package.mk` holds the recipe. A package directly under `packages/`, such as `packages/yyjson`,
needs a two-line Makefile:

```make
PACKAGE := yyjson
include ../package.mk
```

A package elsewhere also sets `ROOT` to the repository root and includes the
recipe by its relative path, as `examples/packages/greet/Makefile` does:

```make
PACKAGE := greet
ROOT := ../../..
include ../../../packages/package.mk
```

A package with a native dependency sets two more variables after the
`include`. `PACKAGE_C_FLAGS` holds the native compile options for the
package's own C, such as `--c-include-dir` for the dependency's headers.
`PACKAGE_LINK` holds the native arguments a consumer needs to link the
package, such as the dependency's archives and `-l` libraries.

When compiling a package's own sources, specify the parent directory of the
package with `--package-dir` or the target's `package-dirs` in `x2c.toml`.
This tells the compiler which package owns the sources. The automatic search
of `<home>/packages` applies only to imports.

For example, when compiling `examples/packages/greet/src/greet.x`, pass
`--package-dir examples/packages`. The public names then have the prefix
`greet__`. The shared `package.mk` recipe supplies the directory for you.

`make build` translates the `.x` and `.xp` units in `src/` in package mode.
For `greet`, the outputs are:

```text
builds/greet.h           the generated public header
builds/libgreet.a        the archive a consumer links
builds/greet.packages    names of imported packages, when present
builds/greet.native.rsp  PACKAGE_LINK, one argument per line, empty when
                         none
builds/greet.module      the compile-time part, only for a package that
                         has one
```

Run `make test` to build and run `tests/test-*.x`. Run `make clean` to
remove `builds/`.

To pin a native dependency, add `dependency.json` and one line to the
Makefile. For `greet`, the line is `DEPENDENCY_PREFIX_VAR := GREET_PREFIX`.
This names the variable you can set to override the cache prefix. The
command `make prepare` fetches and builds the dependency in a shared cache
outside the checkout and creates a `deps` symlink in the package directory.

### Generating a package from an installed C header

A package author can start in an empty directory with x2c on `PATH`.
This example uses the SQLite library supplied by the host. On macOS, use
the SDK header. On Linux, use the header from the SQLite development package.

```sh
header="$(xcrun --show-sdk-path)/usr/include/sqlite3.h"  # macOS
# header=/usr/include/sqlite3.h                         # Linux
x2c bind --package sqlitesdk --header "$header" -l sqlite3
cd packages/sqlitesdk
```

The generated entry unit provides `Sqlite3` and `Sqlite3Stmt` methods.
To distribute it, record the library that the consumer must link. Save
this as `bundle.json` beside the generated Makefile:

```json
{
  "schema": 1,
  "name": "sqlitesdk",
  "sources": ["src"],
  "distribution": {"native_args": ["-lsqlite3"]}
}
```

Run `make bundle DEPENDENCY_MANIFEST=bundle.json`. Give the consumer
`builds/bundle/sqlitesdk-native.tar.gz`. On a matching host with the
same x2c version and SQLite development library, the consumer runs:

```sh
x2c install ./sqlitesdk-native.tar.gz
```

The project can now use `import "sqlitesdk" with Sqlite3, Sqlite3Stmt;`.
Its build links SQLite through the installed package's response file.
To distribute a specific SQLite version with the binding, use a
[pinned native bundle](#movable-native-bundles) containing that version's
header and archive.

## Using one

Install the package, then import it by name. Save this program as
`greeter.x`:

<!-- ignore: an import needs an installed package or a --package-dir root. -->
```x2c,ignore
import "greet" as g;

int main(void) {
  g.Greeting greeting = g.Greeting.new("x2c");
  printf("%s", %"$(greeting.line())\n");
  return 0;
}
```

```sh
x2c install greet
x2c build -o greeter greeter.x
./greeter
```

The program prints `hello, x2c (1)`. `x2c install` places the package under
`<home>/packages`, which every build searches; [Install
packages](#install-packages) covers the forms it accepts.

From a checkout, build the package in place instead and register the
directory that holds it. Run these commands from the repository root; `./x2c`
selects the development compiler:

```sh
make -C examples/packages/greet build
./x2c build --package-dir examples/packages -o greeter greeter.x
```

The driver reads the unit's recorded dependencies, adds the package's `builds`
and `src` directories to the C include path, and links `libgreet.a` together
with the arguments in `greet.native.rsp`. It never rebuilds the package, so
consumers can use a read-only package tree. A target in `x2c.toml` can set
`package-dirs` instead of passing the flag.

If you import both a package and one of its dependencies, import the
dependency first. For example, if `gamma` imports `alpha`, import `alpha`
before `gamma` in your program. In the reverse order, the compiler can
report that a public name in `alpha` is missing.

`as` is optional; `import "greet";` binds the alias `greet`. The alias is
only a way to spell names. The generated C always uses the package's own
prefix.

Both clauses are optional and combine:

```text
import "<package>" [as <alias>] [with <Name> [as <Local>] {, ...}] ;
```

A `with` clause drops the alias from names you use often:

<!-- ignore: an import needs a registered --package-dir root. -->
```x2c,ignore
import "greet" with Greeting;             // bare Greeting
import "greet" with Greeting as Hello;    // bare Hello
import "greet" as g with Greeting;        // g.Greeting and Greeting

int main(void) {
  Greeting greeting = Greeting.new("x2c");
  printf("%s", %"$(greeting.line())\n");
  return 0;
}
```

A `with` name is still only a spelling: `Greeting.new` compiles to
`greet__Greeting_new`. Any public name works, functions included. The alias
stays registered, so `with` never takes it away, and a local variable of the
same name shadows the binding. See the
[language reference](../reference/language.md#packages-and-import) for what
does and does not cross an import.

An imported package may add a method to an external type. PCRE2, for example,
adds `Var.regexpmatch`, so `value.regexpmatch()` resolves after
`import "pcre2"`. A method declared in the consumer takes precedence. If two
imported packages provide the same receiver method, the call is ambiguous;
call the selected package function explicitly, such as
`pcre2.Var_regexpmatch(value)`.

The external type often comes from the package's vendored header and keeps
its native name after the import. For example, raylib's `Image` and `Vector2`
need no `with` entry. You can write `Image.new(...)`, read `image.width`, or use
`a + b`. The types come from the header and the methods use the `raylib__`
prefix.

## Packages with compile-time parts

If the package sources contain a `meta native` definition or a bodyless
`meta` prototype, the package has a compile-time part. The build also
compiles the package sources into a [native
module](meta-functions.md#native-modules) at `builds/<name>.module`.
Importing the package loads that module.

```x2c
meta native int tally_sum(int n) => n * (n + 1) / 2;
```

<!-- ignore: an import needs a registered --package-dir root. -->
```x2c,ignore
import "tally";

meta static int ten(void) => tally.tally_sum(4);
```

During translation, `$ten()` calls the package's `tally_sum`. The import
alone loads the module. If you also specify a module with `--native-module`
or a `native-modules` entry, the compiler checks that module first.

For a source package, `x2c install` builds the module. The command `make
bundle` includes it in the bundle. If the package declares no native `meta`
functions, the build produces no module and consumers only link the package.

The compiler records the module as a prerequisite of each unit that imports
it. Rebuilding the package therefore triggers retranslation of those units.
An import never builds the package.

Only the compiler that built a module can load it. If you change compilers,
rebuild any package that has a compile-time part. Until you do, the import
reports the following error.

<div class="reading-wide">

```text
main.x:1:1: driver: package 'tally' was built by another compiler; rebuild it
```

</div>

Modules load on macOS, Linux and WSL. On other platforms, importing a
package that has a module reports that native modules are not supported.
There, link the package's compile-time part into a compiler built from a
checkout instead, with `x2c build --extension`;
[Package extensions](../internals/building.md#package-extensions) gives
the command. That compiler then calls `tally`'s `meta` functions through
`import "tally"` alone, never loads a module, and needs no
`builds/tally.module`. The build translates the package's `src/*.x`
and compiles its `src/*.c` with the compiler, so only a package without a
native dependency links in this way.

A package can publish macros beside its compile-time functions in ordinary
source:

```x2c
// src/tally.x
meta int tally_sum(int n);
macro Expression $tally.sum4() using tally_sum => tally_sum(4);
```

The consumer needs one import:

<!-- ignore: this consumer needs the tally package installed. -->
```x2c,ignore
import "tally";
meta static int ten(void) => $tally.sum4();
```

The import loads the package's public declarations, compile-time module or
linked extension, and its nonstatic macros and keyword aliases. Ordinary
includes propagate those definitions through the entry source. Static
helpers stay in their declaring files.

Macros keep their declared names; `as` changes the package alias, not macro
spellings. For a direct `#include`, compile the provider as ordinary source
so its public names stay flat. Consume a provider compiled in package mode
through `import`, which reaches its prefixed names through a package alias.

### Expose macros through one import

The `autodiff` entry source includes its runtime dependencies and macro module:

<!-- ignore: this is a fragment of the package source. -->
```x2c,ignore
#include "typed-array.x"
#include "autodiff-macros.x"
```

A consumer writes one line, `import "autodiff" with AdTape, AdNode;`. The
same include rules apply to macros and ordinary runtime declarations.

## Packages that wrap a C library

`packages/yyjson/` is the worked example. It publishes the vendored
`src/yyjson-0.12.h` because four of its options methods take yyjson's own flag
types, so a consumer needs the upstream header on its system include path.
Run these commands from the repository root:

```sh
make -C packages/yyjson prepare
make -C packages/yyjson build
make -C packages/yyjson test run run-lisp
./x2c build --package-dir packages \
  --c-include-dir packages/yyjson/deps/include \
  -o catalog catalog.x
```

`prepare` verifies and builds the pinned native dependency. `build` creates the
package archive and link file. The three checks exercise the x2c API, example
applications, raw C header, and Lisp bindings. A program imports the ordinary
API; code that needs an unwrapped option calls yyjson's real declarations
through `yyjson-0.12.h`, and a runtime Lisp session installs the package's
group with `JsonLisp.install`. The package README states which values own
native storage and when borrowed views expire.

A source distribution carries `packages/<name>/`, including `src/`,
`dependency.json`, `LICENSES/`, its README, examples, and tests, together with
`packages/package.mk`, `packages/dependency.mk`, `packages/tools/deps.py`,
and `packages/tools/bundle`, which `make bundle` runs through `x2c script`.
It does not carry the ignored `deps` symlink or `builds/` output. From the
repository root, produce a source archive with ordinary `tar`:

```sh
package=yyjson
tar --exclude="packages/$package/deps" \
  --exclude="packages/$package/builds" \
  -czf "$package-source.tar.gz" \
  "packages/$package" packages/package.mk packages/dependency.mk \
  packages/tools/deps.py packages/tools/bundle
```

The package directory includes its `Makefile`; keep any additional source
files or licenses that its build needs. Include other x2c packages it imports
in the same archive, or distribute them separately under a registered package
root. Native dependency sources are fetched and verified from
`dependency.json` during preparation.

Shared support resolves beside those files, so the bundle needs no Git
checkout. Unpack it into a directory where its sources and build outputs can
remain together. Select an installed compiler and an explicit dependency
cache. Use [the native prefix installer](installation.md) for a compiler that can
move independently of its producer checkout. A development build can instead
use the absolute path to `builds/0/x2c`; keep that compiler's support tree in
place. A package source archive does not install or bundle the compiler.

```sh
mkdir package-sources
tar -xzf yyjson-source.tar.gz -C package-sources
cd package-sources
export X2C_DEPS_DIR="$HOME/.cache/x2c-dependencies"
make -C packages/yyjson prepare build X2C=/path/to/x2c
```

Register the directory containing the package with `--package-dir`. Native
compilation and archiving use the same driver actions and retained state as
ordinary builds, keeping the generated public headers, archive, and link flags
together. Package tests that include `unittest/test-support.x` still need that
repository test support; it is not part of the source-package build contract.

[Wrapping a C Library](wrapping-c-libraries.md) explains how to choose the
x2c API, assign ownership to returned values, preserve native error codes,
and decide whether to supply Lisp bindings.

### Package examples

The packages include example applications that use their x2c interfaces
without requiring public services:

- `packages/sqlite/examples/observations.x` stores readings and queries slow
  or failed responses. `observation-history.x` imports a file batch in one
  transaction, then reopens the database and reports endpoint history.
- `packages/libcurl/examples/page-titles.x` fetches pages concurrently with
  `CurlEasy.get_all`; `endpoint-report.x` handles each batch response or Error
  independently, then uses the ordinary single-request operations. Batch
  results keep input order and borrow their lifetime from `CurlBatch`.
  The call stays on the caller's thread; the pinned resolver can still block
  during DNS lookup. `examples/packages/http-json-releases/`
  composes libcurl's response bytes with yyjson parsing.
- `packages/termbox2/examples/incident-filter.x` handles terminal input and
  rendering. Its standard run is driven through a pseudo-terminal.
- `packages/blis/examples/page-rank.x` expresses PageRank with BLIS operators;
  `risk-report.x` shows the broader matrix workflow.
- `packages/libuv/examples/process-report.x` supervises child processes;
  `thread-notify.x`, `network-report.x`, `ipc-report.x`, and
  `datagram-report.x` exercise wakeups, TCP, named pipes, and UDP; and
  `release-checks.x` reads produced artifacts through asynchronous files.
- raylib's standard examples render PNG files in memory. Use
  `run-interactive` for the windowed showcase; package checks do not run it.
- `packages/x2cui/examples/todo.x` is a to-do list in a window, drawn with
  CUI's components: `ui.button("Add", variant: primary)` and
  `ui.row (gap: 8) { ... }`. `gallery.x` is a port of
  CUI's own gallery, and `stress.x` animates a chosen number of items
  beside a displayed frame rate. The standard run draws off screen; use
  `run-interactive`, `run-gallery`, or `run-stress` for a window. The
  package builds from a checkout on macOS and Linux;
  [Building Interfaces with x2cui](x2cui.md) teaches it.
- `packages/torch/examples/fit-line.x` fits a line by gradient descent
  through libtorch autograd: `x.matmul(w) + b`, `backward`, and an in-place update
  under `Torch.no_grad`, with every operator temporary reclaimed by the
  step's `Scope`. `mlp.x` trains a composed model with Adam and reloads it
  from a checkpoint; `mnist.x` trains a convolutional network for one epoch
  on the MNIST files named by `TORCH_MNIST`; and `jit-infer.x` runs a
  TorchScript model exported from Python.
  [Training and Inference with torch](torch.md) is the chapter for the
  package.

Run the package-local examples from the repository root:

```sh
make -C packages/libcurl run
make -C examples/packages/http-json-releases test
make -C packages/termbox2 run
make -C packages/blis run
make -C packages/libuv run
make -C packages/raylib verify
make -C packages/torch run
```

### SQLite rows and transactions

The SQLite package takes SQL text and binds ordinary x2c values.
`Database.open` creates a file-backed or `":memory:"` connection. Prepare a
statement once and bind its parameters: `bind(a, b)` binds positional values,
`bind(@values)` splices a List, and `bind_named` binds a Map of exact
parameter names. Iterating the statement yields copied row Lists. Rows
preserve column order and duplicate names; `Prepared.columns` returns the
names separately. Both wrappers adopt `Cleanup`, so `auto` at each
acquisition frees a statement before its connection closes.

<!-- ignore: an import needs a registered --package-dir root. -->
```x2c,ignore
import "sqlite" with Database, Prepared;

void show_readings(String filename) {
  Database db = auto Database.open(filename);
  Prepared query = auto db.prepare(
    "SELECT url, status FROM observation WHERE status >= ? ORDER BY url"
  );
  query.bind(400);
  foreach (List row in query)
    printf("%s", %"$(row[0]): HTTP $(row[1])\n");
}
```

SQL NULL is `Var.null()`, distinct from exhausted iteration. Integers retain
SQLite's signed 64-bit domain; oversized unsigned inputs raise `conv-range`.
Text becomes `String`, while blobs and text containing NUL become copied
`Bytes`. These values survive later steps and statement release within their
ordinary x2c lifetimes. `db.transaction(%!() => { ... })` commits on success and
rolls back on Error; nested managed transactions are rejected. SQLite's own
code, message, and operation remain available in Error details.

`SqliteLisp.install` adds query, execute, NULL, and byte-list operations to an
embedded Lisp session. Each query or execute call opens its own connection,
so use a database filename to retain changes between calls. Query results are
ordinary nested Lists. The complete pinned raw SQLite API and the same native
handles remain available for advanced operations. See
`packages/sqlite/README.md` for ownership, the admitted native profile, and
the executable examples. SQLite has no release bundle; to build and check
it from a checkout:

```sh
make -C packages/sqlite prepare
make -C packages/sqlite test run run-lisp
```

## Install packages

Package management runs in the shipped `x2c-package` command. The
`x2c install`, `x2c remove`, and `x2c list` forms select its operations.
Project builds use the same command to prepare declared dependencies and
maintain `x2c.lock` before compilation starts.

`x2c install` places a package under `<home>/packages`, where every build
finds it without `--package-dir`:

```sh
x2c install pcre2                      # a name from the package index
x2c install ./mylib                    # a local package directory
x2c install ./mylib-1.2.tar.gz         # a local archive
x2c install https://example.com/mylib-1.2.tar.gz --sha256 <hex>
x2c list
x2c remove pcre2
```

When you specify a name, the installer looks it up in `index.txt` at
`https://x2c-lang.dev/packages/`. To use another index, pass `--index
<url-or-path>`.

Each index row contains `name version kind platform url sha256`. The
installer selects a bundle for the compiler's platform if one exists,
otherwise the source archive. It downloads the archive with `curl` and
rejects it if the digest differs. If you supply the archive URL directly,
you must also supply `--sha256`.

A bundle, the output of `make bundle` below, installs as built. Its
`BUNDLE.json` records the x2c version that built it. Another compiler
version rejects the bundle unless `--force` is given, because a bundle has no
stable ABI across releases.
A source package has a `<name>/src/<name>.x` or `.xp` entry. The installer
builds the archive in staging and records its origin and any available
digest in `SOURCE.json`.

A directory or archive has no version of its own. On a first install the
installer records no version, which `x2c list` displays as `-`. If you
install over an existing package, the installer keeps the previously
recorded version.
For a package with `dependency.json`, installation runs the package
Makefile's `build` target with the matching compiler and shared package
recipe. Outside Git, set `X2C_DEPS_DIR` to a persistent dependency cache:

```sh
export X2C_DEPS_DIR="$HOME/.cache/x2c-dependencies"
x2c install ./sqlite
```

The recipe verifies the pinned upstream archive and prepares its headers and
libraries. Keep the cache available while using the installed source package.
Use a native bundle to distribute the selected headers and libraries together.

Before upgrading, run `x2c list` and note how to reinstall each package.
Use `x2c remove <name>` for both native bundles and source packages built
by the old compiler. Both contain compiled code. The release installer
keeps compatible packages and stops if it finds an incompatible receipt.
An older updater can leave a stale source package behind. Reinstall that
package with the new compiler before linking it.

Upgrade x2c before installing packages by name. Each release publishes the
index that `x2c install <name>` reads, with bundles built by that compiler.
The installer leaves directories without an install receipt alone. Only
one install or removal runs at a time in a home. A second one waits and,
unless you specify `-q`, prints a message while it waits.

## Pin packages in a project

A project manifest can list the packages it needs, and a build installs
them. Each entry pins one exact version:

```toml
[dependencies]
pcre2 = "10.48"
```

Before planning a build, `x2c build` and `x2c run` use the index to install
any missing packages. A package can pin dependencies of its own in the
`[dependencies]` section of an `x2c.toml` beside its `src` directory. The
installer follows those pins before building the package. A dependency cycle
or conflicting versions stop resolution.

The compiler records the result in `x2c.lock` beside the project manifest,
one row per package. Commit this file. Whenever the installed packages
satisfy the lockfile, you can build offline because the compiler skips the
index. If a package needs reinstalling, the compiler uses the archive
recorded in the lockfile.

Each native `bundle` row pins an archive for one operating system and
architecture. On a different platform, the build can install that same
archive and fail at link time. Before building there, remove the `bundle`
rows for other platforms from your local copy of `x2c.lock`. Keep the
`source` rows. If you already installed a bundle for the wrong platform,
run `x2c remove NAME` for that package. Run `x2c build` to select bundles
for this machine.

Two source archives can have the same package name and version. If the
installed archive's recorded SHA-256 differs from the selected digest,
the build stops. Run `x2c remove NAME` and rebuild to install the pinned
archive. Removal affects every project using that installation. A source
package installed explicitly from a local path keeps its role as a local
override at the recorded version.

After a compiler upgrade, remove the old `bundle` rows from `x2c.lock`.
Keep the `source` rows for archives you want to reuse. Run `x2c build` to
resolve the native bundles and rebuild missing source packages.

To switch to a new source archive at the same version, delete only that
package's `source` row. If the old package is still installed, run
`x2c remove NAME`. Run `x2c build` to select the archive from the current
index. Check the new rows and commit the lockfile. Deleting the entire
file can change unrelated source pins.

To change a version, edit the manifest and build again; the lockfile is
rewritten. `x2c remove` still deletes an installed package, and the next
build reinstalls it. See
[project manifests](../reference/cli.md#pinned-packages) for the rules.

## Movable native bundles

`make bundle` builds a package and assembles its public source interfaces,
generated headers, wrapper archive, licenses, and declared native headers and
static libraries:

<div class="reading-wide">

```sh
make -C packages/yyjson bundle
mkdir native-packages
tar -xzf packages/yyjson/builds/bundle/yyjson-native.tar.gz -C native-packages
x2c build --package-dir native-packages app.x --output app
```

</div>

The directory `packages/yyjson/builds/bundle/yyjson` is also directly usable;
register its parent with `--package-dir`. `BUNDLE_DIR=/path/to/output` changes
the output parent. The directory and archive contain the same files. Move the
whole package directory, keeping `src`, `builds`, `native`, and licenses
together. Extracted bundle, compiler, header/archive, and consumer paths may
contain spaces. Paths used while producing a package must not contain
spaces.

A bundle is specific to its host platform, architecture, native profile, and
matching x2c compiler/runtime. `BUNDLE.json` records those build identities.
Native dependency toolchain information comes from its cache receipt when
available; an explicit external prefix may have no receipt. A bundle
provides no stable ABI across compiler releases, no cross-platform execution,
and no automatic dependency resolution. Native system libraries and frameworks
remain supplied by the host.

Most bundles link statically. libtorch is a set of shared libraries, so the
torch bundle contains those libraries under `native/lib`, and a program built
against it records a run-time search path to that directory. The program
loads libtorch from the installed package, so moving or removing that package
breaks the program.

Each package supplies native build arguments in `builds/<name>.native.rsp`.
The compiler reads the quoted arguments and replaces each literal
`{package}` with the resolved package directory.

The compiler reads public declarations using explicit `--x-include-dir`
paths. It applies C options during native compilation, then passes archives
and system options to the linker in order. Definitions in the response file
have no effect on earlier x2c preprocessing.

Each argument stays a single argv value, even if the expanded path contains
spaces. The compiler never runs these arguments as shell commands or expands
another response file at `@`.

`make bundle` works for every package with native inputs. Releases publish
bundles for PCRE2, yyjson, libcurl, termbox2, libuv, and BLIS on macOS
(arm64, x86_64) and Linux (arm64, x86_64), and for torch on macOS arm64 and
Linux x86_64; [the package index](https://x2c-lang.dev/packages/index.txt)
lists them. Build any other package's bundle, including raylib's,
SQLite's, and x2cui's, from a checkout. Experimental `x2cui`, `file_store`,
and `gpu` are checkout-only. `app_crash` and `app_native` are also
checkout-only. Set `GPU=1` to include `gpu` in local package
checks; `gpu/cui` presents a CUI interface on a WebGPU drawable. See the
[gpu package](https://github.com/gwf/x2c/blob/dev/packages/gpu/README.md)
and [presenter](https://github.com/gwf/x2c/blob/dev/packages/gpu/cui/README.md).
Pure and mixed C/x2c packages with no external native inputs need no dependency
manifest; their bundle carries an empty native response file. Distribute any
other x2c package imports alongside them under the registered package root.

When a package's compiled units import another package, the archive build
records its name in `builds/<name>.packages`. The file contains one name per
line, in sorted order, and can be absent or empty for a package with no imports.
A consumer links each imported archive before its providers, including imports
used only by a private implementation unit. Declaring a package in
`[dependencies]` installs and pins it. Only an import adds its archive to the link.

The libcurl bundle links OpenSSL statically. By default, libcurl reads the
host's CA certificate bundle. You can select another trust store with
`CURLOPT_CAINFO` or `CURLOPT_CAPATH`. The bundled OpenSSL uses
`/etc/x2c/openssl` for configuration and looks for engines and modules under
`/opt/x2c-openssl/lib`. Ordinary HTTPS requests need no files there.

Raylib publishes the path to its native type declarations in its response
file. A consumer can build with `x2c build --package-dir native-packages
chart.x --output chart`.

The default raylib bundle uses the headless profile. To produce its macOS
desktop-window profile, select its dependency manifest explicitly:

```sh
make -C packages/raylib clean-builds
make -C packages/raylib bundle DEPENDENCY_MANIFEST=dependency-desktop.json
```

Prepare and validate the selected native profile before distributing it. The
bundle target runs the dependency checksum, header, and license checks
through the ordinary package build; consumer builds do not download
missing inputs.

### Declare a package's native distribution

The optional `distribution` object in `dependency.json` lists selected files
and directories with the `copies` shape and ordered native arguments:

```json
"distribution": {
  "copies": [
    {"from": "{prefix}/include/yyjson.h",
     "to": "native/include/yyjson.h"},
    {"from": "{prefix}/lib/libyyjson.a",
     "to": "native/lib/libyyjson.a"}
  ],
  "native_args": [
    "--c-include-dir", "{package}/native/include",
    "{package}/native/lib/libyyjson.a"
  ]
}
```

Copy sources expand `{prefix}` to the prepared native prefix and `{package}`
to the producer package. Destinations are relative to the bundle. An optional
`archive_objects` list holds objects the package compiles outside
`x2c build`, such as torch's C++ shim; they are added to the bundled
`lib<name>.a`, so a consumer links them with no further input. Native
arguments retain `{package}` for consumer-time expansion. An optional
`platform_args` object appends arguments keyed by the producer's platform
(`darwin` or `linux`) when a shared dependency manifest has platform-specific
system requirements. The manifest that the package Makefile selects
sets the native profile. Unless `DEPENDENCY_MANIFEST` names one, the
Makefile uses the first manifest present among
`dependency-<os>-<arch>.json`, `dependency-<os>.json`, and `dependency.json`,
where `<os>` is `darwin` or `linux` and `<arch>` is the machine name, such as
`arm64` or `x86_64`.

Accepted options are x2c header directories (`--x-include-dir`), native include directories (`-I`, `--c-include-dir`,
`--c-system-dir`), `-D`, `-U`, `-L`, `-l`, `--rpath`, the linker
pass-throughs `-Wl,` and `-Xlinker`, archive inputs, `-pthread`, and
`-framework <name>`. A bundle of shared libraries passes its library
directory to both `-L` and `--rpath`, under `{package}`. Keep native archives
in dependency order after the wrapper archive. Options that replace the
consumer's output, command, or tools are not package metadata, and neither
are optimization, debug, or `-Xcc` options.


## Shared native and browser files

The optional [file_store package](https://github.com/gwf/x2c/blob/dev/packages/file_store/README.md)
provides named byte files and conditional saves through the same interface
on native POSIX systems and browser IndexedDB. It is experimental and built
from a checkout. `FileStore.preferences(app_id)` selects an application's
settings directory using its stable application identifier.
`FileStore`, `FileOp`, and `FileVersion` are classes with explicit Cleanup
ownership. Native operations complete synchronously; browser operations
capture inputs and publish asynchronous completion on the application thread.

`create` requires an absent name. `replace` compares a version from a previous
read or save. Native saves serialize through directory locks, which protect
cooperating package users. Browser saves compare and write in one IndexedDB
transaction. A successful commit reports durability separately. Applications
retain the submitted snapshot and decide how to present conflicts or failures.

The package does not change `File`, `Path`, or Emscripten MEMFS. Applications
own file dialogs and event-loop scheduling; file_store has no CUI dependency.
Its README specifies borrowed result lifetimes, filename restrictions,
platform metadata behavior, unsupported cases, and installation commands.
