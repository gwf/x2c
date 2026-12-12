# X2C Debugging Guide

Practical techniques for diagnosing compiler issues, understanding AST shape,
and validating runtime behaviour. The AST fragments below are illustrative.

---

## 1. Core Concepts

### 1.1 Var, Symbol, List Basics

`car()` returns a `Var`, which supports direct comparison with a `Symbol`.
For example, `src/macros/templates.x` tests `node.car() == <declare>`.

```x2c
#include "list-selectors.x"

int main(void) {
  List node = %(declare 1 2 3);
  return !(node.car() == <declare> && node.cadddr() == 3);
}
```

The prelude provides `car`, `cdr`, `caar`, `cadr`, `cddr`, and `caddr`.
Include [list-selectors.x](../docs/src/library/modules/list-selectors.md) for
the other compound selectors, such as `cadddr` above. There are no `second()`
or `third()` methods.

### 1.2 Symbol Limits

`Symbol.new` selects an encoding from the payload and truncates to that
encoding's limit: 10 characters when every character is in the restricted
5-bit alphabet, otherwise 7 characters in 7-bit encoding. Plan abbreviations
accordingly instead of relying on runtime errors.

### 1.3 Pointer Access

Use `.` for both struct and pointer member access wherever x2c parsed the
struct, including a C header it reads. C pointer member access with `->` is
also accepted, and it is required for a layout x2c never sees, such as a
system header or a third-party header reached through an include x2c does not
resolve: there `.` is emitted verbatim and the C compiler rejects it. It is
also required inside a `#define` body. The dot covers method calls, so avoid
naming struct fields the same as
type methods to prevent ambiguity; a function-pointer field whose name is also
a method must be called through `->`. `.` walks one pointer level, so a
pointer to a pointer typedef keeps `(*p).field`, and a method receiver that is
a pointer to the declared parameter is rejected with that spelling as the fix.

---

## 2. CLI Diagnostics

`src/cli/parsing.x` owns the option table. These `translate` inspection switches
print their selected result and stop:

- `--dump-tokens` / `--dump-cpp-tokens` — inspect lexer output
- `--dump-ast` / `--dump-transforms` — observe expanded and transformed ASTs
- `--dump-cache` — inspect the compiler cache after parsing
- `--dump-code` — print the unformatted C token stream
- `--dump-symbols` / `--dump-cpp-symbols` — inspect compiler symbol tables
- `--dump-cpp` / `--dump-cpp-text` — show preprocessor output

`--debug` enables compiler debug logging to standard error; `--no-cpp` skips
symbol collection and preprocessing. Neither option stops translation.
For native source debugging, use `-g --source-map -O0` with `build` or `run`.
Add `--save-temps` to retain and reuse generated files in `.x2c-build`, or
select a retained directory with `--build-dir <dir>`.
See [compiler options](../docs/src/reference/cli.md) for the full list and
[Logger and diagnostics](logger-and-diagnostics-guide.md) for logging behavior.

Compare the transformed AST with emitted C in a dedicated output directory:

```sh
mkdir -p /tmp/x2c-debug
./builds/0/x2c translate --dump-transforms /tmp/test.x \
  > /tmp/x2c-debug/test.transforms
./builds/0/x2c translate --out-dir /tmp/x2c-debug /tmp/test.x
```

`test.transforms` contains the transformed AST. Ordinary translation writes
formatted generated C to `/tmp/x2c-debug/test.c` and its header to `test.h`.

Compiler diagnostics report one-based lines and columns and underline the
offending token's first-line width. The CLI records twenty ordinary errors by
default, followed by its limit notice. The exact location fields and generic
Diagnostics API are documented in `agents/logger-and-diagnostics-guide.md`.

For a preprocessing failure, read the host `cc` stderr first, then the x2c
driver diagnostic. The driver entry records the preprocess status and points
at the first source directive. Because x2c invokes `cc` without a shell, a
source or `-I` path containing spaces or metacharacters should be investigated
as an ordinary filesystem/include problem, not escaped as command text.

---

## 3. Working with ASTs

