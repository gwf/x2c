# x2c

C with batteries, without bullshit.

x2c extends C with collections, dynamic values, pattern matching, scoped
allocation, exceptions, threads, and compile-time macros written in x2c. It
compiles to C and uses ordinary C compilers and libraries. You can use the
added features where they help and keep ordinary C elsewhere.

## Quickstart

1. Install a release and put `x2c` on your shell's search path. You need a C
   compiler named `cc`. See the
   [supported platforms](docs/src/guide/installation.md#supported-platforms).

   ```sh
   curl -fsSL https://x2c-lang.dev/install.sh | sh
   export PATH="$HOME/.local/x2c/bin:$PATH"
   ```

2. Create a project, run its greeting, and run its starter test.

   ```sh
   x2c new hello && cd hello && x2c run && x2c test
   ```

   If your installed release creates only the program, save the first
   [test example](docs/src/guide/testing.md) as `tests/main_test.x` in a new
   `tests/` directory and run `x2c test` again.

3. Open the native playground to try expressions interactively.

   ```sh
   x2c repl
   ```

Try the [browser examples](https://x2c-lang.dev/examples/) to run WebAssembly
and compare x2c with the generated C source and header side by side. Open the
[live x2cui demos](https://x2c-lang.dev/examples/apps/) to interact with the WebGL 2
gallery and stress test.

## A small example

Save this as `hello.x`:

```x2c
int main(void) {
  Array names = ["Ada", "Grace", "Linus"];
  foreach (String name in names)
    printf("Hello, %s!\n", name);
  return 0;
}
```

Array literals and iteration work alongside ordinary C functions. The core
runtime types need no include; other library modules name their `#include`
on their [reference page](docs/src/library/modules/index.md). The
[language walkthrough](examples/tours/language/) progresses from values to
classes, operators, patterns, macros, and threads. The shorter
[essentials walkthrough](examples/tours/essentials/) explains the key
distinctions and gotchas.

Run `x2c run -q hello.x` to see the greetings. To keep an executable, use
`x2c build hello.x -o hello`.

## Command-line tools

The compiler ships eleven commands alongside its built-in operations. Use
`x2c help <command>` for arguments and options.

| Task | Commands |
| --- | --- |
| Start, build, and test a project | `new`, `build`, `test` |
| Explore libraries and inspect code | `repl`, `graph`, `lint` |
| Connect an editor | `lsp` |
| Wrap C headers and manage packages | `bind`, `package` |
| Check for and install compiler releases | `update` |
| Build, package, host, and preview web applications | `web` |

## Build from source

The compiler and runtime are written in x2c.
A source build needs a GCC- or Clang-compatible C compiler, `ar`, GNU Make,
Git, and Bash. You do not need an existing x2c compiler: the checkout
contains generated C for the bootstrap.

```sh
git clone https://github.com/gwf/x2c.git
cd x2c
git checkout main
make build-safe
make commands
./x2c run -q examples/foreach.x
```

`make build-safe` builds the compiler as `./x2c`. `make commands` builds the
commands it runs, such as `x2c new`, `x2c test`, and `x2c repl`. The
[installation guide](docs/src/guide/installation.md) lists supported
platforms and covers installing from source, a first project, and upgrades.

## What to explore

- [Examples](examples/README.md): small programs and larger applications you
  can run and modify.
- [The book](docs/src/index.md): language guide, reference, standard library,
  and compiler internals. Start with [values](docs/src/guide/values.md) and
  [idioms](docs/src/guide/idioms.md), or download the
  [book PDF](https://x2c-lang.dev/x2c-book.pdf).
- Cheatsheet: [printable PDF](https://x2c-lang.dev/x2c-cheatsheet.pdf) /
  [web version](https://x2c-lang.dev/cheatsheet/).
- [C libraries](packages/README.md): optional packages for databases, graphics,
  networking, parsing, and other native libraries.
- [Command-line reference](docs/src/reference/cli.md): compilation, projects,
  scripts, inspection, and build options. `./x2c --help` lists commands.
- [Editor support](docs/src/reference/cli.md#editors): the
  [VS Code extension](https://marketplace.visualstudio.com/items?itemName=x2c-lang.x2c-syntax)
  highlights x2c source and starts the language server. Other editors start
  `x2c lsp` themselves.
- [Benchmarks Game suite](examples/shootout/README.md): official problems with
  idiomatic and tuned x2c, plus contributed C, Python, Rust, C++, Go, and
  Java references. See the
  [results and charts](examples/shootout/results/README.md).

## Status and compatibility

x2c is experimental and actively developed. APIs and language details can
change. It aims to keep C useful inside a higher-level language, but it does
not accept every C preprocessing pattern unchanged. Read the
[C compatibility notes](docs/src/reference/language.md#preprocessing)
when bringing existing C source into x2c.

The [language reference](docs/src/reference/language.md) documents supported
behavior and limitations. The repository checks runtime behavior, compiler
fixtures, and self-hosted builds; those checks do not imply compatibility
with every platform or C library.

## Reading the implementation

Start with the [source guide](src/README.md). It explains the compiler's flow,
files, and module directories. Each module directory has its own guide to the
entry file and implementation members.

| Directory | What is there |
| --- | --- |
| [src/](src/README.md) | Compiler, driver, compile-time operations, and syntax lowering. |
| [lib/](docs/src/library/overview.md) | Runtime values, collections, memory, IO, concurrency, and Lisp. |
| [commands/](commands/README.md) | External commands such as project creation, packages, and the REPL. |
| [examples/](examples/README.md) | Executable language examples and applications. |
| [packages/](packages/README.md) | Optional adapters for third-party C libraries. |
| [wasm/](wasm/README.md) | Browser compiler, editor, terminal, and UI sources for web builds. |
| [unittest/](unittest/) | Runtime tests, compiler fixtures, and focused probes. |
| [bootstrap/](bootstrap/) | Generated C used to build the first compiler. |
| [builds/](builds/) | Working compiler stages and generated build outputs. |
| [docs/](docs/src/index.md) | The book's source. |
| [site/](site/README.md) | The public website. |
| [agents/](agents/README.md), [plans/](plans/README.md) | Maintainer and coding-agent workflow guidance and design records. You do not need them to use x2c. |

[Compiler architecture](docs/src/internals/architecture.md) explains the
phases. [Building the compiler](docs/src/internals/building.md) explains
self-hosting and the available checks. Edit the `.x` sources; regenerate
bootstrap C through the build targets.

## Short glossary

| Term | Meaning in x2c |
| --- | --- |
| **Module** | A source unit with one responsibility. It can be one file, or an entry file with members listed in a `module { ... }` block. |
| **Member** | An implementation file listed in a module block. It compiles as part of the entry's unit. See the [module visibility rules](docs/src/reference/language.md#module-blocks) for which declarations other files can use. |
| **Translation unit** | The source compiled together into one generated C source file. A module's entry and all its members form one translation unit. |
| **Component** | Here, an independent source unit in [src/components/](src/components/README.md) that implements a language feature, such as matching or exceptions. This is a repository term, not a language keyword. |
| **Package** | A named directory with an entry source file and the sources it includes. Packages expose public names under a package prefix. The adapters in [packages/](packages/README.md) wrap third-party C libraries. |
| **Include** | `#include "foo/foo.x"` makes a source unit's public declarations and compile-time definitions available. C headers use ordinary `#include` directives. |
| **Import** | `import "geo";` finds a package through configured package directories and binds an alias, so callers can write `geo.Vec`. `as` changes the alias; `with` exposes selected names directly. |
| **Runtime** | The library code used by compiled programs: collections, Strings, memory management, IO, and other facilities in `lib/`. |
| **Prelude** | Definitions made available automatically when compiling a source unit, including the standard runtime and shipped syntax rules. |
| **Bootstrap** | The checked-in generated C used to build x2c without an existing x2c compiler. Later builds use x2c to compile its own source. |

See the language reference for
[module blocks](docs/src/reference/language.md#module-blocks) and
[packages and imports](docs/src/reference/language.md#packages-and-import).

## License and project policy

x2c is written by [Gary William Flake](https://flake.org/). It is available
under the [Apache License 2.0](LICENSE). Forks, bug reports, ideas, and pull
requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Development
follows the author's priorities, without a promised response, review, roadmap,
release schedule, or support commitment.

See [THIRD_PARTY.md](THIRD_PARTY.md) for dependency notices,
[SECURITY.md](SECURITY.md) for vulnerability reporting, and
[SUPPORT.md](SUPPORT.md) for support policy. [GOVERNANCE.md](GOVERNANCE.md) and
[TRADEMARKS.md](TRADEMARKS.md) describe project authority and use of the name.
The project website is [x2c-lang.dev](https://x2c-lang.dev/).
