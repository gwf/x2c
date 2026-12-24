# Command-Line Interface

After [installation and PATH setup](../guide/installation.md), run `x2c`
followed by a command. Use `x2c help` to list the commands available in your
installation.

The driver handles `translate`, `env`, and `help` directly. It runs `build`,
`run`, and `script` through `x2c-build` and `install`, `remove`, `list`, and
`package` through `x2c-package`. For `new`, the driver parses the options
before it invokes `x2c-new`.

The other [external commands](#commands) each run a program named
`x2c-<command>`. An installation includes `bind`, `graph`, `lint`, `lsp`,
`repl`, `test`, `update`, and `web`.

This chapter has these sections:

- [Translate to C](#translate-to-c): generated files, parallel translation,
  depfile and preprocessing options, and [source mapping](#source-mapping).
- [Inspection modes](#inspection-modes): `--dump-ast` and the other dump
  options, which print an intermediate result and stop.
- [Build native artifacts](#build-native-artifacts),
  [Build and run](#build-and-run), and [Run a script](#run-a-script):
  products, build directories, and the script cache.
- [Selecting inputs](#selecting-inputs): wildcards and response files.
- [Start a project](#start-a-project) and
  [Project manifests](#project-manifests): `x2c new`, `x2c.toml`, targets,
  profiles, and pinned packages.
- [Include and package directories](#include-and-package-directories):
  header and package search.
- [C compiler and linker options](#c-compiler-and-linker-options): defines,
  optimization, linking, and C compiler selection.
- [Packages](#packages): `install`, `remove`, and `list`.
- [Compiler updates](#compiler-updates): check and update an official compiler.
- [Environment](#environment): `x2c env`, the home, and environment
  variables.
- [Commands](#commands): every command `x2c help` lists, external commands,
  and `bind`, `graph`, `lint`, and `test`.
- [Editors](#editors): the language server and VS Code.
- [Compiler diagnostics](#compiler-diagnostics) and
  [Progress and receipts](#progress-and-receipts): diagnostic formats,
  warnings, JSON diagnostics, and build receipts.
- [Dependencies and external builds](#dependencies-and-external-builds):
  depfiles, build reuse, and external Make builds.
- [Help, version, and status](#help-version-and-status): exit status.

The examples use `x2c` to run the installed compiler. In a source checkout, use
`./x2c`. [Building the Compiler](../internals/building.md) describes how a
checkout builds the compiler and its commands.

The generated help is the short option reference:

```sh
x2c --help
x2c help translate
x2c build --help
x2c run --help
x2c script --help
```

## Translate to C

`translate` writes one matching `.c`, `.h`, `.xi`, and default `.d` file for
each explicit `.x` input. The `.xi` file is the unit's
[interface](../internals/architecture.md), which later translations read in
place of its source when it is current:

```sh
x2c translate example.x
```

Without `--out-dir`, output goes to the current directory. Use a named
directory to keep generated files together:

```sh
x2c translate --out-dir /tmp/x2c-generated src/main.x src/parse/parse.x
```

x2c creates missing directories and parents after validating all inputs and
output stems. Inspection modes and dry runs create no directories. Inputs must be
regular `.x` files; two inputs with the same basename would collide in the
flat output directory and are rejected.

`--out-dir` is only the generated-C directory. Native artifacts have defaults
of their own; `build -o <file>` or `run -o <file>` overrides the product name.

Several inputs translate at once, in worker processes that inherit the
collected declarations the parent already read. `-j`, or `--jobs`, limits the
number of workers:

```sh
x2c translate -j 8 --out-dir /tmp/x2c-generated src/*.x
```

One worker translates each unit and writes its files. The generated `.c` and
`.h` files match serial output byte for byte. A worker may parse a header
that a serial run would reuse from its process cache. The worker records the
files it reads during that parse, so the `.d` file may list more
prerequisites than in a serial run, never fewer.

The default worker limit is the host's online processor count, or one job
under Make, as for `build` below. Use `-j 1` for serial translation in one
process. Inspection and dump modes always run serially and write one ordered
stream to standard output.

A serial translation stops at the first unit that fails. In a parallel
translation, a worker stops at the first failing unit of its share of the
inputs while the other workers continue. Diagnostics appear in input order,
because the command holds each worker's standard error until the worker
ends; one unit's diagnostics are never split by another's. A parallel
`build` translates each unit in its own worker, so it reports every failing
unit. Stopping the command with `SIGTERM` or `SIGINT` also stops its workers.

Compile-time code runs once per translated unit. When several units import
the same file, each worker runs that file's compile-time forms, including
any side effects, for its own unit. A serial run may share one import
between the units it translates.

The depfile options control that `.d` output. They belong to `translate`:

```text
--no-deps               Do not write x2c dependency files
--dep-file <file>       Override the depfile path (one input only)
--dep-target <target>   Override the depfile target (one input only)
--no-phony-deps         Omit phony rules for included files
```

Preprocessing and symbol collection options apply to `translate`, `build`,
and `run`:

```text
--cpp                   Expand C macros for existing C compatibility
--no-cpp                Skip symbol collection and preprocessing
--live-symbols          Collect symbols through the host preprocessor
--cpp-symbols           Use CPP collection for this translation
```

C macro expansion is off by default. Use `--cpp` when existing C requires
macro-generated grammar. Expansion with `--cpp` does not discover x2c module or
meta constructs inside C macros. `--no-cpp` suppresses expansion even when
`--cpp` is present.
The host-symbol collection modes retain their separate purpose.

### Source mapping

`build`, `run`, and `script` map generated C locations to the original `.x` sources by
default. Use `--no-source-map` for generated-C locations. `translate` keeps
generated-C locations by default and accepts `--source-map` to enable the
map. Combine source mapping with native debug information to set breakpoints,
step through statements, and read backtraces in the original `.x` files:

```sh
x2c build -g -O0 --save-temps -o /tmp/example example.x
lldb /tmp/example
```

With source mapping enabled, C `__FILE__` and `__LINE__` refer to the original
x2c source. Macro expansions use their invocation locations; generated cleanup
uses its owning source construct. Compiler scaffolding without a source origin
retains a generated-file location. Source mapping does not add native debug
information by itself. Changing the option invalidates reused translation
output. Optimized builds may combine or remove statements, so source mapping
does not guarantee exact stepping or recovery of
optimized-away values.

On macOS, if you enable source mapping and native debug information for an
executable, the build creates `<output>.dSYM` before removing temporary
objects. When you move the executable, move this directory with it to keep
the debug information. Linux builds have no companion directory.

Only these macOS debug links incur the cost of assembling symbols. If that
step fails, the build stops and keeps the intermediate files for diagnosis.
Use `--build-dir` or `--save-temps` to keep intermediates on either platform.

A later `-Xcc -g0` overrides an earlier `-g`, even if a project profile
supplied it.

### Inspection modes

Inspection modes print an intermediate result and stop translation:

```sh
x2c translate --dump-tokens source.x
```

- `--dump-tokens` prints the tokens the parser reads and stops. Without
  `--cpp` these are the source tokens. With `--cpp` they follow C macro
  expansion, and a token that an expansion produced ends with the name of
  the macro whose use produced it.
- `--dump-ast` prints the parsed, bound AST after macro expansion and stops.
- `--dump-expansions` prints each source macro expansion and stops after
  parsing. Each entry names the invocation and definition sites, then shows
  the input and bound result. Nested expansions print innermost first.
- `--dump-transforms` prints the transformed AST and stops.
- Both AST dumps number bindings from 1 in order of first appearance, so a
  dump does not depend on how many bindings collection issued.
- `--dump-definitions` prints each definition's location and documentation
  and stops.
- `--dump-code` prints unformatted generated code and stops.
- `--dump-symbols` prints the source symbol table and stops.
- `--dump-cpp` prints host-preprocessed text and stops.
- `--dump-cpp-text` is an alias for `--dump-cpp`.
- `--dump-cpp-tokens` prints host-preprocessed tokens and stops.
- `--dump-cpp-symbols` prints the CPP symbol table and stops.
- `--dump-cache` prints the compiler cache and stops.
- `--dump-conformance` prints protocol conformance and stops.

`--dump-definitions` prints what the unit defines after translation has
selected, expanded, and bound it, one `List` form per line. Documentation
generators and repository tools read it instead of scanning source text.
Each unit starts with `(unit PATH)`, so one command can inspect several
files. If the file opens with a block comment after any directives, the command
then prints `(module TEXT)` with the comment as written. Each function,
including
static functions, foreign aliases, and functions a Unit macro or `class`
produced, prints a `function` row, and each `typedef` or `class` prints a
`type` row:

```text
(function (name "Point_add") (display "Point.add") (line 11)
 (source "point.x" 11)
 (span 193 242) (static 0) (origin source) (doc " Adds. ")
 (text "int Point.add(Point p, int k)")
 (type ((func (("Point") (int))) int)) (params ("p" "k")))
(type (name "Point") (kind struct) (line 6) (span 68 113) (private 0)
 (source "point.x" 6)
 (doc " A point. ") (text "typedef struct Point { int x; int y; } Point"))
```

- `name` is the C name and `display` the source spelling, such as
  `Point.add`.
- `line` is the one-based line of a function's declarator or a type's
  statement. A decorated function reports its declarator, and a function a
  macro produced reports the invocation. This line is in the expanded unit.
- `source` holds the authored path and one-based line, resolving module
  members and preprocessor line markers. It is empty for a definition
  without an authored source location. Documentation uses this location;
  `line` and `span` retain their positions in the expanded unit.
- `span` holds the byte offsets that start and end the top-level form that
  produced the definition, including decorators and a `meta` keyword. It is
  empty for a definition the compiler made itself, such as a protocol
  adapter, whose `line` is 1.
- `origin` is `source` for a function written in the file, `macro` for one a
  Unit macro, `class`, or the compiler produced, and `alias` for a foreign
  alias, whose `line` is that of its alias application.
- `doc` is the body of the `/**` comment that ends on the line before the
  form or on its first line, without its delimiters; it is empty when there
  is none. In a Unit macro's template, `$name` in that comment reads as the
  hole's argument as the invocation wrote it, so `$type` documents
  `$scalar(char, ...)` as `char`.
- `text` is a written function's declarator, or a type's statement without
  its `;`, with comments removed and each run of whitespace written as one
  space. It is empty for a function the file does not spell.
- `type` and `params` give a function's canonical type and parameter names,
  as its unit interface records them.
- `kind` is `alias`, `struct`, `union`, `enum`, `callback`, or `class`, and
  `private` is 1 for a type declared with `static`.

After the definitions, the command prints one `meta` row for each `meta`
function whose body is written in the source file. The row is
`(meta (name NAME) (line LINE) (comptime N))`.
`N` is 1 when the function reaches a compiler operation and so has
no runtime form. A compile-time-only function is not part of the
translated unit and has no `function` row.

An inspection that does not write generated files does not need `--out-dir`.
Only one inspection mode runs; the last option given wins.

## Build native artifacts

`build` accepts explicit `.x`, `.c`, `.o`, and `.a` operands. It translates
x2c source, compiles generated and native C, then links an executable. One
input may include another through a directory, as in
`#include "lib/inner.x"`, when both are operands:

```sh
x2c build examples/foreach.x
./a.out
```

The default product depends on the command and target kind:

| Operation | Default product | Intermediate files |
| --- | --- | --- |
| Direct executable build | `./a.out` | Temporary; removed after success |
| Direct compile-only build | `./<input-stem>.o` per input | Temporary unless retained |
| Direct static library | `./lib<first-input-stem>.a` | Temporary unless retained |
| Direct meta module | `./<first-input-stem>.so` | Temporary unless retained |
| Direct runtime module (`--kind module`) | `./<first-input-stem>.so` | Temporary unless retained |
| Direct run | Executable in the work directory | Removed after the run unless retained |
| Manifest build or run | `<project>/.x2c-build/<target-product>` | Retained per target |

`-o <file>`, `-o<file>`, and `--output <file>` name the native product.
For example, `x2c build -o foreach examples/foreach.x` keeps `./foreach`.
If the purpose is to execute the program, use `x2c run examples/foreach.x`.
Directory options place intermediate files; `-o` names the final artifact.

`translate`, `build`, and `run` default to the host's online processor count
for translation and native compilation. Detection failure falls back to one
job. Under Make (`MAKELEVEL` greater than zero), the automatic default is one
job so the outer `make` controls parallelism. An explicit `-j N` or `--jobs N`
overrides either default. The online count does not account for Linux CPU
affinity, container quotas, or memory limits; use `-j` to choose a smaller
limit in those environments.

Parallel builds translate each stale unit in its own worker and generated
directory. Units with the same basename remain separate, and each unit records
its own prerequisites for subsequent build reuse. Parallel translation preserves
native header search and link order.

The driver selects the runtime that matches the compiler and supplies that
runtime's platform libraries. It also derives one object and dependency path
per C source. `--kind static-library` uses the selected archiver:

```sh
x2c build --kind static-library \
  --output /tmp/libwidget.a src/widget.x src/helper.c
```

Use `--export-runtime` to build an executable that can load native x2c
functions. Build its modules with `--kind module`. A module leaves the
runtime unresolved and binds it when the host loads the module. On macOS,
`--loader <host-exe>` instead checks the module against that host at link
time. See [Load native functions](../guide/native-modules.md) for the cache
and reloading rules.

`--kind module --export-runtime` builds a runtime image: a shared object
that holds the whole runtime, for a host process that is not an x2c
program. Modules built without `--loader` bind to the image the process
loaded. On hosts other than macOS the image links `libx2c-pic.a`, the
runtime compiled as position-independent code; a checkout builds it with
`make runtime-pic`. The [Python package](../guide/python.md) is built this
way.

For `--kind module`, use `--function-report <file>` to list public functions.
Each line gives the name and signature of one function. It then describes how
a `Func` passes each value, starting with the result, or explains why a
`Func` cannot call the function. Requesting the report also changes the
build. The compiler omits functions that no `Func` can call instead of
failing the build.

For functions that take or return a `bool` or return a pointer type with no
`Var` tag, the compiler exports a wrapper. The wrapper passes the `bool` as
`int` and returns the pointer as `void *`.

Use `--kind meta-module` to build a native module for compile-time calls. The
module records the content hash of the compiler that built it. It leaves the
runtime unresolved until the compiler loads the module and supplies its own
full x2c runtime.

Use `--native-module <file>` with `translate`, `build`, `run`, or `repl` to
load a module. Repeat the option to load several modules.

```sh
x2c build --kind meta-module --output helpers.so src/helpers.x
x2c run --native-module helpers.so src/helpers.x src/main.x
```

Only the compiler that built a module loads it; any other compiler reports
that the module was built by another compiler before running any of its
code. The compiler loads a module only on request and keeps it loaded until
it exits, and a translation binds only the modules its request names. When
two of them define one name, the first supplies it and the declaration
reports a warning. Modules work on macOS, Linux and WSL.

Other shared libraries are unsupported: x2c does not build a `.so` or
`.dylib` for ordinary programs to link. Supporting them requires
platform-specific position-independent code, visibility, runtime linkage,
library naming, and initialization rules.

When building the compiler from a source checkout, use `--extension <dir>` to
link a package's compile-time code into the compiler. Repeat the option for
each package. The option applies only to a compiler build because it requires
the compiler's sources.

The build includes the package's `src/*.x` and `src/*.c` files. A generated
unit registers the package's `meta` functions under its name. The resulting
compiler can import the package without loading its module.

See [Building the Compiler](../internals/building.md#package-extensions) for
the command and [Native modules](../guide/meta-functions.md#native-modules)
for the contents of a module.

`-c`, or `--compile-only`, stops after compilation. By default, each input
writes `<input-stem>.o` into the working directory. One input may name its
object with `-o`. Several inputs cannot share one `-o` destination.

```sh
x2c build -c first.x second.c
x2c build first.o second.o -o app
```

For several inputs with the same stem, select `--build-dir <dir>` to keep
their objects under `<dir>/obj/` with distinct path-derived names. Without
that directory, colliding object names are rejected before compilation.
A named directory preserves this placement for multiple inputs; single-input
object products still use their default name or `-o`.

Without `--build-dir`, a direct build uses a private temporary directory and
removes intermediates after success. `--save-temps` retains and reuses them
in `.x2c-build`. `--save-temps=<dir>` and `--build-dir <dir>` select the same
retained build directory. The last named directory option wins; bare
`--save-temps` never resets a named directory. All retained builds can reuse
unchanged translation and compilation results. Failed builds keep intermediates
for diagnosis. Bare retention leaves default object products in `.`.

For manifest builds, bare retention leaves the configured or default build
root unchanged. Either named directory spelling overrides that root. Relative
CLI paths start at the invocation directory; paths in the manifest start at
the project root. A named build directory does not move an explicitly named
final product.

`--compile-commands <file>` writes a native compilation database for C tools.
It records the actual compiler argument arrays, working directory, source,
and object output for every compilation, including reused objects. Manifest
builds include the selected target and its dependency targets. The entries
refer to generated C for x2c inputs, so the option also retains and reuses
intermediates. It does not override a named build directory.

```sh
x2c build --build-dir .x2c-build \
  --compile-commands .x2c-build/compile_commands.json examples/foreach.x
```

The destination's parent directory must exist when the build finishes. A
successful build replaces the database atomically; a failed build preserves
the previous file. `run` writes it before starting the program, and `-###`
writes no database. This file describes native C compilation, not x2c syntax
for an editor's C parser.

## Build and run

`run` builds an executable and launches it after the build succeeds:

```sh
x2c run examples/foreach.x -- first -second input.x
```

With explicit inputs, `run` caches the executable under `runs/` in the
[script cache](#run-a-script). The script invalidation rules below apply. If
the inputs are unchanged, `run` launches the cached executable without
printing a build receipt. If it needs to build, it prints `Built executable
PATH in N ms` before launching the program. The first input's absolute path
becomes `argv[0]`.

Use `--rebuild` to force a build or `--clean` to remove the cache entry for
that input list without running the program.

A manifest `run` always relinks the executable and prints `Built target
'NAME' executable PATH in N ms`. Use `-v` to see individual phases, build
receipts, and native commands. Use `-q` to suppress progress and receipts
while keeping program output.

An explicit `-o`, `--build-dir`, `--save-temps`, `--compile-commands`, or
a project manifest keeps the ordinary build path. Use `--build-dir <dir>`
to retain generated files and objects for inspection or reuse. Otherwise
temporary intermediates are removed after the program finishes. `--clean`
and `--rebuild` require the cached path.
Source mapping is on by default; see [Source mapping](#source-mapping).

`--` ends build options. Every later value is passed to the program,
including values that begin with `-` or end in `.x`. The driver expands
response files before it parses options, so `@file` after `--` passes the
file's words, and `@@name` passes the literal `@name`. x2c returns the
program's exit status. `-###` prints the build and run actions without
creating or launching anything. It reads no input file either, so it also
prints the actions for an artifact a planned target would produce.

The program inherits standard input, output, and error, so interactive prompts
and terminal applications work as they do when launched directly. Shell pipes
and redirections also apply to the program; its output is not held until exit.

## Run a script

`script` runs one source file and builds it only when needed. The file name
ends in `.x`, or may be any name when the first line is a shebang:

```sh
x2c script tools/report.x -- first --second
```

The first run builds an executable in the per-user cache. Later runs start
that executable directly, usually in a few milliseconds. Use `--rebuild` to
force a new build.

A change to the script, an included or imported file, a header included by
the generated C, a linked package archive, or a library file selectable with
`-l` triggers a rebuild. So do changes to the compiler, runtime archive, C
compiler, script options, or any of `CPATH`, `C_INCLUDE_PATH`,
`LIBRARY_PATH`, and `SDKROOT`.

The cache records the directories the build searched. It tracks include
directories, `-L` directories, `LIBRARY_PATH`, the C compiler's header and
library search paths, and the directory of each file the build read.

Adding or removing a file in any recorded directory triggers a rebuild. For
example, a new header could shadow an existing one, a `__has_include` test
could change, or `-l` could select a different library. If a `-l` option
resolves to no file in those directories, the script rebuilds on every run.
This can happen with a library found through `-Wl,-L`.

Put options before the script file. A response file before the script
supplies options. The program receives every word after the file unchanged,
including `--` and words beginning with `-` or `@`. The `script` command does
not read a project manifest.

Use `--native-module` to load a compile-time module. The command accepts the
include options `-I`, `--x-include-dir`, `--c-include-dir`, `--c-system-dir`,
and `--package-dir`, along with the C compiler and linker options of `run`.

Other supported options include `-j`, `--source-map`, `--no-source-map`,
`--rebuild`, `--clean`, `-v`, `-###`, `--plain`, `--color`, `--debug`,
`--strict-regions`, `--max-errors`, `--diagnostics-file`, and `--meta-cc`.
Run `x2c help script` for the list.

A successful build prints nothing, so the program's output is all that
appears; build diagnostics still print, and a failed build exits with its
status. `-v` shows the build actions and the final run action. The program
replaces the `x2c` process, so it receives signals and terminal input
directly and its exit status is the command's. Its `argv[0]` is the script's
absolute path. A `--source-map -g` build on macOS keeps its `run.dSYM` beside
the cached executable.

A script file can start with a shebang line and run directly:

```sh
#!/usr/bin/env -S x2c script
```

That line also makes the file a
[script unit](language.md#script-units), which may put its statements at
file scope instead of defining `main`.

A script can split its code into local modules with ordinary includes, such
as `#include "lib/report.x"`. `x2c script` translates, compiles, and links
every local `.x` file the script includes, directly or through another
module, and a change to any of them rebuilds the script. Runtime and package
modules come from their archives instead.

`env -S` splits the line into words. Where `x2c` has a fixed location, the
interpreter path works without it: `#!/usr/local/bin/x2c script`.

Run `x2c env cache_dir` to see the cache root. The compiler uses
`X2C_CACHE_DIR` if set, then `$XDG_CACHE_HOME/x2c`, then `~/.cache/x2c`.

The cache stores scripts in `scripts/` and programs built by `run` in
`runs/`. Concurrent runs of the same script wait for a single shared build.
Each ordered list of inputs has its own `run` entry. The commands `script`
and `run` never share an executable.

Use `x2c script --clean <file>` to remove a script's cache entry without
running it. Each build removes entries from both directories if their first
input no longer exists. You can also remove the entire cache safely.

## Selecting inputs

Shell wildcards work because the shell expands them into explicit operands:

```sh
x2c build --output /tmp/tool src/*.x
```

x2c does not expand wildcard operand text or recurse through directory
operands. Naming a directory does not select the sources under it.

Response files hold long explicit command lines:

```text
build
--output
build/tool
-I
include
src/main.x
src/parse/parse.x
```

Invoke one as `x2c @build.rsp`. Whitespace separates arguments;
single and double quotes preserve whitespace; backslash quotes the next
character. A first-non-whitespace `#` begins a comment. Response files may
include other response files, but cycles are rejected. `@@name` passes the
literal operand `@name`.

## Start a project

`new` invokes the shipped `x2c-new` command to create a project that builds
and runs as written:

```sh
x2c new hello
cd hello
x2c run -q            # Hello, world!
x2c run -q -- Ada     # Hello, Ada!
x2c test
```

In a source checkout, `./x2c` no longer names the compiler after `cd hello`.
Set `compiler="$PWD/x2c"` in the repository root first, and write
`"$compiler"` in place of `x2c` after changing directories.

`x2c new` writes the program to `src/main.x`, a passing test to
`tests/main_test.x`, and the default build directory `.x2c-build/` to
`.gitignore`. The manifest in `x2c.toml` has one executable target named
after the directory:

```toml
[target.hello]
sources = ["src/*.x"]
```

The directory may be missing or empty; `x2c new .` fills the current empty
directory. `new` exits with an error for any other existing path and never
overwrites a file. The target name is the directory's last component and may
contain letters, digits, `_`, and `-`. `-q` suppresses the
`x2c: created <dir>` line and the next steps.

## Project manifests

When `build` or `run` has no explicit input operands, x2c searches the current
directory and its parents for the nearest `x2c.toml`. `--manifest-path` selects
one exact file and disables discovery. Explicit input operands do not use a
nearby manifest.

The build root defaults to `.x2c-build` under the project root. Executables
use the target name there; static libraries use `lib<target>.a`, and meta
modules use `<target>.so`. A target's `output` overrides that product path.
With one target, no target selection option is needed. With several targets,
select `--target` or set `project.default-target`. Profiles apply only when
selected with `--profile`; naming a profile `release` does not activate it.

```toml
[project]
name = "demo"
default-target = "demo"
build-dir = "build/x2c"

[target.core]
kind = "static-library"
sources = ["src/core/*.x"]
exclude = ["src/core/experimental.x"]
include-dirs = ["include"]

[target.demo]
sources = ["src/main.x", "src/commands/**/*.x"]
dependencies = ["core"]
libraries = ["m"]

[target.demo.profile.release]
optimization = "O2"
debug = false
```

The manifest lists the sources of each target and how the targets depend on
each other. Relative paths start at the manifest directory. Its `*`, `?`,
and bracket patterns stay within a path component; `**` recurses. As in a
shell, a name that begins with a dot matches only where the pattern has a
literal dot. Matches are deduplicated and bytewise sorted. Unmatched patterns,
unknown targets, and dependency cycles are errors before any action runs.

Static libraries can depend on other static libraries. Each archive holds
the target's own objects. An executable or module links each reachable
archive once, before the libraries it uses.

A target can also include the x2c sources of each library it reaches. The C
compiler finds their generated headers without further settings. The include
itself resolves like any other, so name the library's source directory in the
including target's `include-dirs`, or use a path relative to the including
file. With `include-dirs = ["src/core"]` in `demo` above, `src/main.x` can use
`#include "core.x"`.

The manifest accepts these keys:

| Table | Keys |
| --- | --- |
| `[project]` | `name`, `default-target`, `build-dir` |
| `[target.NAME]` strings | `kind`, `output` |
| `[target.NAME]` arrays | `sources`, `exclude`, `dependencies`, `native-modules`, `include-dirs`, `package-dirs`, `defines`, `c-flags`, `library-dirs`, `libraries`, `link-flags` |
| `[target.NAME.profile.PROFILE]` | `optimization`, `debug`, `defines`, `c-flags`, `link-flags` |

In a profile, `optimization` is a string, `debug` is a boolean, and the
other keys are arrays. To build a native module, set
`kind = "meta-module"`. A target's `native-modules` field lists the module
targets to load during translation. Like `dependencies`, those modules build
first. If a module changes, x2c retranslates every target that loads it.

Command-line options for target, profile, kind, output, build directory, and
tools override the corresponding defaults. For both `build` and `run`, use
`--target <name>` to select a manifest target and `--profile <name>` to apply
a build profile. The selected target must define that profile. Each
dependency uses the profile if it defines one with that name. Otherwise it
keeps its own settings.

You cannot combine explicit input operands with `--manifest-path`,
`--target`, or `--profile`. The `-c` option requires explicit operands.

### Pinned packages

A `[dependencies]` section pins packages by exact version. Each key is a
package name in the index and each value is the version in that index
row:

```toml
[dependencies]
pcre2 = "10.48"
```

This is separate from a target's `dependencies` field, which lists other
targets in the same manifest.

`build` and `run` resolve the section once the manifest and the selected
target are known good, and before planning. Resolution follows package pins
in each package's own `x2c.toml`. A pinned package
missing from the x2c home at that version is installed through the
index, the same way [`x2c install <name>`](#packages) does, and `--index`
selects another index. The resolution is then written to `x2c.lock` beside
the manifest, one `name version kind platform url sha256` row per package.
Keep that file with the manifest so a later build reproduces the same
packages. Native `bundle` rows are platform-specific. Before building on
another platform, [remove incompatible
rows](../guide/packages.md#pin-packages-in-a-project).
A manifest with no `[dependencies]` section pins nothing, so a lockfile
left beside it is removed.

If the lockfile covers every pin and the x2c home already contains those
versions, the build reads no index and makes no network request.
For a source archive, the build compares the SHA-256 in `SOURCE.json`
with the digest in the selected row. A conflict stops the build before
reuse. The build leaves the installation and the lockfile in place.
An explicit local path overrides the archive at the recorded version.
The check compares recorded digests when available. It does not hash
the installed source tree.

For a missing package covered by the lockfile, the build uses the recorded
URL and SHA-256 digest. Changes to the index cannot change which archive it
installs. The build consults the index only for pins missing from the
lockfile. If the index cannot supply a requested version, the build stops and
reports both versions. After resolution the build rewrites the lockfile to
match the manifest's pins.

A dry run installs nothing and writes no lockfile. The language server never
installs packages.

## Include and package directories

`-I <dir>` is the shared include option. Repeated paths keep command order,
and the first matching path wins in x2c quote-include collection, any
requested x2c host preprocessing, and generated C compilation.

The exceptions are:

```text
--x-include-dir <dir>  x2c collection and x2c preprocessing only
--c-include-dir <dir>  C compilation only, ordinary include semantics
--c-system-dir <dir>   C compilation only, system-header semantics
```

`--package-dir <dir>` adds a package root, a directory of x2c packages. An
`import` statement searches only package roots, so a package directory
beside the source is found only when the source's directory is a root, as
with `--package-dir .`. `translate`, `build`, `run`, `script`, `env`, and
`repl` accept the option, and it repeats like `-I`.
After the explicit and manifest directories, every command also searches
`<home>/packages` when that directory exists.

Explicit `--package-dir` directories, or a target's `package-dirs` in
`x2c.toml`, also select ownership when compiling package sources. Sources
under `<dir>/<name>/src/` compile with the `<name>__` public-name prefix.
Automatic home search resolves imports; source compilation uses explicit
package directories. Compile providers for direct `#include` as ordinary
sources with flat names, and consume package-compiled providers through
`import`.

## C compiler and linker options

`build`, `run`, and `script` pass these options to the C compiler and
linker. `-D` and `-U` define and undefine a macro for
x2c's optional [preprocessing](language.md#preprocessing) with `--cpp`, for
requested host preprocessing, and for C compilation. `translate` accepts them
too, and the C generated with them needs the same options. Optimization,
debug, and `-Xcc` are compile-only; `-L`,
`-l`, `--rpath`, `-Wl,`, `-Xlinker`, and `-framework` are link-only.
`-pthread` reaches both the compile and the link. Unknown options are
rejected. `--rpath <dir>` records `<dir>` in the program as a place to find
shared libraries when it runs; a package bundle may include it.
`-framework <name>` links a native framework on macOS.

To select the C compiler, x2c checks `--cc`, `X2C_CC`, `CC`, and the
installed toolchain record in that order, then defaults to `cc`. For the
archiver it checks `--ar`, `X2C_AR`, `AR`, and the installed record, then
defaults to `ar`.

Project `meta` code runs on the compiler's host. The host compiler is
selected separately from the target `--cc`. In order, x2c checks `--meta-cc`,
`X2C_META_CC`, `META_CC`, and the installed record's `META_CC`, then defaults
to `cc`. The `translate` command also accepts `--meta-cc`.

Omitting optimization, debug, define, and undefine options preserves host
defaults. x2c neither splits `CFLAGS` and `LDFLAGS` into shell words nor uses
them implicitly.

For every C compilation it runs, x2c selects signed plain `char`. The
runtime requires an eight-bit signed `char`, even on hosts whose C compiler
defaults to unsigned plain `char`.

## Packages

`install`, `remove`, and `list` dispatch to the shipped package command.
The driver expands response files once. The package command parses their
options and help with the driver's own option parser.
The equivalent `x2c package install`, `x2c package remove`, and
`x2c package list` forms pass arguments literally, like other external commands.

`install`, `remove`, and `list` manage `<home>/packages`; see
[install packages](../guide/packages.md#install-packages). `install` takes
one operand: a local directory, a local `.tar.gz`, a URL with `--sha256
<hex>`, or a name resolved through the index (`--index <url-or-path>`
overrides the default). `--force` accepts a bundle built by another x2c
version. `remove` takes one installed name; `list` prints `name version
kind` lines on standard output, and the install and removal receipts go to
standard error with the other action output. Refusals, including a package
whose sources or install marker are damaged, exit with status 2 and leave
the installed set as it was. One install or removal in a home runs at a
time; the lock is released once the packages are in place, so a `run` that
installed a dependency does not hold it while the program runs.

A project manifest can pin packages instead of installing them by hand; see
[pinned packages](#pinned-packages).

## Compiler updates

`install`, `remove`, and `list` manage packages. `update` manages an official
compiler installation:

```sh
x2c update
x2c update --version 0.17.0
```

The command's check option reports the installed and available versions
without changing the installation or downloading a compiler archive.
`x2c help update` lists that option, and
[Install a release](../guide/installation.md#install-a-release) shows it.
Ordinary updates install only a newer version. An explicit version can
select an older release deliberately.
The target is the invoked executable's installation, not `X2C_HOME`, the
working directory, or another executable on `PATH`. The recorded release
source supplies update metadata; ambient installer variables do not change it.
Candidate installations pinned to a staging tag require their release
installer to select another candidate; a version number alone does not select
candidate bytes. A successful check returns 0 whether an update is available
or not. Errors return 1 and invalid options return 2.

Source installations report the `make install` command for their checkout.
Unknown-origin installations require an explicit reinstall to establish their
origin. A release update does not switch a source installation to releases.

Stop builds and other installation work before updating. Native bundles and
source packages built for another compiler version block replacement.
Use `x2c list` and `x2c remove NAME` before updating. Reinstall the packages
with the new compiler and [update native pins](../guide/packages.md#pin-packages-in-a-project).
Move any unrelated files outside the prefix. The installer rejects
unexpected files outside `packages/`.

The installer stages and checks the replacement before changing the prefix.
It excludes concurrent installers and restores the old prefix after a handled
replacement failure. An unhandled interruption can leave a backup and a lock;
the next attempt reports recovery instructions. Do not delete those files
before restoring the installation. Replacement is not atomic for concurrent
compilation, and there is no retained-version rollback command.

## Environment

Run `x2c env` to see the resolved settings as `name = value` lines. Use `x2c
env <name>` for one value. The report reflects options such as
`--package-dir`, `--cc`, and `--ar`.

The report includes the home, executable, include directory, runtime archive,
prelude interface, package roots, C compiler, archiver, and script cache
root. The field `libexec` gives the external command directory. The field
`identity` identifies the compiler executable.

The prelude is the runtime interface `x2c.xi`. The compiler can reuse its
declarations if the compiler identity, source and dependency hashes, and
include roots all match. If the prelude field is empty, the interface is
missing or a source or stage change requires the compiler to read `lib/x2c.x`
once per process.

The field `prelude_missing` lists runtime units included by the prelude whose
own interfaces are missing or stale. The compiler reads each of these units
from source once per process. After the stage builds converge, this field is
empty.

```sh
x2c env
x2c env runtime_lib
```

The home is `X2C_HOME` when set. Otherwise the compiler walks up from its
executable, then from the current directory, to the nearest directory holding
`include/` and `etc/compiler-prelude.x`. Either way the home is reported and
compared as an absolute path with symbolic links resolved, so a relative or
symlinked `X2C_HOME` selects the same stage, prelude, and runtime archive as
its real path. A source checkout and an
[installed prefix](../guide/installation.md) are both homes. A stage compiler
under `<home>/builds/<n>/` links that stage's runtime archive. Any other
compiler links `<home>/lib/libx2c.a` when it exists, and otherwise
`<home>/builds/0/libx2c.a`, the stage 0 runtime whose headers a source
checkout's `include/x2c` names.

`X2C_META_TIMEOUT` limits one `$` call in the project meta helper to that
many seconds, 60 by default; `0` removes the limit. A call past the limit
stops the helper and is reported at the call.

Other sections describe the remaining environment variables: `X2C_CC`,
`CC`, `X2C_AR`, `AR`, `X2C_META_CC`, and `META_CC` in
[C compiler and linker options](#c-compiler-and-linker-options);
`X2C_CACHE_DIR` and `XDG_CACHE_HOME` in [Run a script](#run-a-script);
`MAKELEVEL` in [Build native artifacts](#build-native-artifacts); and
`NO_COLOR` in [Progress and receipts](#progress-and-receipts).

## Commands

The built-in commands are listed by `x2c help`. External commands are separate
programs named `x2c-<name>` in the directory printed by `x2c env libexec`.
An installed prefix and a development install in `bin/` use
`<home>/libexec/x2c`; a checkout's `./x2c` uses `builds/0/libexec`. The
driver does not search `PATH` for them. `x2c help` lists their summaries
from that directory's `commands.txt`.

The driver passes arguments after an external command name directly to its
program, including arguments beginning with `@`. The external command owns
its options and help, so `x2c help <name>` and `x2c <name> --help` run the
program's `--help`. Built-in commands retain response-file expansion.

`x2c help` groups the installed commands by task:

- **Build & Run**. [Translate to C](#translate-to-c) with `translate`,
  [build](#build-native-artifacts) and [run](#build-and-run) native targets,
  [create a project](#start-a-project) with `new`, or [run a script](#run-a-script)
  with `script`.
- **Develop & Inspect**. Inspect the [environment](#environment) with `env`
  or get [help](#help-version-and-status). Generate bindings with [`bind`](#x2c-bind),
  inspect code with [`graph`](#x2c-graph) and [`lint`](#x2c-lint), connect
  an editor with [`lsp`](#language-server), try the [`repl`](../guide/repl.md),
  run [`test`](#x2c-test), or build and preview a [web application](#x2c-web).
- **Packages & Updates**. Manage [packages](#packages) with `install`, `remove`,
  `list`, or `package`. Check for [compiler updates](#compiler-updates)
  with `update`.

### x2c cache

The experimental `cache` command is available in a checkout after
`make commands`. `x2c cache status` prints the resolved cache root and the
entry count and allocated bytes by family. It uses the same root as
`x2c env cache_dir`.

```sh
x2c cache status
x2c cache prune --older-than 30d
```

`prune` previews whole project and support meta cache entries whose latest
file or directory modification is older than the given number of days.
Use `--kind project` or `--kind support` to select one family, and `--list`
to print each selected path relative to the cache root. Other cache families
and unrecognized entry names are outside the prune scope.

Use `--apply` to repeat the scan and remove the entries it selects. Before
applying, let all processes that use this cache root exit. Active compilers
can need a helper or support object after releasing their build lock.
If removal fails after moving an entry out of use, its remaining files stay
under a `.prune-*` directory in `meta/`.
Allocated bytes come from file metadata and may differ from the disk space
reclaimed when files share storage.

### x2c web

Build a terminal program on your development machine. The last argument
names a new directory for the public files. All paths are relative to
your current directory.

```sh
x2c web build program.x public
x2c web preview public
```

See [Build a terminal program](../guide/installation.md#build-a-terminal-program)
for prerequisites, multiple source files, termbox2 and embedded data.

Press Control-C to stop the preview. You can serve `public/` unchanged on
a static website. To save an offline package and host it, run the
following commands. If you already have a browser app, start with its
public directory and skip the build.

```sh
x2c web pack public release
x2c web host release
```

- `preview PUBLIC [LOCAL_IPV4 [PORT]]` packages the public files in memory
  and serves them over HTTPS. Restart after changing the files.
- `pack PUBLIC RELEASE` writes the installable files to a new directory.
  You can deploy that directory unchanged on a static HTTPS host.
- `host RELEASE [LOCAL_IPV4 [PORT]]` serves a saved package. It checks the
  files against the digests in its service worker before listening.

Preview, pack and host use Node 26. Both servers use an existing mkcert CA,
print a URL and QR code, and stop on Control-C. The default port is 8443.
To test on this machine only, specify `127.0.0.1`. For example, run
`x2c web preview public 127.0.0.1 8444`.

See [Install a web app on an iPhone](../guide/installation.md#install-a-web-app-on-an-iphone)
for the input layout, certificate requirements and offline updates.

Both servers can also [serve an ordinary guide alongside an app](../guide/installation.md#serve-an-ordinary-guide-alongside-an-app)
on the same origin.

### x2c bind

Use `x2c bind` to generate package bindings from a C header. Run `x2c help
bind` for options. If you run the command again, it replaces only the marked
region in the package's entry unit.

When a function takes an opaque struct pointer as its first parameter, the
command names a handle type for that pointer and generates an inline method
that calls the function. For a pair such as `open` and `close`, it adopts
`Cleanup` for the release operation. Functions without a handle receiver
remain C calls through the header.

The receiver's name is the initial of the handle type. Other parameters keep
their names from the C header where available. Unnamed parameters and
conflicting names take a positional name such as `arg1`.

You supply the ordinary x2c API, Error conversion, dependency pins, and
license files. See [Wrapping a C Library](../guide/wrapping-c-libraries.md).

### x2c graph

`x2c graph` inspects x2c source graphs: it saves and queries snapshots of a
build, or analyzes source files directly. Run `x2c help graph` for its
subcommands.

### x2c lint

`x2c lint` checks x2c source style and idioms. Run `x2c help lint` for
its rules and rule-selection options.

`x2c lint` reports an unreadable input's path and system error on standard
error and exits `1`, while checking the other readable inputs. This also
applies when checking formatting or showing formatting differences. The lint
command treats `-` as an ordinary file name in these modes.

### x2c test

`x2c test [options] [files-or-directories...]` builds and runs project test
programs. Installed compilers include the command; a checkout builds it with
`make commands`. With no operands, it searches below the nearest `x2c.toml`,
or the current directory. Discovery selects `.x` and `.xp` files whose names
start with `test_` or whose stems end in `_test`. It also selects both extensions
inside `tests/`, excluding `.x2c-build/`. Directory matching is relative to the
selected project or search root; an ancestor named `tests` does not select application sources.

`--manifest-path FILE` selects that manifest and `--target NAME` its
target, as for `build`. The selected target's include and package
directories are forwarded to each build. The command builds its prerequisite
libraries and native modules. It links the archives in dependency order and
loads the modules when translating each test.
Concurrent runs print each
file's captured output in discovery order. When several files run, a
`Testing <file>` line precedes each file's output, and failure locations
are relative to the working directory. Each file runs through
`x2c script`, so local `.x` includes compile as helpers. The script cache
lives under `.x2c-build/tests/scripts/`, with a separate entry named from
each file's stem and path hash.

`-j <n>` runs up to `<n>` test files concurrently, and `-q` suppresses
successful test lines. `--profile <name>` uses that manifest profile, as for
`build`. The options that select and list tests by name pass through to each
test program; `x2c help test` lists them, and
[Selecting tests](../guide/testing.md#selecting-tests) describes them.

The final line reports passed and failed files and tests. With a test-name filter,
files containing no matching tests are omitted from output and file counts.
The command returns 2 if filters select no tests across the whole run,
including when listing tests, or if discovery finds no files. Actual build or
test failures return 1 even when other files have no matches. See
[Testing](../guide/testing.md) for the test library and assertions.

## Editors

`x2c lsp` serves editors through the Language Server Protocol. Any editor
with an LSP client can start it; the VS Code extension starts it for you.

### Language server

Installed compilers include the language server. A checkout builds it with
`make commands` for the matching `./x2c` compiler. Run `x2c lsp` from
the workspace root to serve editors over stdio. The server uses LSP 3.17 with
UTF-16 positions and incremental document synchronization. It also accepts
full-document replacements. One process serves one workspace and keeps the
compiler resident. It provides frontend diagnostics,
definition navigation, type hover, completion, symbols, references, and
rename.
It does not report errors left to the native C compiler, such as unresolved
C identifiers.

Set `initializationOptions.arguments` to ordinary `build` or `translate`
arguments. An empty list discovers `x2c.toml` and its default target, or
analyzes the current file when there is no project. For example, use
`["build", "--target", "app", "--profile", "debug"]` to select a target.
The selected target must include the source as an input. For a header or
macro file outside that input list, open its owning source or configure a
direct `translate` command with the needed include and package options.

An editor that sends unsaved buffers gets diagnostics and locations from
that text. Changes invalidate analyses of units that read the changed file.
The compiler reparses whole units. Between messages the server indexes one
pending target input at a time. Native CPP symbol modes cannot
consume unsaved source text and report that limitation. Macro-generated
syntax can lack a physical definition or identifier location.

The server reclaims retained history at idle checkpoints while preserving the
editor connection, current buffers, and exported results. The next analysis
rebuilds compiler state. Each checkpoint resets macro and native-module
process state.

For Neovim with built-in LSP support:

```lua
vim.api.nvim_create_autocmd("FileType", { pattern = "x2c",
  callback = function(ev)
    vim.lsp.start({ name = "x2c", cmd = { "x2c", "lsp" },
      root_dir = vim.fs.root(ev.buf, { "x2c.toml", ".git" }),
      init_options = { arguments = {} } })
  end })
```

The language server uses the grammar role and visible symbols at the cursor
for completion. Document symbols list the functions and types you defined in
the current file. Workspace symbols search the definitions indexed so far.
The editor's syntax grammar controls coloring.

The server publishes Hints for language lint rules and the `member-arrow`,
`contains-in`, `expression-body`, and `plain-string` idioms. A Quick Fix
edits the current buffer only when the proposed text and the original produce
byte-identical C and headers. Native CPP modes require files on disk and omit
overlay fixes.

For references and rename, the server analyzes the selected target's inputs
and build dependencies in sequence, using unsaved buffers. Without a manifest
it searches only the current document. Rename requires a physical definition
inside the workspace.

Renaming a type updates related method-owner qualifiers and C spellings.
A type rename is refused when its defining file is outside the selected source
units. This includes imported package and header types whose
owning units are not searched.
Rename a method at `value.member` with the new member name. If you select a C
spelling such as `Type_member`, keep the owner prefix in the new name when
member calls use that binding.

The server runs macros during analysis. Start it only for workspaces you
trust. Formatting and native C compiler diagnostics are outside this server's
scope. Queued requests can be cancelled. A running request finishes
before the server handles another message, including a reference or rename
request that analyzes several inputs.

### VS Code diagnostics, definitions, and hover

Install the x2c extension, `x2c-lang.x2c-syntax`, from the VS Code
Marketplace. From a source checkout, you can instead build a VSIX from
`etc/vsc-extension` and install it with **Extensions: Install from VSIX**.
VS Code 1.82 or newer is required. The extension starts
`x2c lsp` and uses its standard language client for synchronization,
diagnostics, definition navigation, hover, completion, symbols, references,
rename, and cancellation.

Installed compilers include the server. To select a particular
installation or a checkout build, set:

```json
"x2c.semantic.compilerPath": "/path/to/x2c/bin/x2c"
```

Selection order is an explicit `x2c.semantic.compilerPath`, `x2c` on
`PATH`, then `~/.local/x2c/bin/x2c`. The extension does not automatically
select a workspace's `./x2c`; select a development compiler explicitly.
An explicit selection never switches to another compiler. The **x2c** Output
channel shows the selected executable, selection reason, and server errors.
Startup failures show a notification with **Show Output**. After repairing
an installation, reload the window or change the x2c settings to retry.
The extension does not build or install the compiler.

Configure the server with ordinary compiler arguments:

<div class="reading-wide">

```json
"x2c.semantic.arguments": ["build", "--target", "app", "--profile", "debug"]
```

</div>

The extension passes this list as `initializationOptions.arguments` and
synchronizes open local buffers, including unsaved headers and manifests.
It restarts the client when x2c settings or workspace folders change.
Semantic execution requires a trusted local workspace because compilation
can run macros. Untrusted and virtual workspaces retain syntax highlighting.
Set `"x2c.semantic.enabled": false` to disable semantic execution.

## Compiler diagnostics

Translation reports each diagnostic on standard error as
`file:line:column: code: message`, followed by the source line, a caret, and
any notes. A warning reads `file:line:column: warning: code: message`. `file` follows the rule for the JSON `file` field below: relative
to the working directory for a source inside it and absolute otherwise. A
unit stops after 20 errors. `--max-errors <count>` changes that
bound for `translate`, `build`, `run`, and `script`, and `--max-errors 0`
removes it. When the bound is greater than one, a unit that reaches it ends
with `limit: too many errors, stopping`. With `--max-errors 1`, the unit's
output ends after its first error. The
[diagnostics section](language.md#diagnostics) of the language reference
describes which errors are reported together.

### Warnings

Ordinary translation reports warnings without stopping the build. Warnings
do not count against `--max-errors`. A warning reports code that may be
deliberate; leave the code unchanged when it is.

Eight codes are reported as warnings:

- `region` reports that a value allocated inside a region can still be reached after
  the region ends, and names how it leaves. Its note gives the line that
  opened the region.
- `after-free` reports that a local was read after a call freed it, such as
  `Scope.free`, `Array.free`, or `cleanup`.
- `bad-free` reports that `Scope.free` or `Scope.realloc` was given a literal, a
  local's address, or other storage no Scope allocator returned.
- `literal` reports that a bare word in quoted data has the name of an
  object-like `#define`. The word is a `Symbol` there. The warning shows the
  unquoted spelling that inserts the macro's value.
- `macro` carries what a macro reported through `x2c_diagnostic_warn`, at the
  invocation, with the notes the macro supplied.
- `conversion` reports that a cast or explicit converter call spells a conversion
  its destination already performs.
- `shadow` reports that a protocol binder shadows a visible type name.
- `native` reports that a native `meta` prototype names a function that both the
  compiler and a native module define, or that more than one native module
  defines.

[The Region Model](../guide/regions.md) explains what the first three cover
and what they do not detect. [Scopes and Lifetime](../guide/memory.md) shows
the patterns that avoid them.

Use `--strict-regions` with `translate`, `build`, `run`, or `script`, or
write `#pragma x2c strict-regions` in a single translation unit. Strict mode
enables conservative checks for frame stores and reads after a region ends.
It treats all region diagnostics as errors and stops translation before
emitting `.c`, `.h`, or `.xi` files. Changing `--strict-regions` invalidates
cached outputs in `x2c build`.

`--diagnostics-file <file>` writes the same diagnostics to `<file>` as JSON
Lines instead of standard error:

```sh
x2c build --diagnostics-file /tmp/app.jsonl --output /tmp/app app.x
```

x2c creates or truncates the file when the command starts, so a command with
no diagnostics leaves it empty. Each line is one JSON object:

<div class="reading-wide">

```text
{"code":"type","message":"operator 'is' requires Var on the left","severity":"error","file":"app.x","line":9,"column":16,"length":2,"position":120,"notes":["operand type: int"]}
```

</div>

- `code` is the diagnostic category, such as `parse`, `type`, `macro`,
  `protocol`, `xform`, `region`, `warning`, or `limit`.
- `severity` is `error`, `warning`, or `note`. It records how the report was
  submitted, so each entry in a category with both severities, such as
  `region`, `literal`, or `macro`, has its own severity. The `limit` notice
  is a `note`.
- `file` is relative to the working directory for a source inside it and
  absolute otherwise. A pseudo-source such as `<stdin>` keeps its name.
- `line` and `column` are one-based, `length` is the token width in bytes,
  and `position` is its zero-based byte offset. All five location fields are
  `null` for a diagnostic without a location.
- `notes` holds the same note text printed on standard error, with multiple
  notes joined by spaces. The field has no text when the diagnostic has no
  notes.

Macros and `meta` functions may print to standard output and standard error,
so neither stream contains JSON. Parallel translation workers share the file;
each diagnostic is one appended write, so lines never interleave. A diagnostic
is written when it is reported, and the file is complete when the command
exits, including after a failed unit. Command-line, host preprocessor, C
compiler, and linker failures are not compiler diagnostics and remain on
standard error; the exit status reports the failure.

## Progress and receipts

Commands report completed translation, C compilation, archive, and link
phases on standard error. A final build receipt identifies the artifact,
elapsed time, generated C and header size, host compiler and job count,
intermediate directory, and output size. Manifest builds name each target.
Warm builds mark reused translation, compilation, and static archives as up
to date. Executables always relink so changed libraries and native linker
inputs take effect.

On a capable terminal, work lasting at least 125 ms may also use one transient
progress line. x2c does not enter raw mode, switch screens, or read terminal
input, and Make recipes show it too. Redirected standard error also uses stable
newline-delimited receipts and no automatic color.

Use `--plain` for stable receipts without terminal rendering or color. Use
`-q` or `--quiet` to suppress successful progress and receipts. Diagnostics
and program output still appear. The option `--color=auto|always|never`
controls color, and `NO_COLOR` disables automatic color.

Use `--debug` for compiler debug logging. For native debug information that
lets you debug the original x2c source, use `-g -O0`. These options also work
with `script`. To inspect generated C after `build` or `run`, add
`--save-temps`. Scripts retain their cached builds.

`--verbose` prints each command as it runs. `-###` prints the same commands
without running them. Use them first when checking runtime selection, include
order, or which phase a flag reached. Neither prints completion receipts into
that output, and the inspection modes keep progress out of their stdout data.

## Dependencies and external builds

Translation depfiles contain the primary source, transitive quote-includes,
and the runtime, macro, and embedded-text files that unit read. The
native driver adds `-MMD -MP -MF -MT` per object and rejects conflicting
dependency flags passed through `-Xcc`.

Persistent direct and manifest builds use x2c depfiles for translation reuse.
Before reusing a native object, the selected C compiler preprocesses its source
with the current native flags and environment. Changed header search results
and `__has_include` conditions therefore rebuild the object; unchanged native
input reuses it. C depfiles remain available to external build tools. Missing
artifacts and missing, corrupt, or old private state are cache misses rather
than project errors.
Manifest comments and whitespace do not invalidate reuse; changed effective
settings still rebuild the affected actions.

External Make builds are supported. They can call `translate --out-dir`,
include its `.d` files, and set their own C compiler and linker flags.
A project can run its own native build instead of using the driver.

For example, from the root of a source checkout, which supplies
`include/x2c` and `builds/0/libx2c.a`, you can translate an example and
compile its C output yourself:

```sh
./x2c translate --out-dir /tmp/x2c-example examples/foreach.x
cc -iquote include/x2c /tmp/x2c-example/foreach.c \
  builds/0/libx2c.a -lm -o /tmp/x2c-example/foreach
/tmp/x2c-example/foreach
```

## Help, version, and status

`x2c help` lists commands and global options. `x2c help help` prints the
usage of `help` itself. For a command's options, run `x2c help <command>`
or `x2c <command> --help`.

`--help` (`-h`) and `--version` (`-V`) write to standard output and return
`0`. Source, host-tool, and link failures return `1`. Invalid commands,
options, response files, manifests, and preflight state return `2`. After a
successful `run`, the program's status is returned. Diagnostics and action
output use standard error; requested dumps and program output use standard
output.