1. Dump the AST for a minimal reproducer:
   ```bash
   echo 'static int x = 42;' > /tmp/test.x
   ./builds/0/x2c translate --dump-ast /tmp/test.x
   ```
2. Use source `match` to name a static AST shape instead of walking it with
   `car`/`cdr` or constructing a binding List only to search it with `assoc`:

   ```x2c
   match (decl)
     case %(declare ?type
            (bindings (op = (bind ?name ?mods) ?init) *rest)): {
       // Inspect type, name, mods, init, and rest here.
     }
   ```

   [Replacing manual AST walks with `match`](replacing-manual-ast-walks-with-match.md)
   explains how structural captures, semantic probes, traversal, and output
   templates compose in compiler code.
3. After lowering edits, use the paired commands above to inspect the rewrite
   and emitted C. The match/loop-control fixture checks exact transformed
   output as well as emission and native behavior.

---

## 4. Common Pitfalls

- "expected atomic expression": test for a declaration and call
  `Compiler.parse_simple_declaration` at that parser boundary.
- Missing field lookup: inspect pointer/aggregate classification in
  `src/type.x` and field resolution in `Sym.lookup_field` in
  `src/symtab/symtab.x`.
- Iterator returning nothing: inspect the adapter in `lib/dispatch.x` and the
  protocol in `lib/iter.x`.
- Literal emitted twice: inspect `src/cache.x` and the lowering that emits the
  `cache` node.
- Directive missing from generated C: compare `--dump-ast` and `--dump-code`.
  Directives at top level and inside compound statements should remain AST
  nodes in source order; `--dump-cpp-text` is only the discovery stream.

---

## 4a. Probing a failure inside the compiler itself

Read the failing command in the build log. Stage 0 normally translates
with `bin/x2c`. Check its link target because `make build-install` can
select a development build.

`make build-safe` compiles the checked-in C from `bootstrap/lib/` and
`bootstrap/src/` into the bootstrap compiler. That binary then translates
the current `lib/` and `src/` to build `builds/0/x2c`. A probe added to
either set of x2c sources reaches stage 0. Recompiling the same bootstrap
C cannot put that probe into the bootstrap binary. `make bootstrap-refresh`
copies generated C and headers into `bootstrap/` and is unnecessary here.

If the failing change prevents a stage-0 build, use a separate checkout of
the last buildable revision. Add the probe there and run that compiler
against the failing input in the original tree. Avoid stashing shared work.

For example, add a distinctive `fprintf(stderr, ...)` at the start of
`main` in `src/main.x` or `Scope.initialize` in `lib/scope/runtime.x`.
From the probe checkout, build and compare the two translators on a
known input before reproducing the failure.

```sh
mkdir -p debug && make build-safe >debug/bootstrap.log 2>&1
out=$(mktemp -d /tmp/x2c-probe.XXXXXXXX) || exit 1
bin/x2c translate --out-dir "$out" lib/var/var.x
builds/0/x2c translate --out-dir "$out" lib/var/var.x
```

Only the second translation should print the probe. Preserve the failing
command's working directory, options, and inputs when substituting the
absolute path of the instrumented translator.

---

## 5. Progressive Testing Pattern

1. Start from the simplest expression or statement in `/tmp/test.x`.
2. Create `/tmp/x2c-debug`, translate with
   `translate --out-dir /tmp/x2c-debug`, and inspect the
   generated file matching the input basename.
3. Add one feature at a time (operators, decorators, foreach) until failure.
4. Redirect complete stdout and stderr from failing invocations into `debug/`
   (`debug/dump-ast.log`, `debug/build-x2c.log`).
5. Follow the [root verification and delivery instructions](../AGENTS.md#verify-and-deliver)
   for the completed change.

---

## 6. Helpful References

- Language semantics: `docs/src/reference/language.md`
- Runtime APIs: `docs/src/library/overview.md`
- Module inventory: `agents/x2c-module-catalog.md`
- Logger and diagnostic contracts: `agents/logger-and-diagnostics-guide.md`

Keep this guide aligned with actual debugging surfaces. Update the CLI flag
list and troubleshooting notes whenever the compiler changes them.
