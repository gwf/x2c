# Language Reference

This chapter specifies x2c's syntax, behavior, and current limitations.

For help choosing a construct, see [idioms](../guide/idioms.md). For the
runtime API, see the [standard library overview](../library/overview.md). The
[compiler options](cli.md) include flags to dump the results of each phase.

If you need a compiler, start with [Install a Native
Compiler](../guide/installation.md). To learn how x2c builds itself in
stages, see [building the compiler](../internals/building.md).

The [syntax specifications](syntax/index.md) catalog the source rules and
provide an extracted EBNF grammar and lexical transition specification.

How this reference is organized:

- [Source files and visibility](#source-files-and-visibility): `static` and
  public declarations, `struct` publication, contextual keywords such as
  `in`, `match`, and `expand`, `module` blocks, `#!` script units, and
  indentation syntax.
- [Packages and `import`](#packages-and-import): package `import` and name
  prefixes.
- [C foundation](#c-foundation): member access, methods and `Self`, `=>`
  function bodies, statement expressions, rest and reference parameters,
  `delegate` fields, `threaded` storage, initializers, `typeof`, `_Generic`,
  and List destructuring.
- [Protocols](#protocols): `protocol` declarations and adoptions,
  `associated` types, operators, and direct updates such as `+=`.
- [Compile-time macros](#compile-time-macros): `macro` definitions, holes,
  result kinds, decorators, `keyword` aliases, `expand`, `Macro` values,
  quotations (`$!`), hygiene and `using`, `meta` functions, macro-visible
  syntax, named types, checked foreign aliases, and typed callback adapters.
- [Classes, regions, and managed
  declarations](#classes-regions-and-managed-declarations): `class`, region
  `auto`, declaration and initializer `auto`, `$auto`, and
  `TYPE.initialize` and `TYPE.shutdown`.
- [Values and literals](#values-and-literals): Array and Map literals,
  evaluated Lists and Maps (`$(...)`, `${...}`), percent literals,
  interpolation, string escapes, static initialization, `Symbol`, `Atom`,
  `Var`, `in`, `is`, and dynamic operators.
- [Indexing and slicing](#indexing-and-slicing): bracket access and slices.
- [Lambdas](#lambdas): `%!` lambdas, captures, and `Func`.
- [Statements](#statements): `switch` on a String, `$lock`, `with`, `alias`,
  `foreach`, omitted iterator destinations, `match`, `~=`, `try`, `catch`,
  `finally`, `raise`, shared causes, and `defer`.
- [Types and conversions](#types-and-conversions): typedefs, converters, and
  qualifier rules.
- [Preprocessing](#preprocessing): `--cpp` macro expansion, host
  preprocessing, directives, `extern "C"`, and native declaration macros.
- [Runtime Lisp](#runtime-lisp): embedded Lisp sessions.
- [Diagnostics](#diagnostics): error limits, recovery, and warnings.

## Source files and visibility

An `.x` file combines declarations and definitions. Translation produces a
header and a C source file.

A source file whose first line begins with `#!` is a
[script unit](#script-units); every other file is an ordinary unit.

Declarations are public unless marked `static`. A public function contributes
its prototype to the generated header, or its whole body when inline. A public
object has one definition in the generated C and an `extern` declaration in
the header. An object of an anonymous `struct`, `union`, or `enum` type has no
repeatable declaration to publish.

A public `inline` function cannot refer to a `static` function or object in
its own unit. In a unit that includes the header, the same name could refer
to a different definition or have no definition at all. The compiler reports
the error at the statement that uses the name. This restriction does not
apply to a `static inline` function.

When the compiler generates a helper for a public inline body, it gives the
helper external linkage so other units can link to it. One example is the
helper for a `switch` on a `String`.

The compiler names private file-scope declarations `__0`, `__1`, and so on.
Inside functions it uses `_0`, `_1`, and so on. Support shared across
translations uses a stable number. Both numeric forms are reserved in x2c
source. The earlier spellings `_x2c_gensym_*`, `_init_guard_`, and
`_file_init_` also remain reserved.
Source declarations may use `_x2c_*` outside that subspace. The repository
uses those names for shared implementation functions, but the prefix does
not change linkage or enforce private access. `static` controls visibility.

Standalone types are public by default. `static typedef`, `static struct`,
`static union`, `static enum`, and `static class` declare private types. A type
needed by a public declaration becomes public automatically. Its complete
definition and field types are published when the interface requires that
layout, such as for a value type or field access in a public inline body.
A public forward pointer type can keep a static aggregate body private.
A static type used only by static functions remains private.
The `static` marker on a type controls publication and emits no C storage.
`module` in place of `static` declares the same private types; see
[module blocks](#module-blocks).

A public `struct tag { ... } name;` publishes the tag body and
`extern struct tag name;` in the header and defines `name` in the source.
A public prototype that uses `struct tag` is preceded in the header by
`struct tag;` when the header has not declared the tag.

An ordinary `#include "module.x"` makes that module's public declarations,
macro definitions, keyword aliases, and meta functions available. The same
rule applies through transitive includes. Compile-time definitions become
available at the include's source position. Static definitions belong to
the declaring source file. A C header is not an x2c unit, so its
`static inline` functions still belong to every C translation unit that
includes it.

Every translated header starts with `#pragma once` and also carries a
conventional include guard, so ordinary `.x` programs need neither directive.
The generated source preserves native includes at their source positions.
A late native include enters the header when a later public declaration needs
its types.

The advanced `--cpp-symbols` and `--live-symbols` modes run the host
preprocessor over raw `.x` include graphs. A module used with those modes needs
a source-level `#pragma once` only when its own `.x` includes form a cycle.
Ordinary translation resolves includes itself and terminates cycles without
it. These modes and `--dump-cpp` reject module units and indented units,
because the host preprocessor reads them as C. `--cpp-symbols` and
`--live-symbols` also reject script units, because the `#!` line is not C.
They do not read a file-scope `expand` applied to an inline `macro`, in the
unit or a file it includes. The host preprocessor also expands the macros of
system headers, so a use of `I` from `<complex.h>` becomes an imaginary
literal, which x2c does not read.

Every ordinary `.x` translation unit implicitly loads the `x2c.x` standard
runtime prelude. The compiler also emits `#include "x2c.h"` in its generated
header. An explicit `#include "x2c.x"` is also accepted; it does not change
the semantic environment or generated runtime dependency.

Optional modules shipped with x2c are outside that prelude. They require an
explicit source include, such as `#include "typed-array.x"`. Third-party code
uses the package `import` described below.

### Contextual keywords

C keywords are reserved. C's `thread_local` and `_Thread_local` remain
storage specifiers.

x2c reserves `defer` in expressions. You can declare an object or function
named `defer`, but the compiler rejects attempts to read the object or call
the function. At the start of a statement, `defer(f());` schedules cleanup.
You can still use a field named `defer`.

The words `associated`, `catch`, `delegate`, `finally`, `import`, `protocol`,
`raise`, `threaded`, and `try` are contextual. Outside their keyword forms,
you can use them as names for objects, functions, parameters, fields,
typedefs, and labels.

Each construct recognizes its word at its grammar position. Where an ordinary
expression or declaration can continue the same prefix, a visible ordinary
binding wins. Visibility follows normal x2c lookup, including collected
function declarations and local shadowing. A field or struct tag with the
same spelling does not shadow an ordinary name. Ordinary parsing does not
retry the keyword interpretation if the call or declaration has a type error.

For example, `try(args);` calls a visible function named `try`, while
`try { work(); } finally { finish(); }` retains its exception meaning.
Likewise, `with(args);` is an ordinary call, and `with (...) { ... }` is a
[temporary assignment](#temporary-assignments-with-with). A typedef named
`threaded` begins an ordinary declaration where that form overlaps storage
syntax. Existing local macros and keyword aliases keep their invocation
precedence.

There is a lexical exception. The scanner recognizes percent and angle
literals before name lookup. After the nine words above, an adjacent `%(`,
`%{`, `%!`, or a `<...>` spelling retains its existing literal interpretation.
A binding does not change the tokens inside that literal or enable C macro
expansion there. Parenthesize an ordinary name to select operator syntax:

```x2c
int modulo_sum(int raise, int a, int b) {
  return (raise) %(a+b);
}
```

Here `%` is modulo and `a+b` is an addition. `raise % (a+b)` also works because
`%` is separated from `(`. For a comparison that could resemble an angle
literal, write `(raise) < a`. Without that boundary, `raise %(a+b);` at statement
start keeps the raise-payload interpretation even if `raise` is an ordinary
binding.

`expand` is a predefined keyword alias with the same lexical treatment for
following literals. It follows keyword-alias invocation precedence rather
than the ordinary-binding preference of the nine contextual words above.
Therefore `expand` is reserved in expressions: an object or function named
`expand` can be declared, but a read or call of it starts the alias. A field
named `expand` remains usable.

`in` and `match` are keywords only where their x2c forms can occur: `in`
between two operands, and `match` as `match (...)` followed by `case` or
`{`. Elsewhere both are identifiers.

### Module blocks

A module block splits one large source file across a directory without
splitting the translation unit. The entry file lists its member files, and
the compiler reads each member's text in place of the block. The result
translates as one unit with two private storage classes: `static` is visible
in the file that declares it, and `module` is visible in every file of the
unit.

The entry `calculations/calculations.x` lists members beside it:

<!-- ignore: These two source files must be saved at the displayed paths. -->
```x2c,ignore
/* calculations/calculations.x */
#include <stdio.h>

module {
  "implementation.x",
}

int main(void) {
  printf("%d\n", helper(40) + counter);
  return 0;
}
```

```x2c
/* calculations/implementation.x */
module int counter = 2;
module int helper(int value) { return value + counter; }
```

A file may contain one module block at file scope. Begin the block with
`module {`, list the paths as comma-separated strings, and end with `}`. The
trailing comma is optional. Do not put a semicolon after the block.

Each path is relative to the file that contains the block. Members may be
siblings, descendants, or files elsewhere. The directory need not have the
same name as the entry file. The driver reports an error at the block if the
block is malformed, if the file has a second block, or if a member is
unreadable or already being spliced.

Before a file-scope declaration, `module` is a storage class, as described
below. Elsewhere it is an ordinary identifier. For example, `struct module {`
declares a tag.

The compiler splices the block into the file before collecting the unit.
Write the block and its paths directly. Even with `--cpp`, the compiler does
not expand C macros to find module members.

The directive scan can skip an impossible branch such as `#if 0`. It counts
blocks in all other branches. For example, a block under `#ifdef __APPLE__`
and another under `#else` count as two blocks. The compiler emits the spliced
text, including each member's own directives, as one C unit in splice order.

The entry's syntax mode applies to all spliced text. In a `.xp` entry every
member is read with indentation layout, and in a `.x` entry with braces, so
a member must use its entry's syntax.

A member's text stands where the block stood, in the listed order. All members
share the entry's translation unit. Function declarations are collected across
that complete unit, so a function can call a later-defined function without an
explicit prototype. Other declarations retain their ordinary placement rules.
A member may hold its own block, whose paths are relative to that member;
their text is spliced in turn, and the namespace stays flat.

The `module` storage class declares a file-scope name for every file of the
module unit. It is written where `static` would be, before an object,
function, `typedef`, or `class` declaration:

```x2c
/* calculations/state.x */
module typedef struct Tally { int total; } Tally;
module Tally tally;
module void add(int value) { tally.total += value; }
```

A later member and the entry after the block use `Tally`, `tally`, and `add`
by those names. The declaration parses as if `static` were written. The
object and function are `static` in the generated C, the type stays private,
and the unit's header and interface publish none of them. Outside a module
unit `module` means `static`.

Within a module unit, `static` restricts a name to the file that declares it.
This applies to objects, functions, `static typedef`, `static class`, and any
`struct`, `union`, or `enum` tag declared by such a typedef. Two members can
each declare `static int counter` or `static typedef struct Node { ... }
Node`. Each file sees only its own declaration.

The enumerators of a `static typedef enum` also have file scope. If you
declare an enum without a typedef, its enumerators remain visible throughout
the unit, even under `static`.

As in C, a later declaration without `static` refers to the file's static
name. Examples include a definition after a `static` prototype and a
block-scope `extern` declaration or prototype.

The compiler derives a prefix for static names from the file's path relative
to the entry's directory. It drops the extension, replaces each character
that cannot continue a C identifier with `_`, and drops trailing `_`
characters. Thus `a.x` and `a-.x` yield the same prefix. If the normalized
path begins with a digit, the compiler prepends `x` before measuring the
length.

The prefix consists of `f`, the length, `_`, the normalized path, and `___`.
For the entry `parser/parser.x`, the compiler emits a static `advance` in
`parser/statements/loops.x` as `f16_statements_loops___advance`. In the entry
itself, the same name becomes `f6_parser___advance`. A package prefix ends in
`__`, which distinguishes the package's public names from the entry's static
names. Always use the source name in x2c code. The generated names are
compiler details, and `--dump-definitions` shows the source name.

A static type adopted as a class keeps its short name as its Var tag and
descriptor name. Two files in one unit therefore cannot adopt classes under
the same short name. Compile-time declarations, including `static macro`,
`static protocol`, and `meta` functions, still apply throughout the unit.
Macro free names follow [hygiene](#hygiene-and-generated-names).

If two files yield the same prefix, the driver reports an error at the block.
This happens with `a_b.x` and `a/b.x` or with a member named like its entry.

Within one C namespace, a `static` object, function, typedef, or tag cannot
share a name with a `module` declaration. The module name must mean the same
thing in every file. Whichever declaration comes second causes a parse error.
The parser also reports an error at the second adoption if two files adopt a
class under the same short name.

A file-scope typedef named `module` keeps that word an identifier.

A quoted include of a file beside the member includes that file, in
collection and in the generated C. Any other include resolves as it
would at the block's position in the entry.

When building a module unit, list only its entry as a build input. The entry's
generated C and header include the members' code and declarations. The entry's
depfile and interface
depend on each member's content, so editing a member translates the entry
again and changes what an including unit collects. Translated on its own, a
member is an ordinary file.

Diagnostics, `--source-map` line directives, dump locations, and editor
positions report the member's file and line. A unit that includes the entry
collects the public declarations of every member. A unit that includes a
member directly collects only that member, as it would any file.

### Script units

A script unit is a source file whose first line begins with `#!`, usually
`#!/usr/bin/env -S x2c script` so that [`x2c script`](cli.md#run-a-script)
runs it. The compiler reads that first line as `#include "scripting.x"`,
which brings in `args.x`, `diff.x`, `digest.x`, `path.x`, `process.x`, and
`regex.x`. Every other line keeps its line number.

A script unit takes one of two forms, chosen by whether it defines a
function named `main` at file scope:

- **With `main`**, it is an ordinary program. Its declarations, including
  initialized ones such as `int count = 0;`, stay at file scope and `main`
  runs. Adding a shebang line turns a program into a script.
- **Without `main`**, its top-level statements run in order as the program.

If a script defines `main`, it cannot also contain a top-level statement.
This includes expressions, control flow, `with` statements, and statement
macros.

In the second form these top-level forms stay at file scope:

- preprocessor lines, `import`, and protocol declarations and adoptions;
- `macro` and `keyword` definitions, and invocations of macros and keyword
  aliases whose result is file-scope syntax, including decorators of functions
  and types;
- `typedef`, `static`, `module`, `extern`, and `meta` declarations and static
  assertions;
- [`alias`](#expression-aliases-with-alias) declarations in either form;
- type definitions such as `struct Point { int x; };` and classes;
- function definitions, including expression-bodied ones, and prototypes,
  meaning declarations that end with a parameter list.

The compiler treats every other top-level form as a statement. This includes
declarations with or without an initializer, such as `int total = 0;` and
`Point p;`. In source order, these statements form the body of a function.
The generated `main` calls it with `argc`, `argv`, and `args`. The last
argument is a `List` of the argument `String`s after `argv[0]`.

Statements can call functions defined anywhere in the script. Those functions
can call one another, but they cannot refer to variables local to the script
body. Lambdas can capture those locals as usual. Use `static` for a variable
that functions share.

A script exits with status 0 when it reaches the end of its statements. An
explicit `return` sets the exit status. For an uncaught `<cmd-fail>`, the script
prints the command and its status on standard error and exits with that status.
For any other uncaught `Error`, it prints the cause and details on standard
error and exits with status 1.

```x2c
#!/usr/bin/env -S x2c script
static String greeting(String name) => %"hello, $name";

String name = args ? args.car().string() : "world";
printf("%s\n", greeting(name));
if (!args) return 1;
```

### Indentation syntax

A file can group statements by indentation and end them at line breaks
instead of writing braces and semicolons. The file is in the indentation
syntax when its name ends in `.xp`, or `#pragma indent` appears before its
first line of code. Only comments,
blank lines, and other directives may come before the pragma, and it does
not reach the generated C. A `.xp` unit is otherwise an ordinary unit:
`#include "shapes.xp"` includes its generated `shapes.h`, and builds,
packages, and `x2c script` accept `.xp` wherever they accept `.x`.

The indented form is a spelling of the brace form. The tokenizer inserts
the braces, semicolons, and condition parentheses, and every later stage
reads the same tokens as it would for the brace form:

```x2c
#pragma indent

int sum_positive(int *xs, int n):
  int total = 0
  for (int i = 0; i < n; i++):
    if xs[i] < 0: continue
    total += xs[i]
  return total

int main(void):
  int xs[] = {3, -1, 4}
  printf("%d\n", sum_positive(xs, 3))
  return 0
```

```text
7
```

- **Lines.** A logical line ends at a line break outside brackets. A
  deeper line continues the previous one unless that line ends in a `:`
  that opens a block, and a line that starts with `.` continues a method
  chain. The `:` of a `?:` expression never opens a block.
- **Blocks.** A line that ends in `:` before a deeper line opens a block,
  and each return to an outer indentation closes one. `if`, `else if`,
  `while`, `foreach`, `switch`, and `match` take their condition with or
  without parentheses, and `for` keeps the parentheses around its three
  clauses. The condition belongs to the last of these keywords on the
  line, so an unbraced `foreach (...)` can continue into an `if x:` block.
  A `case`, `default`, or `catch` label keeps its colon and opens a block
  of its own. A `struct`, `union`, or `enum` body closes with `};`, unless its
  header starts with `typedef`, and enumerators keep their commas.
- **One-line bodies.** `if cond: statement` puts the body after the first
  colon outside brackets that does not belong to a `?:`.
- **Statements.** Every other line ends with an implied `;`. Directives, enum
  bodies, and a statement that is only a macro hole, alone or after a control
  header, take none.
- **Bare blocks.** `do:` whose block is not followed by a `while` line at
  the same indentation is a bare `{ ... }` scope. With that trailer it is a
  `do`-`while` loop.
- **Decorators.** A [decorator](#decorators) invocation is written with a
  leading `@`, as in `@$time("load")`, on the line before the statement it
  wraps. Without the `@`, the line would end with `;` as a statement macro
  call does.
- **Explicit forms.** Braces and semicolons written explicitly keep their
  meaning. A line that ends at the closing brace of a block, such as a
  function, macro, or control body, takes no `;`. Braces that make values,
  such as initializers and Map literals, never open blocks.

The tokenizer rewrites each indented form into these brace-form tokens.
A block is the deeper lines that follow its header, and it closes where the
indentation returns:

| Indented form | Brace form the parser reads |
| --- | --- |
| `int f(int x):` and a block | `int f(int x) {` ... `}` |
| `if x:` and a block | `if (x) {` ... `}` |
| `if (x):` and a block | `if (x) {` ... `}` |
| `else if x:` and a block | `else if (x) {` ... `}` |
| `else:` and a block | `else {` ... `}` |
| `while x:`, `switch x:`, `match x:` | `while (x) {`, `switch (x) {`, `match (x) {` |
| `foreach T v in c:` and a block | `foreach (T v in c) {` ... `}` |
| `for (a; b; c):` and a block | `for (a; b; c) {` ... `}` |
| `with (p = v):` and a block | `with (p = v) {` ... `}` |
| `alias e as n:` and a block | `alias e as n {` ... `}` |
| `alias n to e:` and a block | `alias n to e {` ... `}` |
| `if x: s` | `if (x) s;` |
| `else: s` | `else s;` |
| `case X:`, `default:`, `catch P:` and a block | `case X: {` ... `}` |
| `struct S:` and a block | `struct S {` ... `};` |
| `typedef struct S:`, a block, then `S` | `typedef struct S {` ... `} S;` |
| `enum E:` and enumerators | `enum E {` enumerators ... `};`, commas as written |
| `do:` and a block | `{` ... `}` |
| `do:`, a block, then `while (c)` | `do {` ... `} while (c);` |
| `@$m(args)` | `$m(args)`, with no `;` |
| any other statement line | the line followed by `;` |
| `#pragma indent` | nothing |

Inserted tokens have no width and take the position of the token beside
them, so diagnostics and source spans report lines of the indented file. At
the start of a statement line, `%` and `<` begin a literal, as in
`%(ls).job().run()` or `<done>`, even when the line before ends in an
operand; on a deeper continuation line they keep their operator meaning.

Indentation uses spaces. A tab in indentation, or a return to an
indentation that matches no open block, is an `inconsistent indentation`
error at that line.

## Packages and `import`

A package is a directory whose name is a valid C identifier. Its entry unit is
`<dir>/src/<name>.x`, or `<dir>/<name>.x` for a single-file package. The
package is everything that entry unit includes. Nonstatic declarations and
compile-time definitions are public. There is no manifest or export list.
`--package-dir <root>` registers a directory of packages; a target in
`x2c.toml` may set `package-dirs` instead.

An `import` declaration gives a package, binds a local alias, and may list
individual members:

```text
import "<package>" [as <alias>] [with <Name> [as <Local>] {, ...}] ;
```

<!-- ignore: an import needs a registered --package-dir root. -->
```x2c,ignore
import "geo";                 // alias: geo
import "geo" as g;            // alias: g
import "geo" with Vec, span;  // plus bare Vec and span
import "geo" with Vec as V;   // plus bare V
import "geo" as g with Vec;   // both spellings
```

The alias changes how names are written in x2c. `g.Vec`, `g.Vec.new(2.0, 3.0)`,
and `g.span(p)` all compile to the package's C names, which carry the package
prefix: `geo__Vec`, `geo__Vec_new`, `geo__span`. Two packages may therefore
publish the same type or function name in one program. An existing local or
file-scope binding takes precedence over an alias of the same name.

An `import ... with` name changes only the source spelling. The C symbol keeps
its package prefix. `Vec v = Vec.new(2.0, 3.0)` emits `geo__Vec` and
`geo__Vec_new`. Any public name the package exports may be listed, including
free functions. The alias is registered either way, and the clause only adds
shortcuts. A name the package does not export is an error at that name, and a
local spelling that another binding or a declaration already uses is reported
as `package name 'V' is already bound` or `package name 'V' collides with a
declared name`. A declaration shadows a `with` name as it shadows an alias.

Names derived from a package type carry the prefix as well. A `Var(T)`
participant's converters are `geo__Vec_var` and `geo__Var_vec`, and its
default `Var` tag is the compact `Symbol` for the lowercase prefixed name.
`$var.tag(Vec)` yields that tag. A package's own sources write all of these
bare and let the compiler add the prefix. Only a `Symbol`
literal, a global interned identity, is written out in full.

A package can publish a method on a type defined elsewhere, as in `Var.json`,
or on a type defined in a header the package supplies. Imported methods
participate in [dot-call lookup](#dot-call-lookup). The compiler searches the
same imported names for receiverless calls such as `Type.member(...)` and for
protocol operators. If a package adopts one of its protocols for a foreign
type, consumers can use that operator on the type.

A call can use a single imported match. If several packages match, the
compiler lists them in an error at the call. Unused imports do not conflict.
To select a package explicitly, qualify the function call with its alias, as
in `json.Var_json(value)`.

A package's own sources are `<dir>/src/**` and the single-file
`<dir>/<name>.x`. Other files in the package directory, including its tests
and examples, are ordinary consumers that reach it through `import`.

An import exposes:

- nonstatic functions, objects, standalone types, and types needed by public
  declarations;
- public macro definitions, keyword aliases, and meta functions;
- public protocol declarations and adoptions; and
- the public declarations of the files the package entry includes.

Compile-time definitions arrive in the order an include of the entry source
would deliver them. Static declarations remain in their source files. Macro
names retain their declared spellings. One program uses one version of a
package.

A public bodyless `meta` prototype crosses the import like any function
declaration. When the package has built its native module,
`<dir>/builds/<name>.module`, the import loads it, so compile-time code in
the consumer can call the function. Modules named by `--native-module` or
`native-modules` are consulted first. A module built by another compiler is
an error at the import; see
[packages with compile-time parts](../guide/packages.md#packages-with-compile-time-parts).

Names from a C header remain unprefixed, as if the consumer included that
header directly. A package prefixes only the names it declares.

An unprefixed public declaration from an x2c file outside the package directory
would enter the consumer's namespace unchanged. The compiler rejects it as
`package 'geo' exposes unprefixed top-level declaration '...'`. Including
the foreign file directly in the consumer avoids that package-prefix conflict.
A runtime module, like a C header, crosses unprefixed. A consumer that
declares a name in an imported package's `geo__` space is reported as `'geo__x'
is reserved for imported package 'geo'`.

## C foundation

x2c keeps C declarations, expressions, operators, functions, structs, unions,
enums, pointers, arrays, and control flow. It adds language forms around that
foundation and keeps C's object model.

Use `#include` to include source and headers. Use x2c macros and language
features for new x2c code. C macro expansion is an optional compatibility
bridge for existing C, enabled with `--cpp`; it is off by default. A macro
left to the C compiler stays text, which does not follow renamed or
file-private bindings. See [Preprocessing](#preprocessing).

When x2c has parsed a struct definition, you can use `.` on either a value or
a pointer. The definition can come from x2c source or a C header that x2c
reads. A member of an anonymous union or struct belongs to its enclosing
aggregate. You can access it through a pointer with `.` like any other
member. The operator follows one pointer level, so for a pointer to a pointer
typedef, write `(*pointer).field`.

You can still use `->` for pointers. Two cases require it. Use `->` for a
pointer to a struct whose layout x2c has not read, as can happen with a
system header or an unresolved third-party header. Also use it in the body of
a macro that x2c leaves to the C compiler.

### Methods and `Self`

x2c also recognizes method-style calls such as `list.len()`. The namespaced
function is selected from the static receiver type. When that function
declares its first parameter `T *` and the receiver is an addressable `T`, the
receiver's address is passed, so `rec.bump(4)` reaches
`void Rec.bump(Rec *rec, int by)` without an explicit `&`. A receiver that is
a pointer to the declared parameter is one level too far and is a type error;
write `(*pointer).method()`. Normal pointer conversion rules still apply,
including preservation of `const` and other qualifiers. A qualifier on the
receiver itself does not change which methods and operators the type has, so a
`const String` has the same `len()` and `+` as a `String`. Method syntax does
not make every value dynamically dispatchable; only registered callbacks
define custom behavior.

A receiver spelled `struct T` or `union T` uses the methods of the typedef
that names the same aggregate. A same-named typedef takes precedence;
otherwise the aggregate must have one direct typedef. An unrelated variable
with the tag's spelling does not supply a method owner. Generic functions
named `struct_method` or `union_method` do not participate in method lookup.
Another module may define methods for the type; this rule selects the
receiver's type and does not restrict who can define its methods. Type
inspection and member completion follow the same lookup.

A method may use `Self` in its result and parameter types to keep the
receiver's static typedef:

```x2c
Self List.cdr(Self values);
Self List.append(Self left, Self right);
List List.map(List values, Func fn);
```

For a `ListInt` receiver, dotted lookup treats the first two signatures as
`ListInt -> ListInt` and requires a `ListInt` second argument to `append`.
Ordinary conversion still applies, so a plain `List` reaches the validating
`List`-to-`ListInt` converter. `map` remains `List -> List`; x2c never infers
covariance for an unmarked method.

`Self` is contextual syntax, valid only in a dotted method declaration or
definition with a concrete owner and a compatible first parameter. It may be
qualified or nested under pointers. Every occurrence is bound to the original
static receiver typedef, even when lookup crosses several typedefs. A direct
call to `List_cdr` retains the concrete `List -> List` signature, and generated
C keeps that ABI. Prototypes and definitions must agree on both their concrete
types and the positions marked `Self`.

### Expression-bodied functions

A function that returns one expression may use `=>`:

```x2c
~typedef struct Pair { int left, right; } Pair;
static int twice(int value) => value * 2;

String Pair.describe(Pair pair) =>
  %"$(pair.left), $(pair.right)";
```

This is shorthand for a compound body containing one `return` statement. The
expression uses the function's parameter and body scopes and follows the same
conversion, cleanup, and lifetime rules as `return expression;`. The semicolon
terminates the body; nested compound literals, collection literals, and lambda
bodies do not terminate it.

A `void` function has no value to return, so its expression body is the
shorthand for a compound body containing one expression statement:

```x2c
~typedef struct Counter { int value; } Counter;
static void Counter.step(Counter &self) => self.value++;
```

An expression is required; `=>;` is invalid. A `void` expression body follows
the ordinary rules for `return` in a `void` function. Use a compound body when
a function needs declarations, several statements, or a comment inside the
body.

### Statement expressions

x2c accepts GNU statement expressions. Compiling the generated C already
requires a GNU-compatible compiler.

When `(` precedes `{`, the parser looks for a `;` at the top level inside the
braces. A semicolon inside nested parentheses, brackets, or braces does not
count. A top-level semicolon marks a statement expression. Otherwise the
braces still denote a braced initializer or Map literal, as in `({})`,
`({1})`, and `({a: 1})`.

```x2c
int main(void) {
  int area = ({ int width = 6; width * 7; });
  String name = ({ String first = "Ada"; first + " Lovelace"; });
  printf("%d %s\n", area, name);
  return 0;
}
```

```text
42 Ada Lovelace
```

Its value and type are those of its final expression statement; a statement
expression that ends any other way is `void`. Declarations inside it belong
to its block. A template may contain one, and its locals are renamed like any
other template local:

```x2c
macro Expression $plus_one(Expr $value) => ({ int t = $value; t + 1; });
```

In a macro body or quotation, a statement hole stands without a `;` of its
own, so a hole at the top level of the braces also begins a statement
expression unless a comma there makes the braces data. `({ $first $second })`
and `({ $only })` are code; data with one element states its type, as in
`(Point){ $x }`, or omits the parentheses where its destination gives the
type.

A `defer`, or a managed declaration, directly inside a statement expression is
an error: its cleanup region would enclose the final statement, and C would
lose the value. Either may stand in a block nested inside the statement
expression. Leaving a statement expression runs cleanup as described in
[Errors and cleanup](#errors-and-cleanup). A statement expression is an
ordinary `sizeof` operand, so `sizeof({ ...; })` measures its value's type.

### List rest parameters

A final `List @name` parameter receives an ordinary `List`. Write separate
arguments at the call site; the compiler packs the arguments after the fixed
parameters into that List. With no trailing arguments, the List is empty.
There can be one rest parameter, with zero or more fixed parameters before it.

In a named macro body, use `@(expression)` for a runtime splice argument.
A registered `@hole` still splices captured syntax, and `@meta_function()`
still inserts the meta function's result. In a quotation, expression holes
keep their construction-time meaning.

```x2c
static int count_items(String label, List @items) => items.len();

int main(void) {
  List pair = %(2 3), empty = NULL;
  printf("%d %d %d\n", count_items("none"),
         count_items("nested", pair),
         count_items("spliced", 1, @pair, @empty, 4));
  return 0;
}
```

```text
0 1 4
```

An ordinary List argument contributes **one element**, including a value
whose type aliases List, such as `Type`. Explicit `@list` or `@(expression)`
splices the List's elements into the tail, as in `$(...)`. An empty splice
contributes nothing. The
packed tail follows ordinary ordered List construction: each value and splice
is evaluated once in source order. Fixed arguments retain ordinary call
semantics relative to the tail.

`List.new(List @items)` is the named, passable equivalent of `$(...)`. For
example, `List.new(1, @pair, 4)` constructs the same List as `$(1, @pair, 4)`.
`List.new()` and `$()` both return the empty List.

The same packing applies to methods, typed function pointers, and `Func`
calls. A method's receiver remains a fixed argument. A `List @name` signature
is distinct from a signature with an ordinary final `List` parameter; that
ordinary parameter requires the caller to supply its List explicitly.

Generated C receives the fixed parameters followed by one ordinary `List`.
The callee does not scan C varargs or a sentinel. Ordinary List element,
conversion, allocation, and lifetime rules apply; packing does not deep-copy
elements. C `...` retains its C varargs calling convention.

### Map rest parameters

A final `Map @name` parameter receives a fresh `Map` of keyword arguments.
After the fixed parameters, each argument is a `key: value` entry or an
explicit `@map` or `@(expression)` splice of a Map. Entries follow the
[Map literal](#array-and-map-literals) rules: a bare identifier key is an
Atom, and any other key is an expression. With no trailing arguments, the Map
is empty.

```x2c
static String connect(String host, Map @options) {
  int port = options.getdefault(<port>, 80).integer();
  return %"$host:$port";
}

int main(void) {
  Map secure = {port: 443};
  printf("%s %s %s\n", connect("a"), connect("b", port: 8080),
         connect("c", @secure, port: 8443));
  return 0;
}
```

```text
a:80 b:8080 c:8443
```

A splice merges the Map's entries at its position. Entries and splices are
evaluated once each in source order, and a later entry or splice replaces an
earlier key, as in a Map literal. A function has at most one rest parameter,
so a Map rest function rejects a positional argument after its fixed
parameters, and a `key: value` argument requires a Map rest parameter.

Methods, typed function pointers, protocol forwarders, and meta functions
pack the same way. A `Func` call passes each entry as its key followed by its
value, and `Func.apply` pairs those values into the Map; native and Lisp
callers pass `key, value` pairs the same way. A key without a value raises
`<bad-arity>`. Generated C receives the fixed parameters followed by one
ordinary `Map`.

Each call allocates a fresh mutable Map in the `Scope` active at the call,
just as a `{...}` literal in that argument position would. The Map survives
the return and is freed when that Scope ends. The callee can read, change, or
return the Map. Changes to its entries leave the spliced Maps intact,
although the Maps share the values in those entries.

Even a call with no trailing arguments allocates a Map. Repeated calls in a
long-lived Scope accumulate one Map per call until an `auto` block or
`Scope.close` ends the region.

### Reference parameters

A function parameter declared `T &name` aliases an addressable `T` supplied by
the caller. The parameter name is an ordinary `T` lvalue inside the function,
so reading it reads the caller's object and assigning it changes that object:

```x2c
static void swap(int &left, int &right) {
  int temporary = left;
  left = right;
  right = temporary;
}

int main(void) {
  int first = 4, second = 9;
  swap(first, second);
  printf("%d %d\n", first, second);
  return 0;
}
```

The call does not write `&`; x2c takes each argument's address. Passing a
reference parameter to another reference parameter forwards the same object.
The argument must be an addressable lvalue of the referenced type whose
storage remains live for the call; a `struct T` lvalue matches a `T` that
names that struct. A pointer, `NULL` or `0` is a compile error for a required
reference; to pass the object a pointer `p` addresses, write `*p`.

An optional reference parameter is written `T &?name`. It accepts either an
addressable `T` or `NULL` (or `0`). A null optional reference means that no
caller object was supplied; it is distinct from a caller's pointer-typed
object whose value is null. Test the optional reference before reading or
writing its object:

```x2c
static int bump_if_present(int &?value) {
  if (!value) return 0;
  value++;
  return value;
}
```

To test a parameter directly, use the parameter itself, negate it, or compare
it with `NULL` or `0`. You can combine tests with `!`, `&&`, `||`, and
parentheses.

The compiler infers only what the outcome of the condition requires. If `&&`
is true, both operands are true. If `||` is false, both operands are false.
Neither of the other outcomes proves a parameter nonnull because either
operand alone can decide the result.

When a condition proves a parameter nonnull, you can use its value in the
corresponding arm of an `if` or `?:`. The proof also holds after an `if` if
the other arm returns or raises. In `&&` and `||`, a test on the left can
establish that a parameter is nonnull whenever the right operand runs.

```x2c
static int positive(int &?value) => value && value > 0;
static int is_unset_or_zero(int &?value) => !value || value == 0;
static int read_or(int &?value, int fallback) => value ? value : fallback;

static int sum(int &?left, int &?right) {
  if (!left || !right) return 0;
  return left + right;
}
```

In `(ready && !value) || value > 0`, the right operand runs whenever the left
operand is false. That includes `ready` false with `value` null, so reading
`value` there is a compile error.

On a proven path the parameter is an ordinary `T` lvalue: reads, writes, and
reference forwarding use the caller's storage transparently. The proof ends
with the arm, operand, or block that holds it. Outside a proven path the
parameter remains a nullable address and can be tested or forwarded to another
optional reference. Forwarding it to a required reference is a compile error,
as is passing null.

Generated C uses a pointer parameter and explicit address-taking and
dereferencing. Reference parameters add no runtime representation or ownership
behavior. The transparent `&` form is supported only on parameters; reference
locals, globals, and return types are not language features. Declarations in
those positions are compile errors.

### Delegate fields

`delegate` marks a named struct or union field as a fallback for dotted method
calls:

```x2c
typedef struct Reader {
  int value;
} Reader;

typedef struct Document {
  delegate Reader reader;
} *Document;

int Reader.read(Reader reader);
```

If normal lookup finds no applicable `Document.read`, `document.read()` uses
the field's static type and emits the same direct call as
`document.reader.read()`: `Reader_read(document->reader)`. The original
receiver expression occurs once. Pointer and value fields follow the ordinary
rules for `.` or `->`, addressability, qualifiers, conversions, and null
values. Delegation emits the field access and direct call; it adds no wrapper,
temporary, runtime check, symbol, or dispatch table.

The compiler first tries ordinary [dot-call lookup](#dot-call-lookup) and any
member [rewrite rule](../library/modules/rewrite.md) registered for the
receiver's own type. Only if those fail does it search the aggregate's
delegate fields.

The compiler visits marked fields in source order for consistent diagnostics.
Exactly one path must resolve the call. If two or more paths resolve it, the
call is ambiguous regardless of field order. To resolve the ambiguity, define
an explicit method on the outer type.

Delegate fields may chain without a numeric depth limit. Lookup tracks the
aggregate types on the current field path. A cycle is reported only when lookup
needs that path and finds no valid candidate. One valid path is used even if
another contains a cycle; multiple valid paths remain ambiguous.

The terminal field type determines method typing. `Self` parameters and results
mean that field's static type, never the outer aggregate, and a method
returning `Reader` still returns `Reader`. Delegation does not make the outer
type a subtype, adopt a protocol, acquire a conversion or `Var` identity,
expose the field's fields, or forward punctuation, indexing, operators, or
receiverless calls. `Type.resolve_member` is also direct-only. Its method
result cannot represent a projected receiver path.

### Thread-local storage

`threaded` is x2c's spelling of C's thread-local storage class, and gives each
thread its own copy of an object:

```x2c
threaded int depth;
static threaded Scope current;
```

It pairs with `static` or `extern`, in either order, which is the only pairing
C allows. `_Thread_local` and `thread_local` mean the same thing and are
accepted, so C that already writes it either way passes through unchanged; all
three emit `_Thread_local`.

### Pointer type mismatches

Where C reports a pointer type mismatch as a warning, x2c reports an error:
passing a `struct Rec *` to a parameter declared `List`, `String`, `Map`, or
`Array` is `cannot convert Rec * to List`. Typedef spelling is not a
mismatch, so `Ast` and `List` are the same type here. The rule applies only
when both sides point at a named struct, union, or enum or at a builtin scalar;
`void *`, function pointers, arrays, and types from system headers convert as C
defines. A cast still allows the conversion.

### C initializers and static assertions

Array and aggregate initializers accept chained index and field designators.
Positional values continue from the designated subobject using C's ordinary
brace-elision rules:

```x2c
String labels[4] = {[1] = "first", "second"};
int grid[2][3] = {[0][1] = 7, 8, 9};
typedef struct Record { String names[2]; Var last; } Record;
Record record = {.names[1] = "second", "last"};
```

Each supplied value converts to its destination element or field type.
After `.names[1] = "second"` above, the next value initializes `last`,
including its ordinary conversion to `Var`. With
`.names = "first", "second", "last"`, brace elision fills both array
elements before continuing to `last`. A value that the converter of an
aggregate destination accepts converts to that whole aggregate instead of
initializing its first member: with `Size int.size(int)` and a field
`Size width`, `{ .width = 5 }` stores `int_size(5)`. Explicit
braces delimit a nested initializer. Typedefs and compound literals retain
the ordinary destination conversions, including C literals to `String`.
The native compiler checks index constant expressions, array dimensions, and
bounds.

`_Static_assert(condition, "message");` is accepted at file scope, block scope,
and within a struct or union. It emits an ordinary C static assertion and adds
no field, binding, or runtime operation:

```x2c
_Static_assert(sizeof(int) >= 2, "int is at least 16 bits");
```

A file-scope assertion stays in its implementation. An aggregate assertion is
emitted with the aggregate definition. The native compiler rejects a false or
nonconstant assertion. Translation and source analysis alone do not perform
that check.

### Type of an operand

Wherever a type specifier is allowed, you can use C23's `typeof (operand)` or
GNU C's `__typeof__` and `__typeof`. A typical GNU macro body uses this
syntax in `({ __typeof__(a) _a = (a); ... })`.

A type operand names the type itself. For an expression, x2c uses the
expression's type if it can determine it. For example, `typeof(name) copy =
name;` declares `copy` with the type of `name`. If only the C compiler can
determine the type, as with some system header macros, x2c emits
`__typeof__(operand)` and leaves the type unresolved. Use `typeof_unqual` for
the same type without qualifiers.

If the operand contains a macro hole, the compiler determines its type where
the macro expands. Thus `typeof($value) copy = $value;` gives `copy` the
argument's type, so the compiler can resolve `copy.method()`.

### Alignment, atomic, and complex types

C11's alignment specifier, `_Alignas(constant)` or `_Alignas(type)`, is a
declaration specifier. Write it with the storage class, before the type.
`_Atomic(type)` names an atomic type. `_Atomic` before scalar words, a
typedef name, or a tag name, as in `_Atomic long`, names one too. `_Complex`
combines with scalar words in either order, as in `double _Complex`.

```x2c
_Alignas(16) unsigned char buffer[64];
_Atomic(int) hits = 0;
double _Complex root = 1.0;
```

x2c keeps an atomic or complex type as its C spelling. The C compiler
supplies its arithmetic and conversions, and x2c does not convert it to
`Var`. `_Atomic` written after the type, as in `int _Atomic hits`, is a
parse error. A `^` block declarator is also a parse error, because the
generated C cannot spell one. Collection still reads one in a C header.

### Generic selection

`_Generic(controlling, type: value, ..., default: value)` is a C11 generic
selection. x2c resolves the controlling expression and each value, then emits
the selection unchanged. The native compiler chooses the association and
reports constraint errors. The selection has no x2c type, so it works where C
accepts the selected value directly:

```x2c
int size = _Generic(sizeof(int), size_t: 1, default: 2);
```

A selection has no x2c type of its own, so it does not take part in method
calls. Each association converts to a typed destination, such as an
initialized variable, an assignment target, or a parameter. So
`Var kind = _Generic(text, char *: 1, default: 2);` boxes the selected
value. A cast also gives a selection a type.

An association type is a type name of specifiers, qualifiers, and pointers.
Name a function-pointer or array type through a typedef.

### Mixed declaration rows

A semicolon-terminated declaration at file scope, block scope, or inside a
struct or union may restart its declaration specifiers after a comma:

```x2c
int i, float x, char c;
int first, second, const char *name, *alias;
```

Each fresh type starts a declaration with the same scope and source order as if
it were on a separate row. Declarators that share a type keep the C spelling:
`first` and `second` are `int`, while `name` and `alias` are `const char *` in
the second example.

Valid C declarators retain their meaning. In particular, if `T` is a typedef,
`int i, T;` still declares an `int` named `T` and hides the typedef. A spelling
such as `int i, T value;` restarts at `T`, because the second identifier cannot
continue the `int` declarator. Function parameter lists already give each
parameter its own type; mixed rows do not extend `for` initializers, `foreach`
binders, or macro `Decl` arguments.

### Flat List destructuring

Declarations and assignment expressions may destructure the first elements of
a `List` into flat identifier targets:

```x2c
~List values = %(1 2 3);
~List numeric_values = %(0 10 2);
~
Var (a, b, c) = values;
int (start, stop, step) = numeric_values;
(int index, float weight, char code) = %(1 2.5 $('x'));

Var first, second;
(first, second) = values;
(first) = values;
List copy = (first, second) = values;
```

The leading declaration specifier in `int (start, stop, step)` applies to
every name. The parenthesized typed form gives each target a type, written as
it would be in a parameter declaration. Both forms declare their names in the
enclosing block. In the first form, a target spelled `_` discards its element
and declares nothing, so `_` may appear more than once: `Var (_, b, _) =
values;` declares only `b`. Storage classes and per-target initializers are
not accepted inside the parentheses. Inside a `%()` `List` literal, use
`$(...)` to insert a C character expression because the `List` reader reads a
bare single quote as `quote`.

An assignment with one name in parentheses still destructures the List. It
assigns element zero to that name.

The source expression is evaluated once. Elements are then assigned from left
to right through the same conversions used by ordinary initialization or
assignment. Extra source elements are ignored. If the `List` is short,
`List.getindex` supplies `void`; a `Var` target receives it, while a typed
target follows its existing `Var` conversion and failure behavior.

Assignment destructuring has the same static type, value, and identity as its
right side, so it may appear in an initializer, argument, conditional arm,
comma expression, return, or another destructuring right side. The right side
is still evaluated only once; returning it does not copy the `List`.

The form is flat. Targets must be simple identifiers. Nested targets, members,
indexed targets, dereferenced pointer targets, and rest captures are not
supported.

## Protocols

Protocols declare a compile-time relationship between a concrete base and
explicit participant types. The grammar is:

<div class="reading-wide">

```text
protocol-declaration := [ static ] protocol type-name ( identifier ) {
                          associated-declaration*
                          protocol-member*
                        }
protocol-adoption    := [ meta ] [ static ] protocol type-name ( identifier )
                        [ as type-name | tag symbol-literal ] ;
associated-declaration
                     := associated identifier = type-name ;
protocol-member      := type-name identifier . identifier
                        ( parameter-list ) [ = c-identifier ] ;
```

</div>

The identifier in a declaration body is a fresh type-variable binder. The
identifier in a bodyless adoption must name an existing type:

```text
protocol Var(T) {
  associated Key = Var;
  Value T.getindex(T, Key);
}

protocol Var(Array);
```

The optional `as` form applies only to `Var` and specifies that the participant
uses an existing fixed runtime tag:

```x2c
typedef List Row;
~Var Row.var(Row);
~Row Var.row(Var);
protocol Var(Row) as List;
```

`Row` retains its own typed conversions, methods, signatures, and protocol
participation. Compatible `List` methods inherited through its typedef chain
may satisfy `Var(Row)` without `Row` forwarding methods. A boxed `Row` has the
tag `<list>` and uses `List` for dynamic dispatch. Runtime tests therefore
cannot distinguish it from another list: `value is Row` and `value is List`
test the same tag. The type after `as` must be a scalar, pointer, or fixed
runtime class that already has a compiler-known `Var` tag.

The optional `tag` form also applies only to `Var`, but keeps a distinct
descriptor under the supplied custom tag:

<!-- ignore: declaration excerpt; ArrayString is generated by typed-array.x -->
```x2c,ignore
protocol Var(ArrayString) tag <arraystr>;
```

The tag must be a Symbol literal, cannot be built in, and must be unique
across the process. The compiler records the full participant name and rejects
a second type with the same tag. `tag` and `as` are mutually exclusive: use
`tag` for a distinct runtime class and `as` for a typed view of an existing
representation.

Without an explicit tag or representation, the compiler uses the compact
Symbol for the lowercase participant name. Two names can produce the same
Symbol. Give one adoption an explicit tag when its default is already in
use. The built-in `$var.tag(T)` returns the selected Symbol, including an
explicit tag or the tag of an adopted representation. A converter can use
`Var.new($var.tag(T), value)` to box with that same tag.

Associated declarations precede members. A declaration binder that shadows a
visible type receives a warning; use the bodyless form to adopt that type.

`static` may mark a protocol body or a concrete adoption:

```text
static protocol Prepared(LocalPlan);
```

That adoption applies only within the translation unit that declares it. It
forces local generation even when the complete adoption is public. It is also
valid when a private dependency already implies locality; it then records the
same local relationship explicitly and does not change linkage.

An adoption is local when its protocol body, participant typedef, required
converter, required native target, or adoption row is private. A protocol body
declared as `static protocol BASE(T) { ... }` is private to its source file.
Local ordinary adapters are `static inline`, appear only in generated C, and
are omitted from generated headers. Local native aliases and their signature
checks are likewise source-only.

Descriptor-producing adoptions such as `Var(T)` may be local. Their converters
and generated thunks remain internal, but descriptor registration is
process-wide so boxed dispatch still works. A `Var(T) as R` adoption emits no
descriptor for `T`; boxed dispatch uses `R`'s existing descriptor.

One generated C method cannot have incompatible local and external linkage. The
compiler reports that conflict at its source location. A protocol whose
dependencies are all public retains its public behavior.

Protocol declarations and adoptions appear at the top level. A declaration
creates no runtime interface object; a `Var(T)` adoption still emits thunks
and registers a descriptor. Each translation unit collects them with its
other declarations, and reading source, cached declarations, or a unit
interface gives the same result. A byte-identical repeat has no effect, and
a conflicting declaration is an error at its location. A fully public native
adoption emits its aliases in the header; a local one keeps them in the
participant's C file.

Declare participation explicitly. The compiler cannot infer it from
conversion names or matching typedefs.

The compiler determines an adoption's visibility and resolves it in the
declaring unit. That unit must have access to the protocol, participant,
required converters, native targets, and any participant members that
constrain the adoption.

An including unit normally reuses the conformance recorded in the declaring
unit's interface. Members visible only in the including unit have no effect.
If the interface is missing or out of date, the compiler resolves the
adoption from the declaring unit's own declarations. Build order therefore
makes no difference.

If the declaring unit imports a package, it records no conformance. In that
case, each including unit resolves the adoptions from its own visible
declarations.

A typedef descendant with no exact adoption may use the nearest visible
ancestor's resolved conformance. It reuses the ancestor's methods, associated
types, conversions, and representation without creating an adoption, adapter,
native alias, descriptor, runtime tag, registration, or conformance output for
the descendant. A method that the descendant or a nearer ancestor declares
replaces the inherited member, as [dot-call lookup](#dot-call-lookup)
describes. An exact descendant adoption resolves a new conformance and
takes precedence. If that exact adoption is invalid, it is diagnosed and lookup
does not fall back to an older ancestor. A local ancestor adoption is inherited
only in translation units where that adoption is visible.

Common source forms are a plain adoption for public protocols and public
participants, a plain `protocol Var(PrivateType);` for an internal type that
crosses `Var`, and an explicit `static protocol PrivateBase(PrivateType);` for
a fully private relationship.

### Member resolution

Each adopted member resolves independently. Omitting one does not prevent the
others from working.

| Resolution | Dot call | Mapped punctuation | Descriptor-backed box |
| --- | --- | --- | --- |
| `implemented` | participant member | participant member | typed thunk |
| `native` | checked native alias | checked native alias | not implied |
| ordinary `base-default` | generated forwarding member | forwarding member | routes through the same winner |
| `no-member` | no | no | another protocol's owner, else the base fallback |
| `sig-conflict` | compile error | compile error | compile error |

An ordinary base default calls a base implementation after converting the
participant through its total forward view. Dot syntax and punctuation use
that same semantic member, and `Var(T)` publishes it on `T`'s descriptor even
though `Var(T)` itself resolves the member as `no-member`. A `Var` fallback
such as `Var.fallback_truth` runs only for a descriptor slot that no protocol
filled. It adds no static participant method and does not change native C
punctuation.

An explicit adoption may resolve an ordinary implementation through the
participant's typedef chain. For example,
`typedef List Domain; protocol Iter(Domain);` selects `List.iter` directly;
it does not require a forwarding `Domain.iter` method.

An adoption selects each member in this order: the participant's own or
imported-package method, then the nearest ancestor's own or imported-package
method, then an ordinary base default. Reaching the protocol base uses the
same default rule. When checking a method, the compiler treats parameters
with the method's exact receiver type as participant parameters. Thus
`List.equal(List, List)` can satisfy `int T.equal(T, T)` for a `List` typedef.
A concrete result keeps its declared type; a `Self` result preserves the
participant's static typedef.

`Var(T)` normally remains exact: an ordinary adoption does not search the
participant's typedef chain. `protocol Var(P) as R` is the exception. When `P`
inherits from the explicitly named representation `R`, compatible methods of
`R` satisfy the adoption without `P` forwarding methods. Boxed values already
use `R`'s descriptor, so compile-time conformance uses the same implementation
without changing runtime dispatch.

A participant method with the right name but an incompatible signature is a
`sig-conflict`. The compiler reports an error at the adoption and identifies
the protocol member and conflicting definition.

### Associated types

`associated Name = Default;` declares a type variable local to the protocol.
A generated member has one owner. The compiler infers a participant's
binding by unifying the member signatures
the participant declares. Every occurrence must resolve to one type, and the
default applies only when no declared member constrains the name.

Calls through a boxed value pass associated arguments and results as `Var`;
the generated thunk converts each exactly once. Direct calls keep the
participant's static signature.

### Dot-call lookup

For a dot call, the compiler searches the receiver's static type and then
each typedef parent. At each type, it tries the type's own method, then a
method added by an imported package, then the member selected by protocol
conformance.

If a type's own adoption resolves the member as anything other than
`implemented`, that selection takes precedence over the type's own method. An
inherited conformance never hides a nearer type's method.

Operators, `in`, `foreach`, truth tests, and `auto` cleanup select the same
nearest method when an inherited conformance supplies the member. The method
must have a signature that an adoption by its type would accept. Otherwise
these forms keep the inherited member. Inside the replacement's own body they
also use the inherited member, so `return a == b;` in `Row.equal` does not
call itself.

A boxed value dispatches through its runtime tag. A derived type without its
own `Var` adoption shares its ancestor's tag, so a call on the box runs the
ancestor's method.

### Conversions required by adapters

The selected methods determine which conversions an adoption needs. The
compiler generates adapters for those methods and requires only the
conversions each adapter uses:

| Adapter | Required conversion |
| --- | --- |
| Ordinary default parameter exactly `T` | participant to base |
| Ordinary default result exactly `T` | base to participant |
| Dispatcher thunk parameter of `T` | base to participant |
| Dispatcher thunk result of `T` | participant to base |
| Native alias occurrence of `T` | the implicit C direction at that position |

For a participant `P` and base `Base`, name the forward conversion:

<!-- ignore: signature notation; Base and P stand for arbitrary types -->
```x2c,ignore
Base P.base(P)
```

The forward converter is a total view: every value of the declared
participant must produce a valid base value. A reverse converter has the
conventional spelling `P Base.p(Base)`, with `Base.as_p` reserved for a real
name collision. It may be checked and partial because not every base value
must contain a `P`. Signatures cannot express this totality distinction, so it
is part of the protocol's rules.

`Var(T)` descriptor thunks both unbox arguments and box results, so most
object participants need both directions.

A forwarding protocol whose defaults use `T` only as a parameter may need
only the forward conversion. A default returning `T` also needs the reverse
conversion to turn its base result into the participant type. A default may
take `const T` by value. For `const T *`, `T *`, `const T &`, or `T &`, the
adapter passes a temporary base value by pointer or reference. A null pointer
passes through unchanged. Mutable arguments need the reverse converter for
write-back after a normal return. Other compound uses of `T` in generated
adapters are unsupported. A missing conversion produces an error at the
adoption. Members the participant implements directly need no adapter.

### Operators

Operators call the same resolved methods as dot syntax. The mappings include:

| Syntax | Member |
| --- | --- |
| `+ - * / %` | `add sub mul div mod` |
| direct `+= -= *= /= %=` | `add sub mul div mod` |
| direct prefix/postfix `++ --` | `add sub` with a converted `1` |
| unary `-` | `neg` |
| `== !=` | `equal` |
| `< <= > >=` | `compare` against zero |
| conditions, `!`, `&&`, `||`, `?:` | `truth` |
| `needle in value` | `contains`, with the right operand as receiver |
| indexing and indexed mutation | `getindex`, `setindex`, `updateindex`, `postfixindex` |

Matrix multiplication uses the ordinary `left.matmul(right)` method.
`Var.matmul` dispatches a registered `matmul` witness. The `@` prefix
splices macro syntax; `@` and `@=` are not arithmetic operators.

An operand with no x2c type, such as a C macro's name, cannot convert for a
participant that implements the operator; `images - MEAN` with
`#define MEAN 0.1307` is a compile-time type error in default mode. Cast the
macro, `(double) MEAN`, or bind its value to a typed local.

A protocol can declare `void Self.discard(Self)`. The participant implements
it as `void T.discard(T)`.

Consider the product in `a * b + c` or the converted `2.0` in `2.0 * x`. Each
is an unnamed temporary the compiler creates for an operator. As soon as the
operator that consumes the temporary returns, the compiler calls the discard
method on the temporary. It never discards a value bound to a name.

A handle type that owns native storage can use this method to release each
intermediate result in a long operator chain before the enclosing scope ends.
A value type needs no such method.

A method or function returning a scalar or `void` also discards such arguments
after the call. An ordinary call returning a pointer or aggregate may borrow
its input, return an interior pointer, or contain a borrowed handle. Unless
the callee is a known fresh operator or numeric converter, its temporary
arguments remain alive in their enclosing scope. A temporary argument does not
make the call's result fresh.

An implemented or native member can implement an operator. An ordinary base
default also qualifies because the participant inherits it through a total
view. An empty `Var` descriptor slot supplies no static member. If no member
qualifies, the compiler uses native C behavior where valid and reports the
ordinary operator error elsewhere.

Suppose exactly one operand of a binary operator is a struct or union
participant with that member, or a handle typedef pointing to one. The
compiler converts the other operand to the participant type using its
declared converter. For example, `double.meters` permits both `meters + 2.0`
and `10.0 - meters`. If the member takes a different operand type, such as
`long` in `T T.add(T, long)`, the compiler treats the other operand as an
ordinary argument, just as for a direct update.

Scalar pointers and numeric participants retain native C behavior for mixed
operands. For example, `text + 1` is still pointer arithmetic.

The same rules apply in the runtime. For `protocol Var(String)`, `String.add`
implements `add`. The compiler therefore resolves `String` `+` and `+=` like
other protocol operators.

Logical operators preserve C short-circuit evaluation: each operand's `truth`
method runs only when C would evaluate that operand. Indexed compound and
postfix operations evaluate the receiver, key, and value once, then call the
update method once.

Direct compound assignment, `++`, and `--` follow
[protocol-backed direct updates](#protocol-backed-direct-updates).

Plain `=`, `===`, and `!==` are never overloaded. `===` and `!==` retain
native identity for static participants. Boxed identity is in [dynamic
truthiness and binary operators](#dynamic-truthiness-and-binary-operators).

### Protocol-backed direct updates

A direct participant lvalue supports `+=`, `-=`, `*=`, `/=`, or `%=`
when its protocol-resolved `add`, `sub`, `mul`, `div`, or `mod`
member has signature
`Participant member(Participant, RHS)`. The right operand is converted to
`RHS`. Prefix and postfix `++`/`--` use `add` or `sub` with the integer `1`
converted to `RHS`.

The lvalue is evaluated once. Its current value is passed to the member once,
and the returned `Participant` is stored once. Compound assignment and prefix
forms return the stored value; postfix forms return the original value.

### Members shared by several protocols

A participant implementation satisfies every adopted protocol that declares
the same compatible member, and no protocol generates that member.

Two ordinary defaults are an error. The diagnostic names both protocols.
Implement the member on the participant to choose its semantics. Declaration
order does not decide.

A `Var(T)` adoption puts that same generated member on `T`'s descriptor when
`Var(T)` declares the member and `T` does not implement it, so static and
boxed behavior agree on one generated C name.

## Compile-time macros

Macros are explicitly invoked, hygienic compile-time code generators. They
differ from C preprocessor macros. Holes bind parsed syntax, definitions use
C-like x2c source, and every result is validated for its typed source position
before C generation. They make no promise about the runtime semantics of the
code they emit; for example, substituting an argument twice may evaluate it
twice. A definition's left side looks like its invocation, and its body is x2c
with `$hole` markers:

```x2c
macro Expression $twice($value) => $value + $value;

int main(void) {
  printf("%d\n", $twice(21));
  return 0;
}
```

Define a global macro at the top level. Inside a compound statement, you can
define a local macro whose name contains no `$`. Neither form emits a runtime
declaration.

The compiler treats `macro` as a keyword only where the grammar permits a
definition and a result kind and macro name follow. Elsewhere you can use it
as a typedef, variable, parameter, field, or function name.

After the signature, write either a braced body `{ ... }` or an expression
body `=> expression;`. The expression form requires the trailing semicolon.

For a `Stmt` macro, the expression form supplies a single statement. You can
invoke a `Stmt` macro or statement decorator, as in `=> $other(args);`, or
supply an expression statement `expression;`. If the expression is a `meta`
call, it can return a statement. See [Macro-visible
syntax](#macro-visible-syntax).

Here `guarded` returns an `if` statement, which an expression position
would reject:

```x2c
#include "meta.x"
meta static List guarded(List condition, List body) =>
  $!{ if ($condition) $body };

macro Stmt $when(Expr $condition, Stmt $body) =>
  $guarded($condition, $body);

int main(void) {
  int n = 3;
  $when(n > 2, printf("%d\n", n););
  return 0;
}
```

```text
3
```

The compiler also accepts a braced `=> { ... }` body and a complete
parenthesized expression body written as `=> (expression)` without a
semicolon.

```x2c
macro Stmt $sample.guard(Expr $condition) => {
  if (!$condition) return 0;
}
macro Expression $sample.twice(Expr $value) => ($value * 2)
```

Ordinary global invocation is `$qualified.name(arguments)`. A local macro is
invoked as `name(arguments)`. A source file may also give a visible global
macro an identifier spelling through a `keyword` declaration, described under
[Keyword aliases](#keyword-aliases). Macro names are separate from C
identifiers and global names may be qualified, as in
`$project.logging.trace`. A part after a dot may be a keyword, as in
`$error.arg.void`. The `x2c.*` and `lisp.*` macro
namespaces are reserved for compiler-shipped facilities; `$lisp.bind`,
`$lisp.binding`, and `$lisp.install` are the shipped native-binding macros.

Definitions and includes become visible in source order. A definition must
precede its first use. A later definition of the same name shadows the earlier
definition for later invocations. Earlier expansions keep their original
definition, including through transitive includes.

### Local definitions

A local definition uses one bare identifier and is a compound-statement item:

```x2c
static int scaled_sum(int scale, int value) {
  macro Expression scaled(Expr $input) => $input * scale;

  return scaled(value);
}
```

Its name becomes visible at the definition and remains visible to the end of
that block and in nested blocks. An inner definition of the same name shadows
it until the inner block ends. A later definition in the same block replaces
it for following source. Reserved C keywords and `defer` cannot be local
macro names. The contextual words above can be local macro names; `with`
remains unavailable as a local macro name because it introduces
[temporary assignments](#temporary-assignments-with-with).

For `name(...)`, the compiler looks for the innermost local macro before
considering a file-local `keyword` alias, an ordinary call, or a
typedef-style cast. A bare `name` without parentheses remains an ordinary
identifier. To force an ordinary call, write `(name)(arguments)`. To select a
global macro or a `meta` function, write `$name(arguments)`. A local and a
global definition can therefore share a name.

A local decorator with no explicit parameters uses the [`keyword`
alias](#keyword-aliases) syntax. Write `name TARGET` without parentheses. In
`name() { ... }`, the parser takes `()` as the target.

A local definition follows the [hygiene](#hygiene-and-generated-names) rules
of every macro. `scale` above reads the parameter of `scaled_sum`, where the
expansion lands.

Local `Expression`, `Stmt`, `Field`, `Entry`, and `Enumerator`
results use their usual positions. A local decorator may target any syntax
whose invocation position is reachable before the defining block ends. A local
`Unit` result and a local decorator targeting `Function` or `Unit` syntax are
rejected. Their invocation positions are outside that lifetime. A
macro-generated local definition is published at block position with the same
visibility and shadowing behavior as a direct one.

### Holes and sequences

A hole binds parsed syntax, not individual source tokens. The compiler infers
its kind from all its uses in the body. An operand requires an expression, a
cast requires a type, and a declarator requires a name. If the uses do not
identify exactly one kind, specify the kind in the invocation pattern.

Hole kinds, result kinds, and decorator targets are one vocabulary of
syntactic categories. Each name below selects the same category wherever it
appears, spellings match without regard to case, and `Expression` and
`Expr` are synonyms. These are the complete
hole-kind annotations:

| Annotation | Bound syntax | Example argument |
| --- | --- | --- |
| `Expr` or `Expression` | expression | `count + 1` |
| `Type` | type | `FILE *` |
| `NamedType` | name followed by a complete type definition | `Point { int x; int y; };` |
| `Decl` | non-function declaration | `static int value` |
| `DeclaratorRow` | declarator with optional initializer | `second = first + 2` |
| `Function` | function definition | `int f(int x) => x;` |
| `Macro` | one compile-time macro value or definition | `$generator` |
| `Name` | identifier | `checksum` |
| `Literal` | one literal | `42` or `<char>` |
| `Param` | parameter declaration | `const char *name` |
| `Stmt` | block item | `return value;` |
| `Field` | field declaration | `unsigned ready : 1;` |
| `Entry` | `Map` row | `key: value` |
| `Enumerator` | enum member | `ready = 1` |
| `Unit` | top-level C declaration or definition | `int value;` |
| `Catch` | one `try` catch arm: pattern and body | supplied by compile-time code |
| `Captures` | a lambda's complete capture clause | supplied by compile-time code |
| `MatchRow` | one `match` arm or `default` | `case 1: return one;` |

A `Catch @arms` hole fills the catch arms of a `try` template, as in
`try $body catch @arms finally $cleanup`. `Captures` and `MatchRow` are
described below with the templates that use them. Compile-time code supplies
`Catch` and `Captures` rows by applying the macro as a value; a source
invocation has no argument syntax for them.

Because the definition is already known, an invocation parses each argument
according to its hole kind. A type such as `FILE *` therefore works as an
argument even though it is not an expression.

An `Expr` argument stays one operand. With the argument `value > 0`, the body
`!$condition` means `!(value > 0)`. The same holds for a macro's own result:
`macro Expression $twice($value) => $value + $value;` makes `$twice(21) * 2`
mean `(21 + 21) * 2`. Generated C has these parentheses only where C
precedence would otherwise regroup the expression.

A `Decl` argument captures a declaration without a trailing semicolon. Its
comma or closing parenthesis belongs to the macro invocation. The declaration
may have an initializer or use flat destructuring with two or more simple
identifier targets, but it may not contain multiple comma-separated
declarators. Parentheses group independently typed declarations, such as
`(String word, int count)`. A grouped capture is a canonical `seq` of ordinary
declarations; each declaration follows the same binding and placement rules.
A template may place a `Decl` hole wherever a declaration argument is read,
as in a `foreach` header; the captured declaration is then declared there:

```x2c
~#include "x2c.x"
macro Decorator $each(Stmt $body, Decl $element, Expr $items) {
  foreach ($element in $items) $body
}

int main(void) {
  $each(String s in %("a" "b")) puts(s);
  return 0;
}
```

```text
a
b
```

The caller may write `in` after a `Decl` argument in place of a comma, as in
`foreach`.

A `DeclaratorRow` argument has no leading type or trailing semicolon. A
declaration template supplies the shared type, and a trailing
`DeclaratorRow @rows` hole forwards comma-separated declarators in order:

```x2c
macro Stmt $group(Type $type, DeclaratorRow @rows) {
  $type @rows;
}

int main(void) {
  $group(int, first = 1, second = first + 2);
  return second - 3;
}
```

An expression hole may be the receiver of ordinary postfix syntax in the body,
including `$value.field`, `$value.method()`, and `$value[index]`. The hole
ends at its registered identifier; this does not shorten qualified macro names
such as `$project.logging.trace()`. A singular `Name` hole may also appear
after `.` or `->`, as in `$value.$member` or `$pointer->$member`. It supplies
the captured member spelling unchanged.

A registered `Type` hole may likewise supply the type name before `.` in a
method declaration in a `Unit` template, as in `inline Var $type.$method($type
value)`. A literal registered type may use the same member form, as in
`Logger.$method`. Both expansions use the `Type_method` declaration identity.

To generate a family of concrete declarations at compile time, invoke a `Unit`
macro with a different `Type` argument for each member of the family. Every
supplied type must already be a valid named C
type, and every expansion produces separately typed declarations and
definitions. There is no runtime type argument, erased element representation,
or parameterized type spelling such as `Box<T>`. A macro generates named
concrete families such as `IntValue` and `DoubleValue`.

During shallow symbol collection, the compiler expands every file-scope
`Unit` macro after applying the preceding top-level definitions. It saves the
expansion for the full parse, when it binds the function bodies without
running the macro again.

Generated static declarations stay with their original owner. Including units
receive the public declarations and protocol rows. A single expansion can
contain both a public function prototype and its subsequent definition.

A local `Unit` macro must expand during collection if it contains protocol or
adoption rows. Other local `Unit` macros are tried. A failed attempt contributes
nothing, and the full parse reports its errors at the invocation.

Protocol declarations and adoption rows are collection-time compiler
declarations rather than C declarations. A unit macro may emit them, and
importing units receive the retained rows. A `Unit` macro may generate
converter and method function definitions before the adoption in the same
expansion. Those functions need no separate prototypes when their definitions
are already visible. The compiler uses them to resolve the adoption and make
the functions visible to later code. Collection discards private declarations
with generated bodies,
so a private converter needed only within the defining unit can be generated
before the adoption.

A sequence hole `@name` captures zero or more arguments of the same kind. In
the body, write `@name` where you want to splice those arguments.

The sequence hole must come last unless a final `Entry @rows` hole follows
it. In that case the sequence captures the arguments before the first `key:
value` row. The `Entry` hole captures the rows.

```x2c
~#include "x2c.x"
int scaled(int a, int b, Map @options) =>
  (a + b) * options.getdefault(<scale>, 1).integer();

macro Expression $scaled(Expr @args, Entry @options) =>
  scaled(@args, @options);

int main(void) {
  printf("%d %d\n", $scaled(1, 2), $scaled(1, 2, scale: 10));
  return 0;
}
```

```text
3 30
```

A sequence hole alone is the final argument:

```x2c
static int sum(int a, int b) {
  return a + b;
}

macro Expression $call(Expr $callee, Expr @arguments) =>
  $callee(@arguments);

static int answer(void) {
  return $call(sum, 19, 23);
}
```

The element kind is inferred in the same way as a singular hole and may be
overridden, for example `Field @members`. Argument-hole names must be
unique, and a name cannot be both singular and sequence-valued.
Hole names keep their meaning inside quoted data, such as `%(...)`,
`%[...]`, `%{...}`, `%"..."`, and `$(...)`. There `$name` inserts a
singular hole's value. Any other `$name` or `@name` reads where the
expansion lands. In a quoted `List` or `Array`, an `Expr` sequence hole
occupies element positions and inserts its captured expressions in order.
It may be empty:

```x2c
~#include "x2c.x"
macro Expression $values(Expr @items) =>
  %[$(10), @items, $(40)];

int main(void) {
  Array values = $values(20, 30);
  Array empty = $values();
  return values.len() == 4 && empty.len() == 2 ? 0 : 1;
}
```

The `@items` position is part of the macro template; `$(expression)`
inside an ordinary quoted `Array` still inserts one value.

`Entry` holes capture one `key: value` row; `Entry @rows` captures and
forwards zero or more complete rows. Spliced into a call's arguments,
`@rows` passes its rows as the call's `key: value` arguments, so a template
forwards them to a function with a [`Map` rest
parameter](#map-rest-parameters) or to another macro's `Entry` hole:

```x2c
~#include "x2c.x"
String label(String text, Map @options) {
  int size = options.getdefault(<size>, 12).integer();
  return %"$text@$size";
}

macro Expression $label(Expr $text, Entry @options) =>
  label($text, @options);

int main(void) {
  printf("%s %s\n", $label("a"), $label("b", size: 20));
  return 0;
}
```

```text
a@12 b@20
```

A `Captures` hole holds a complete lambda capture clause as one value.
In a template, `%!(@params) using $captures => $body` preserves its
value and reference capture rows, with `Param @params` as the trailing
sequence. Apply this template as a macro value with the captured rows;
recognition binds those rows with `*captures`. Like `Catch` rows, capture
rows retain their canonical structure when supplied by compile-time code.

`MatchRow @rows` holds complete `match` arms in a `Stmt` template:
`match ($subject) { @rows }`. Each captured row retains its pattern,
guarded body, typed captures, and position; preprocessor directive rows stay
interleaved with the arms. A `default` arm is one row. Source macro calls may
pass comma-separated `case` and `default` arms; compile-time code may pass a
List of canonical rows to a macro value. The ordinary match binder handles
the rows when the template is expanded.

### Result kinds and invocation positions

A macro has one result kind as well as argument kinds:

| Annotation | Body | Legal invocation position |
| --- | --- | --- |
| `Expression` | `=>` expression `;` | expression |
| `Stmt` | braced block items, or `=>` one statement | statement |
| `Field` | braced field declarations | struct or union body |
| `Entry` | braced, comma-separated `key: value` rows | `Map` literal |
| `Enumerator` | braced, comma-separated enumerators | enum body |
| `Unit` | braced declarations and definitions | file scope |
| `Declaration` | braced declarations with retained public signatures | file scope |
| `Decorator` | replacement for its first-parameter target; see [decorators](#decorators) | directly before that target, with no semicolon |

Write the result kind between `macro` and the `$` name. For an arrow body,
use `Expression` or `Stmt`. In an anonymous macro, omit the final `;` of the
statement in an arrow body, as in `macro Stmt(Expr $v) => $again() $hit($v)`.
A braced body requires `Stmt`, `Field`, `Entry`, `Enumerator`, `Unit`, or
`Declaration`.

Invoke the macro in a position that accepts its result. Inside a compound
statement, a `Stmt` macro can produce zero or more block items. An `if`,
`else`, or loop body requires exactly one statement. To group several
statements there, supply an explicit `{ ... }` or `do { ... } while (0)` in
the expansion. The compiler does not add braces.

```x2c
#include "meta.x"
meta static List swap_type(TypeInfo type) => type.assoc(<type>);

macro Stmt $swap(Expr $left, Expr $right) {
  $swap_type($left) temporary = $left;
  $left = $right;
  $right = temporary;
}

macro Field $timestamps() {
  long created_at;
  long updated_at;
}

static void reorder(void) {
  int first = 1, second = 2;
  $swap(first, second);
}

typedef struct Record {
  $timestamps();
} Record;
```

An `Enumerator` body contains zero or more enum members. Members may have
explicit initializers, and commas separate literal members and sequence
splices:

```x2c
#include "meta.x"
meta static List public_name(String name) => x2c_ident(name);

macro Enumerator $status_values() {
  private_start = 3,
  $public_name("STATUS_READY") = private_start + 1,
  $public_name("STATUS_DONE")
}

typedef enum Status {
  STATUS_UNKNOWN,
  $status_values(),
  STATUS_COUNT
} Status;
```

Literal names such as `private_start` are hygienic and may be referenced by
later generated initializers in the same expansion. `x2c_ident` publishes the
requested name through the generated-name slot. Generated members participate
in enum ordering and automatic value assignment, and successful exact members
are available to following source. Duplicate generated names and collisions
with source members are rejected. A malformed or failed sequence publishes none of its provisional
members.

An `Entry` body contains zero or more comma-separated `Map` rows:

```x2c
macro Entry $handler(Literal $key, Expr $value) {
  $key: $value
}

int main(void) {
  int open = 1, close = 2;
  Map handlers = {$handler("open", open), $handler("close", close)};
  return handlers.len() == 2 ? 0 : 1;
}
```

An entry invocation occupies one comma-delimited row position but may expand to
any number of rows. In a bare `{...}` literal a direct or keyword-alias
invocation is written as a row. In the quoted `%{...}` literal it must sit
inside `$(...)`, which leaves the quoted Map syntax to parse x2c. Elsewhere in
an entry macro body, ordinary expression grammar applies, so an expression
macro may generate a key. A `meta` call `@rows(...)` inserts a `List` of
explicit `(map-entry KEY VALUE)` nodes; singular `$key(...): value` constructs
a generated key.

A `Stmt`, `Field`, or `Unit` invocation ends with its own `;`.
`Enumerator` and entry invocations occupy comma-delimited positions and have no
semicolon. A result used in the wrong position is rejected at the invocation.

### Decorators

A decorator is a macro whose required first parameter is supplied implicitly
from the expression or source item following its application:

```x2c
macro Decorator $trace(
  Function $function,
  Expr $channel
) {
  printf(
    "[%s] %s\n",
    $channel,
    $Code.name($function)
  );
  @Code.body($function)
}

$trace("request")
static int answer(void) => 42;
```

The call supplies `"request"` to `$channel`; the compiler supplies the
following function to `$function`. The first parameter must be named,
singular, explicitly annotated, and one of:

| Target kind | Following source | Replacement |
| --- | --- | --- |
| `Expr` | one cast expression | one expression |
| `Function` | file-scope function definition | block items replacing its body |
| `Stmt` | one statement or local declaration | zero or more block items |
| `Field` | one struct or union field | zero or more fields |
| `Unit` | one top-level declaration or definition | zero or more top-level items |
| `NamedType` | name and type definition, ending in `;` | retained top-level declarations |
| `Macro` | one macro definition or compile-time macro value | generated code of that macro's result kind, or a transformed Macro |

Parameters after the target are explicit invocation arguments. A decorator
application has no semicolon; that omission pairs it with the following
target. Only whitespace and comments may separate them. When a statement
decorator appears where one statement is required, its production must
likewise yield exactly one statement. A compound statement may contain the
captured target plus any additional block items without requiring braces at
the invocation.

A `Stmt` decorator before a file-scope function definition applies to the
function body. The compiler parses the body as usual, applies the decorator,
and uses the result as the new body of the same function. The generated
statements can refer to the parameters. A `return` in the body runs the
decorator's deferred cleanup before leaving.

```x2c
~#include "x2c.x"
auto static int total(List values, int bias) {
  int sum = bias;
  foreach (int value in values) sum += value;
  return sum;
}
~int main(void) { return total(%(1 2 3), 10) == 16 ? 0 : 1; }
```

An expression body works the same way. A decorator written this way before a
declaration that is not a function definition is rejected.

Statements that a decorator places *after* the captured target run only if
control reaches them. A `return` or an error transfer out of the body skips
them. To run cleanup on exit, place a `defer` before the target, as `$scope`,
`$lock`, and `$time` do.

An `Expr` decorator has an arrow-expression body and is parsed as a prefix
unary form. Its target is the following C cast expression, including primary
and postfix expressions, unary expressions, and casts. It therefore binds
before binary, conditional, assignment, and comma operators. Parentheses widen
the target explicitly:

```x2c
macro Decorator $nonzero(Expr $target) => $target != 0;

~int main(void) {
~  int value = 1;
int left = $nonzero() value + 1;
int whole = $nonzero() (value + 1);
~  return left && whole ? 0 : 1;
~}
```

The first initializer applies `$nonzero` to `value`; the second applies it to
the complete addition. The replacement is bound as one typed expression and
remains parenthesized at its call site. Surrounding C precedence cannot change
its meaning.

Decorators stack closest-first. The inner expansion must leave exactly one
target of the required kind for the outer decorator:

```x2c
~#include "meta.x"
~meta static List old_body(List fn) => Code.body(fn);
~macro Decorator $logged(Function $function) {
~  @old_body($function)
~}
~macro Decorator $validated(Function $function) {
~  @old_body($function)
~}
$logged()
$validated()
int answer(int value) {
  return value * 2;
}
```

A `Function` decorator preserves the original name, storage, qualifiers, return
type, parameters, binding, and method identity. It may splice the old body,
replace it, or produce an empty body. A general `Unit` decorator can transform
a complete function or declaration, but a public target must retain the same
public binding and contract. The decorator may also add siblings; a public
sibling joins the unit's interface like any other public declaration. Private
targets and hygienically private siblings may be rewritten freely.

`Decorator` adjacency still collects the unchanged source target. A public
target's captured source must participate in the decorator's `Match`
replacement, and dropping it makes the match fail. Imported decorators work
without an extra prototype.

A decorator cannot turn a block that reads local variables into a C callback.
It may wrap an existing callback or a block that captures nothing.

### Keyword aliases

A `.x` file may give a visible macro or decorator an identifier spelling:

```text
keyword ALIAS $QUALIFIED_MACRO;
```

`keyword` is contextual at file scope. It starts this declaration only when
followed by an identifier and a `$` macro name, and remains an ordinary
identifier elsewhere. `ALIAS` must be a C identifier. Reserved C keywords
and `defer` cannot be used; the contextual x2c words can be used.

The named definition must already be visible. A macro alias keeps the direct
invocation's parentheses, comma-separated typed arguments, sequence arguments,
and terminator:

<!-- ignore: $project.swap is defined outside this reference excerpt -->
```x2c,ignore
keyword swap $project.swap;

swap(left, right);
```

This is `$project.swap(left, right);`. Parentheses remain mandatory for a
zero-argument macro: `generate()`.

A decorator with explicit arguments places them before its following target:

<!-- ignore: $project.range is defined outside this reference excerpt -->
```x2c,ignore
keyword range $project.range;

range(index, 0, count) {
  consume(index);
}
```

This is `$project.range(index, 0, count) TARGET`. A decorator with no explicit
arguments retains the shorter `ALIAS TARGET` spelling. If every explicit
parameter is a sequence, `ALIAS() TARGET` supplies an empty sequence; the
parentheses distinguish the argument list from a parenthesized target.

Aliases do not add a second argument grammar. Arguments remain comma-separated
and are parsed by the macro's own hole kinds.
An alias cannot introduce a semicolon-separated control header or capture
arbitrary tokens.

The declaration captures the visible macro definition itself, so redefining
the same macro name later does not retarget the alias. A later `keyword`
declaration for the same alias replaces it only for following source.

Registration and use are source ordered. Expression, statement,
declaration, field, entry, enumerator, and unit macro aliases retain their
result positions.
`Decorator` aliases retain their captured `Expr`, `Function`, `Stmt`,
`Field`, `Unit`, `NamedType`, or `Macro` target. An invocation in the wrong
position receives the same result or target diagnostic as its direct spelling.

An alias does not reserve its name globally. You can still use the name for a
type, declaration, field, label, or function.

For a macro or a decorator with explicit arguments, the parser recognizes the
alias only if the next significant token is `(`. This includes what would
otherwise be a direct call or a typedef-style cast.

A decorator with no explicit arguments has no parentheses to mark its use.
The parser treats the name as a decorator wherever its target kind can occur.

- A bare expression decorator can capture a read of a same-named expression.
- A bare block or function decorator can overlap a declaration that begins
  with a same-named typedef.

A nonstatic `keyword` declaration becomes available to including files at the
include position, together with the macro it names. `static keyword ALIAS
$macro;` keeps the alias in its declaring file. A reusable ordinary `.x` module
may hold both macro definitions and aliases; include that module wherever its
syntax is needed.

Macro templates are parsed when defined, so a later alias does not reinterpret
an earlier template. Generated `List`s and strings are not reparsed as
alias-bearing source.

An alias adds only a spelling.

### Mapping rows with `expand`

`expand` takes an expression followed by a macro. It decorates the expression
and returns a decorator that captures the macro. The expression must evaluate
to a compile-time `List`.

If an item is itself a List, its elements supply one row of arguments. Any
other item supplies a single argument. To pass a List as one argument,
enclose it in a one-element row. A trailing sequence parameter receives the
remaining arguments of each row. An incorrect argument count is an error.

Empty input produces no applications. An empty row invokes a zero-argument
macro.

```x2c
int main(void) {
  int total = 0;
  expand %((2 3) (4 5))
  macro Stmt(Expr $left, Expr $right) {
    total += $left * $right;
  }
  printf("%d\n", total);
  return 0;
}
```

```text
26
```

The rows are evaluated once. Applications expand in row order, using ordinary
binding and hygiene at the insertion site. Mapping adds no surrounding block.
The generator may produce `Stmt`, `Field`, `Enumerator`, `Entry`, `Unit`,
`Declaration`, or `Expression` output. Its result kind must fit the insertion
position even when the input is empty. Mapping a `Decorator` is an error
because its implicit target has not been supplied.

An expression position requires exactly one generated expression. In a
template sequence slot, `@expand (%(...))` inserts zero or more expressions.
Parenthesize the List target after the sigiled name; sigiled names retain
their existing lexical rules. A braced Macro target ends at `}`, without an
additional semicolon. An arrow Macro target uses the enclosing expression
delimiter or statement terminator.

### Decorators that return decorators

An expression-target decorator can return an anonymous Decorator literal or
call a `meta` function declared to return `Macro`. A returned Decorator with
no explicit parameters immediately decorates the next source target. Its
target kind selects that target's parser. The chain's final result determines
placement; an initial `Expr` target does not force expression output. A
returned decorator with explicit parameters is an error. Use a `meta`
function when computing which decorator to return.

```x2c
macro Decorator $project.repeat(Expr $count) =>
  macro Decorator(Stmt $body) {
    for (int i = 0; i < $count; i++) $body
  };
keyword repeat $project.repeat;

int main(void) {
  int total = 0;
  repeat 3 { total++; }
  return total == 3 ? 0 : 1;
}
```

A nested macro can use an enclosing template's holes. Its own holes shadow
same-spelled enclosing holes. Substitution embeds those values in the returned
template; it does not make an arbitrary local-data closure.

A component of a nested definition's name may be an enclosing `Name` hole,
as in `$W.$m` or `$$m`. The name is joined where the enclosing template
expands, so one generator defines a family of macros:

```x2c
~#include <stdio.h>
typedef struct W { int n; } W;

int W.add(W w, int k) => w.n + k;
int W.sub(W w, int k) => w.n - k;

macro Unit $scaled(Name $m) {
  macro Expression $W.$m(Expr $w, Expr $k) => $w.$m($k * 10);
}
$scaled(add);
$scaled(sub);

int main(void) {
  W w = { 1 };
  printf("%d %d\n", w.add(2), w.sub(2));
  return 0;
}
```

```text
21 -19
```

Inside each generated template, `$w.$m(...)` names the macro being defined,
so it is the method.

A `Macro` target and an explicit `Macro` hole accept an anonymous or named
macro definition, a bare macro value such as `$generator`, or a parenthesized
compile-time Macro expression. Macro holes are singular. A Macro-target
decorator has an arrow producer body. Returning ordinary code inserts that
code using the captured macro's result kind. Returning one bare Macro value
transforms the macro instead: a named definition target publishes the returned
definition, and an expression position receives a Macro value.

During decorator application, transforming an anonymous macro into a
Decorator continues onto its next target. Defining a named decorator does
not apply it. Constructing or storing a Macro value in ordinary code also
does not consume following source.

### Method-form macros

A decorator or Expression macro named `$T.NAME`, where `T` is a named type,
can also be invoked with method syntax on a receiver of type `T`. The
receiver becomes the macro's first explicit argument, and the parenthesized
arguments follow it:

```x2c
~#include <stdio.h>
typedef struct Ui { int *depth; } Ui;

int Ui.text(Ui ui, String text) =>
  printf("%*s%s\n", *ui.depth * 2, "", text);

macro Decorator $Ui.row(Stmt $body, Expr $ui, Expr $label) {
  {
    Ui row = $ui;
    row.text($label);
    (*row.depth)++;
    $body
    (*row.depth)--;
  }
}

int main(void) {
  int depth = 0;
  Ui ui = { &depth };
  ui.row ("outer")
  ui.row ("inner") {
    ui.text("hello");
  }
  return 0;
}
```

```text
outer
  inner
    hello
```

`ui.row ("inner") { ... }` is `$Ui.row(ui, "inner") { ... }`. A statement of
the form

```text
RECEIVER . NAME ( ARGUMENTS ) TARGET
```

is a decorator application when all of these hold:

- the statement begins with `RECEIVER`, and `RECEIVER` has a named type `T`;
- a decorator `$T.NAME` is visible; and
- the token after the closing `)` is `{`, `$`, or a word other than `is` and
  `in`.

An expression cannot continue with one of those tokens after a call, so the
statement has no other reading; `is` and `in` are excluded because they are
operators. Decorators stack as `$` applications do. `RECEIVER` may be any postfix
expression: a name, a call, a field, an index, or a parenthesized
expression, as in `app.ui().row (...)`, `app->ui.row (...)`, or
`(ui_of(app)).row (...)`. It is captured like any other argument, so the
expansion decides how often it is evaluated. A call followed by `(`, as in
`ui.pick(0)(21)`, stays an ordinary call. The statement after a target may
begin with `*` or `(`; it is not read as an operand of the call.

The decorator form applies only to a whole statement. Inside a larger
expression, such as `k = ui.row (1) { }`, the call is an ordinary method call,
and the method's absence is the ordinary error "type Ui has no method row".

In any expression, `RECEIVER.NAME(ARGUMENTS)` invokes the Expression macro
`$T.NAME` the same way. When `$T.NAME` is visible, it takes every method-form
call of `NAME`, even where a method `T.NAME` exists.

Method forms also work in macro templates. A receiver there may be a hole,
whose type is known only where the template expands, so the form is
recognized then. A statement form needs the same statement start and the
same following target as in source; its target is a statement. The
arguments of a form recognized this way are read as a call's arguments:
expressions, `key: value` entries, and splices, with a sequence hole taking
the rest.

The location of the call determines which definition the compiler uses.
Inside the template of `$T.NAME` itself, `RECEIVER.NAME(...)` calls the
method `T.NAME`. This lets the macro wrap the method it shadows.

Calls in a target or argument passed to `$T.NAME` still invoke `$T.NAME`. So
do calls written in another macro's template, even if the first macro invokes
that other macro. For example, a template can nest `$ui.row (...) { $ui.row
(...) $body }`. If two templates use each other's method forms, they recurse
until the compiler reports that they have reached the macro expansion depth
limit.

```x2c
~#include <stdio.h>
typedef struct Meter { int scale; } Meter;

int Meter.read(Meter meter, int raw) => raw * meter.scale;

macro Expression $Meter.read(Expr $meter, Expr $raw) =>
  $meter.read($raw) + 1;

macro Expression $Meter.read_twice(Expr $meter, Expr $raw) =>
  $meter.read($raw) + $meter.read($raw);

int main(void) {
  Meter meter = { 10 };
  printf("%d %d\n", meter.read(4), meter.read_twice(4));
  return 0;
}
```

```text
41 82
```

In `$Meter.read`, `$meter.read($raw)` is the method. In `$Meter.read_twice`,
each `$meter.read($raw)` is the macro `$Meter.read`.

A call on a type name, `T.NAME(ARGUMENTS)`, also invokes `$T.NAME` when it
is visible, with the arguments unchanged, as `$T.NAME(ARGUMENTS)` takes
them. A method `T.NAME` is a function callable both as `receiver.NAME(x)`
and as `T.NAME(receiver, x)`, so both spellings reach the same macro: for a
macro whose first parameter is the receiver, `Ui.button(ui, "Add")` is
`ui.button("Add")`. A function with no receiver gets a macro the same way:

```x2c
~#include "x2c.x"
typedef struct Desc { int width, height; } Desc;
typedef struct Win { int area; } *Win;

Win Win.open(Desc desc) {
  Win w = xmalloc(sizeof *w);
  w.area = desc.width * desc.height;
  return w;
}

Desc desc_of(Map @options) => (Desc){
  options.getdefault(<width>, 1).integer(),
  options.getdefault(<height>, 1).integer() };

macro Expression $Win.open(Entry @options) =>
  Win.open(desc_of(@options));

int main(void) {
  printf("%d\n", Win.open(width: 3, height: 4).area);
  return 0;
}
```

```text
12
```

In `$Win.open`'s own template, `Win.open(...)` is the function, as the
self-call rule states for the receiver form. At the start of a statement,
`T.NAME(ARGUMENTS) TARGET` applies a decorator `$T.NAME` under the same
target test. A type name is known where a template is defined, so the form
is recognized there without waiting for the expansion. At file scope only
the receiver form applies a decorator.

A package's type `Ui` is `x2cui__Ui` in generated C, but its macros keep the
source spelling `$Ui.row`. A method form looks for `$T.NAME` under the
receiver type's generated name and then under its source name, so the
package's macros apply in the package and in every importing file. Method
forms are recognized only with `.`.

At file scope, you can put a method-form decorator before the same targets as
`$T.NAME(receiver, ...)`. The compiler recognizes this form if the item
begins with a variable rather than a type, its postfix chain ends in
`.NAME(ARGUMENTS)`, a target follows, and a macro named `$T.NAME` exists.
Otherwise the compiler reads the item as a declaration.

```x2c
~#include "x2c.x"
~#include "meta.x"
typedef struct App { int routes; } App;
App app;

macro Decorator $App.route(Function $function, Expr $app, Expr $path) {
  printf("route %s\n", $path);
  @Code.body($function)
}

app.route ("/home")
void home(void) { puts("home"); }

int main(void) {
  home();
  return 0;
}
```

```text
route /home
home
```

A file-scope receiver begins with a name, so `(expression).NAME (...)` is
not recognized there. In a template that expands at file scope, the
receiver of a decorator form has no type where the template is defined,
so the template writes `$T.NAME(receiver, ...)` instead. The Expression form
works in file-scope initializers and in templates that expand there.

### Macro values

A macro is also a compile-time value of type `Macro`, available to `meta`
functions. The same value builds code and recognizes it:

```x2c
#include "meta.x"
macro Expression $sum(Expr $left, Expr $right) => $left + $right;

meta static List build_left_twice(List left, List right) {
  Macro sum = $sum;
  List result = sum(left, right);
  Macro twice = macro Expression(Expr $value) => $value + $value;
  match (result) {
    case sum(?a, ?b): return twice(a);
  }
  return result;
}

macro Expression $left_twice(Expr $left, Expr $right) =>
  $build_left_twice($left, $right);

int main(void) {
  printf("%d\n", $left_twice(21, 99));
  return 0;
}
```

```text
42
```

`$name` written without an argument list selects the macro as a value.
Applying a `Macro` returns a pending invocation. The compiler expands it
where the result is bound, so a producer can return it as ordinary syntax.
A `case` on a `Macro` value recognizes both the pending invocation and its
expanded body, and it binds the same holes in either case. A named case such
as `case $sum(?left, ?right):` selects the macro directly. An anonymous
`macro Kind(parameters) => body` or `macro Kind(parameters) { body }` is a
value without a global name.

When one `Name` hole appears in a declaration, a reference, and a member
selection, its case checks that the declaration and reference use the same
binding and that the member has the binding's source spelling. This also
recognizes a local that another macro renamed for hygiene. A different
same-spelled binding or a different member does not match. The case captures
the original binding syntax.

When a template calls a `meta` function in a slot, write `$name` to pass the
captured sequence as one `List`. Write `@name` to pass separate arguments to
a `List @rest` parameter. For example, `$count(@args)` passes each captured
argument separately.

When applying a macro value, you can supply the entire trailing sequence as
one final `List` of syntax. If `items` contains `a` and `b`, then
`outer(head, items)` and `outer(head, a, b)` build the same code. A `List` of
numbers or Strings, such as `%(1 2 3)`, also supplies the entire sequence.
Each item becomes a literal.

A `case` on a macro value captures the result of a spliced slot in the slot's
sequence hole, one element per statement. You can then recognize each element
with a `case` on the macro that built it. The compiler prepares the pattern
derived from a literal macro value once per process.

You can use a pattern derived from a macro wherever a pattern is accepted. In a
`case`,
`$($name(P, ...))` is the pattern of code `$name` builds with each argument
pattern in its hole, derived while the compiler reads the `case`. Each
argument is a binder or wildcard, another `$name(...)` pattern, or a
`%(...)` List pattern; a sequence or `Type` hole splices its List pattern's
elements. The pattern matches the typed expression or its bare content.
Inside a `%(...)` pattern the same form is an element, and in the content
position of an `(expr TYPE ...)` shell it is the content alone, so the shell
captures the expression's type:

```x2c
#include "meta.x"
macro Expression $neg(Expr $value) => -$value;
macro Expression $add(Expr $left, Expr $right) => $left + $right;

meta static List classify(List code) {
  match (code) {
    case $add(?left, $neg(?right)): return $!int{ 1 };
    case %(expr ?type $($add(?left, ?right))):
      return $!int{ $(type.repr() == "(int)" ? 2 : 3) };
  }
  return $!int{ 0 };
}
macro Expression $kind(Expr $code) => $classify($code);

int main(void) {
  int x = 1, y = 2;
  double z = 1.5;
  printf("%d %d %d %d\n", $kind(x + -y), $kind(x + y), $kind(z + y),
         $kind(x * y));
  return 0;
}
```

```text
1 2 3 0
```

A named `case` whose arguments are all binders, such as `case $add(?left,
?right):`, keeps the recognition described above, including pending
invocations. One with a nested pattern among its arguments, such as
`case $add(?left, $neg(?right)):`, uses the derived pattern.

### Quotations

A quotation is an anonymous macro applied where you write it. Use `$!(
expression )` for an expression, `$!{ items }` for statements, and `$!Kind{
... }` for another category, as in `$!Unit{ ... }`.

Within the quotation, `$name` refers to a visible local `name`. Its first
occurrence declares a hole, and the position determines the kind of hole. The
quotation takes the locals' values in order of first use. A sequence uses
`@name`.

A local of type `Type` fills a type hole. For example, `$!{ $type value =
$initial; }` declares `value` with the type stored in the local. In
`lib/meta.x`, `Type` is a `List` of type syntax, such as `%(double)`. Use
Symbols for C type keywords and `*`, and Strings for all other type names.
Examples include `%(unsigned long)`, `%("String")`, and `%(* "Point")`.
Supplying a Symbol such as `%(String)` where the type name requires a String
is an error.

In an expression hole, a `String` local supplies a string literal and an
`int` local supplies an integer literal. If no local matches `$name`, the
compiler reads a macro invocation or a `meta` call, as in a template. For
example, `@rows($items)` splices a `meta` function's result where the
quotation expands.

The quotation receives its referenced locals' values when it is built.
Straight syntax and sequence splices can be constructed at that point.
Binding free names and making private names still happen where the code is
inserted. Construction preserves supplied code and its stage; it does not
bind or lower those children again.

In a quotation, write `$(expression)` with no space between `$` and `(` to
take the value of an expression in the enclosing function. This has the same
effect as declaring a local just before the quotation and referring to it
with `$`. The function evaluates these expressions once each, in source
order, before building the code. Names inside the parentheses resolve where
you write the quotation. Names declared in its body are out of scope there.

The expression's declared type determines the kind of hole. A `Type` supplies
a type. A `String`, `int`, or `Symbol` supplies a literal. A `List` supplies
syntax. Use `@(expression)` to splice a `List`. Each `$(...)` or `@(...)` is
a separate hole in the innermost quotation. For example, `$($!( ... ))`
builds the inner quotation first and inserts the result.

Inside a `%(...)`, `%[...]`, `%{...}`, or `%"..."` literal in the body,
`$(...)` inserts a value when the generated code runs. To compute a value
while building the quotation, write `$($(expression))`. In a template Array,
`%[$(@(items))]` splices a sequence during construction. Arrays have no
corresponding runtime splice. In a List, `@(expression)` still splices at
runtime.

Literal strings such as `"$ @"`, percent strings such as `%"\$ @"` or `%"$$
@"`, and quoted atom escapes such as `%(\$ \@)` preserve sigils as data.
After `case`, `$($name(...))` remains a macro pattern.

These expression holes are specific to quotations. In a named template, `$(a,
b)` produces an evaluated List in the generated code. In a quotation, `${key:
value}` produces an evaluated Map in the generated code. To generate a List
of runtime values in a quotation, write `%( $(a) $(b) )`. See [Quoting
code](../guide/generating-code.md#quoting-code-with-) for an example.

An inferred `Type` can contain `%(unqual "T")`, an unqualified-value
projection of typedef `T`. It retains `T` for method and protocol selection
while removing the stored value's outer qualifiers, including qualifiers
hidden by the typedef. Qualifiers before the projection and pointee
qualifiers remain. This is type data, not a source keyword.

`_Alignof` accepts a Type hole in a template or quotation. For example,
`$!( _Alignof($type) )` with `Type type = $!Type{ double };` constructs
`_Alignof(double)`. Its result has type `size_t`. The emitted C retains the
alignment operator, so the target C compiler computes alignment; the host
meta process does not substitute its own alignment. A typedef name in a
template operand resolves where the expansion lands, as with `sizeof`.

A typed quotation is written `$!T{ expression }`, where `T` is one identifier
that names a type, or `$!(T){ expression }`, where `T` is any type, a `Type`
local, or a `$(...)` hole of type `Type`. An identifier after `$!` that spells
a macro kind in any case, such as `Unit` or `Type`, always names that kind, so
a type with that spelling uses the parenthesized form. A `$!( ... )` group
followed directly by `{` is a typed quotation; otherwise it is an expression
quotation. A typed quotation builds `(expr T CONTENT)` where it is written. It
binds nothing, counts no expansion, and opens no transaction. Its holes take
the values a rebuild gives them:

- Syntax is used unchanged.
- A binding identity or `x2c_ident` spelling becomes an identifier
  expression.
- An `x2c_ident` in a member position becomes its spelling. In a declarator,
  it becomes the name the declarator declares.
- A number becomes a literal of its own type with its exact value.
- A String or Symbol becomes a literal.

Each number, String, or Symbol item of an expression sequence also
becomes its literal. A String is a String literal when the whole expression is
the hole and `T` is `String`; elsewhere it is a C string literal. Inner nodes
keep the placeholder type of unbound syntax. Free names bind where the code is
bound. A typed quotation may not declare a name that its own code spells or
apply a template, and inside another quotation it is written as a hole,
`$($!T{ ... })`. The compiler accepts `T` as the expression's type without
checking it. A typed quotation states the type the code has; it converts
nothing, so write a cast inside the braces when the code needs one. See [Code
with an explicit type](../guide/generating-code.md#code-that-knows-its-type).

`$!Type{ T }` builds type syntax for `T`. Inside the braces, write the type as
you would in a cast.
`$!Param{ P }` builds one parameter declaration. A `Type` local or a
`$(...)` hole of type `Type` may stand for a type or for the base a
declarator modifies. Both build where they are written: they bind nothing,
declare no name the braces spell, and apply no template. `Type` and `Param`
after `$!` always name these kinds. `Decl` names a hole kind only. See
[Types and parameters](../guide/generating-code.md#types-and-parameters).

### Hygiene and generated names

An expansion means what the same code would mean if it were written where
the expansion lands. There are two exceptions. The names its body declares
are private to that expansion. A name the macro lists with `using` keeps the
file-scope declaration where the macro is written.

Arguments are parsed and typed where the invocation is written, and the names
a caller writes in them also resolve where the expansion lands. A `Name`
argument is a spelling. A `Name` hole can declare a new caller-visible
variable or refer to an existing one. When the expansion declares the caller's
`Name`, the caller's other uses of that spelling refer to that declaration.
`$repeat(k, 3, k * 2, total)` below shows this. A name the body writes is
private, so it never supplies a caller's name.

A declaration written in a body receives a fresh binding identity and a
private generated C spelling for each expansion. The spelling of a
file-scope declaration with external or no linkage also names its unit's file
name and the outermost invocation, so units that include one another can
expand the same macro. A field keeps its spelling, because C scopes it to its
aggregate, and an anonymous aggregate is a distinct type in each expansion.

If the body passes a literal name to a nested macro's `Name` hole, a
declaration the nested macro makes with that name belongs to the enclosing
expansion. Other references in the body to that spelling refer to the
declaration where it is in scope. A local or anonymous macro defined inside
the body can likewise refer directly to a private declaration in the
enclosing body.

A free name resolves where the expansion lands. It can refer to a caller's
local, and a local macro can read surrounding locals. If x2c finds no
declaration, it leaves the name to C, as it does for a native macro such as
`errno`. To request a caller's binding explicitly, take a `Name` argument.

```x2c
macro Stmt $repeat(Name $i, Expr $count, Expr $value, Name $sum) {
  for (int $i = 0; $i < $count; $i++) $sum += $value;
}

macro Stmt $print_doubles() {
  int total = 0;
  $repeat(k, 3, k * 2, total);
  printf("%d\n", total);
}

macro Stmt $add_tens(Name $target) {
  $repeat(k, 3, 10, $target);
}

int main(void) {
  int k = 100;
  $print_doubles();
  $add_tens(k);
  printf("%d\n", k);
  return 0;
}
```

```text
6
130
```

In `$print_doubles`, `k * 2` reads the loop variable that `$repeat` declares
from the body's literal `k`. In `$add_tens`, the caller's `k` arrives through
`$target`; the loop variable comes from `$add_tens`'s own literal `k`, so the
assignment reaches the caller's variable.

#### Keeping a file-scope name with `using`

A macro keeps a file-scope declaration only when it lists the name with
`using`. A braced body lists names as its first item, `using name, other;`.
Any macro may write the list after its signature instead, and an arrow body
must:

```x2c
static int scale = 3;

macro Expression $scaled(Expr $value) using scale => $value * scale;
macro Expression $landed(Expr $value) => $value * scale;

int main(void) {
  int scale = 10;
  printf("%d %d %d\n", $scaled(2), $landed(2), scale);
  return 0;
}
```

```text
6 20 10
```

You can list functions, objects, and enumerators. Each name refers to a
file-scope declaration in the macro's file or a header it includes. The
declaration can follow the macro. You can also list native names, such as C
library functions, that have no declaration in x2c.

Every unit that applies the macro uses the same declaration and its type,
even when applying a `Macro` value. If a caller's local would hide the
declaration, the compiler gives the local a different C spelling. Only locals
visible where the expansion lands can be renamed this way. Locals in other
scopes keep their C spellings so native macros can still refer to them.

Names with internal linkage, such as `static` functions, are available only
in their own unit. For a macro used in other units, list nonstatic names.
Within a module unit you can list `module` names. You cannot list type names.
They resolve where the expansion lands, whether in a declaration, a cast,
`sizeof`, or `_Alignof`.

Use `using name` to retain a declaration and `using $name` to create a fresh
private name, as described below. In a lambda, `using &name` shares a
captured local by reference.

An anonymous macro keeps one kind of value from where it is written: a
`Macro` value that its body applies. Templates compose by value, so a later
application applies the same children.

A `case` on a macro recognizes a name the macro lists with `using` only by
its file-scope declaration. It recognizes any other free name by its
spelling, because the code the macro builds binds that name where it lands.

A `struct`, `union`, or `enum` tag that a body defines or declares is private
to each expansion, like a typedef, and so are the enumerators it lists. Tags
are a separate namespace, so `struct tm tm;` names the outside tag and a
private variable. Declarations in nested blocks may shadow same-spelled body
locals and tags; references use the nearest lexical declaration. A tag the
body only references keeps its outside meaning.
To publish a tag, spell it
through a `Name` hole or an `$x2c_ident` call:

```x2c
#include "meta.x"
macro Unit $handler_type(Name $tag) {
  struct $tag { int depth; };
  typedef struct $x2c_ident("Frame") { int line; } $x2c_ident("Frame");
}

$handler_type(Handler);
struct Handler handler = {1};
struct Frame frame = {2};
```

Most generated declarations need no directive: writing `int temporary` or a
destructuring `Var (key, value)` in a body makes both that declaration and its
literal references hygienic. When
a `meta` call needs a private name before an ordinary declaration can
introduce it, place `using $name, $other;` at the start of the braced body.
Each name is a compiler-allocated singular `Name` hole. Every occurrence
within one expansion receives the same binding, while different expansions
receive different bindings. A generated name may not duplicate an argument
hole or another generated name and takes no kind annotation or `@` prefix. The
directives must precede all other body items.

To specify an exact public spelling, call `$x2c_ident("Frame")` or its
equivalent for the desired name. The declaration is in `meta.x`. For a public
parameter, call it both where you declare the parameter and wherever you use
it. For example, a function declared with `int $function(int
*$x2c_ident("values"))` uses `$x2c_ident("values")[0]` in its body.

In a declarator, the spelling declares a name. A nested scope can shadow an
outer declaration as usual. In the same scope, the only permitted reuse of a
binding is a function definition produced by a `Unit` macro after a
prototype. The prototype can appear earlier in the same expansion.

The canonical return and parameter types, qualifiers, linkage, and any method
owner and member identity must match exactly. The definition reuses the
prototype's binding once. The compiler rejects a mismatch, a second
definition, or a collision with another kind of binding at the invocation.

In an identifier expression the spelling refers to an existing declaration
and retains its type. An unknown name is an error. Returning a bare `String`
in a position that accepts a name does not turn it into a name.

The compiler parses and types arguments before expanding a macro. It then
matches syntax, runs its `meta` calls, and binds the generated syntax.
Generated declarations become visible to following source only if expansion
succeeds; a failed expansion leaves no provisional symbols or bindings.
Expansion is limited to 64 nested applications and 10,000 applications per
translation unit; an identical recursive application is rejected immediately.
Templates without nested applications or definitions do not count toward the
unit limit if each hole occurs at most once.
Statements authored by a macro are attributed to the invocation site; captured
statements retain their original source locations.

Operators in a macro expansion use the same protocol dispatch as operators
written directly, including derived `==`, `!=`, and relational operations.

### Compile-time calls and operations

Use `$helper(...)` to run a `meta` function during translation. Inside a macro
body, `$name` as an argument passes the hole's exact AST, and the result is
inserted according to the recorded body position. A syntax `List` inserts
syntax, a scalar becomes an expression literal, a semantic `Type` `List` fills
a type slot, and a syntax sequence splices only at a sequence splice point,
where `@helper(...)` inserts it. `String`s are values, never source text to be
reparsed. In a percent literal, `$($helper(...))` reaches compile-time code;
see [percent literals](#percent-literals-quote-and-unquote).

```x2c
#include "meta.x"
macro Expression $line_here() => $x2c_invocation_line();

int main(void) {
  return $line_here() > 0 ? 0 : 1;
}
```

Compile-time code is written in x2c, and the compiler does not evaluate Lisp.
In code, `$(...)` is an [evaluated List](#evaluated-lists-and-maps), which is
an expression, so one written at file scope reports `an evaluated collection
is an expression, not a top-level form`. Ordinary `.x` modules
containing macros and `meta` functions use `#include`, and `.xlisp` files are
runtime assets that a [Lisp session](#runtime-lisp) loads.

Compile-time code is trusted. A `meta` function runs with the compiler user's
authority, including file operations; there is no sandbox. It may also
construct canonical AST `List`s directly; see
[macro-visible syntax](#macro-visible-syntax).

The compiler supplies these operations, declared as bodyless `meta`
prototypes in the optional module `lib/meta.x`:

```text
Code.type(syntax)
Code.value(literal)
Code.source_text(syntax)
Code.binding_spelling(syntax)
Code.name(function)
Code.native_signature(function)
Code.parameter(function, name)
Code.named_parameters(function)
Code.body(function)
Code.arguments(parameters)
Type.fields(type)
Type.layout(type)
Type.resolve(type)
Type.is_value(type)
Type.parts(type)
Type.parameters(type)
Type.return_type(type)
Type.element(type)
Type.members(type)
Type.resolve_member(type, name, call)
Type.tag_name(name)
Type.reverse_name(base, participant)
x2c_ident(spelling)
x2c_binding_fresh(role)
x2c_binding_for(key, role)
x2c_header_declarations(header_suffix)
x2c_embed_text(path)
x2c_invocation_file()
x2c_invocation_line()
x2c_invocation_column()
x2c_enclosing(what)
x2c_place(where, code)
x2c_diagnostic_fail(message, @notes)
x2c_diagnostic_fail_at(node, category, message, @notes)
x2c_diagnostic_error_at(node, category, message, @notes)
x2c_diagnostic_warn(message, @notes)
```

A macro body calls one with `$`, as in `$Code.type($value)` or
`@Code.body($function)`; a `meta` body that includes `meta.x` calls it
directly, because the whole body runs at compile time. The compiler evaluates
a project `meta` function's queries while the call waits; see
[Compiler queries](../guide/generating-code.md#what-the-compiler-answers).
An operation on captured code or a semantic type is a method of `Code` or
`Type`, spelled `Code.member` or `Type.member`. Any other supported operation
is spelled `x2c_<noun>_<verb>`. A name beginning `_x2c_` is a compiler
internal with no compatibility promise. `lib/meta.x` declares further `Code`
and `Type` methods not listed here, and a predicate method returns `int`, 1
or 0.

`Code.type` returns the canonical semantic `Type` for supported typed
syntax. During expansion, syntax a template left untyped is resolved where the
expansion stands, so a template's locals, casts, and method results report
their declared types. An `x2c_ident` name value and an untyped quotation are
resolved the same way, so `Code.type(x2c_ident("puts"))` is the type of the
function `puts`. The `Type` omits the storage class and the qualifiers of the
value itself. It keeps the qualifiers of what a pointer points at and of what
a function returns: a `const char *` local reports `(* const char)`, and
`Type.return_type` of a function that returns `const char *` reports the
same. A declaration written with the reported `Type` therefore accepts the
value it was read from.

`Code.binding_spelling` accepts a name hole's valid identifier `String` or
compiler-issued identifier and binding syntax, and returns its source spelling
without exposing the numeric identity. Unknown, malformed, and forged binding
identities are rejected.

`Code.source_text` returns the exact source spelling of one complete captured
macro argument or decorator target, including its interior whitespace,
comments, parentheses, newlines, and literal escapes. Imported macros still
read the caller's source, and syntax forwarded through another macro retains
where it was written. Constructed syntax, derived subtrees, name values, and
calls outside expansion are rejected.

`x2c_diagnostic_fail` reports a macro diagnostic at its source location with
`String` notes and does not return. Pass notes as separate arguments; omit
them for no notes, or splice an existing List with `@notes`.
`x2c_diagnostic_fail_at` reports at syntax the macro received, and
`x2c_diagnostic_error_at` reports there and
returns, failing the translation when it finishes.

`x2c_ident` accepts a `String` that is a valid identifier spelling and
returns a name value: checked identifier syntax that the compiler resolves
where the returned expression is bound.

`x2c_binding_fresh` returns a new binding. A macro can place its declaration
and reuse the binding in its result. `x2c_binding_for` returns the same
binding for repeated uses of a key in one unit, including references to
code placed once under `(unit-support KEY)`. Both take an identifier as the
role argument. The generated C spelling is numeric.

`x2c_invocation_file`, `x2c_invocation_line`, and `x2c_invocation_column`
return the caller's x2c source location while a macro body is expanding.
Lines and columns are one-based. For an included macro, they still give the
caller's location. For example, `$x2c_invocation_line()` produces an integer
expression for the invocation line.

Use `Code.name`, `Code.parameter`, and `Code.body` to inspect a function
captured by a decorator. The `name` method returns the free-function or
dotted method name as written. The `parameter` method resolves a named
parameter to bound identifier syntax. Apply `Code.type` to the result for its
canonical `Type`. The `body` method returns the sequence of block items for
an explicit `@` splice.

Pass a function definition or an expression that names a function to
`Code.native_signature`. It returns the function's `Func` signature in the
form accepted by `Func.new`, such as `((func ("Var")) "Var")`.

`Code.arguments` accepts a `(params ...)` node or a `List` of parameter nodes
and returns their bound identifier expressions.

`Code.named_parameters` accepts function or prototype syntax, a captured
identifier or binding, an `x2c_ident`, or a function name `String`. It
returns `((NAME TYPE) ...)` pairs in parameter order. Unnamed parameters and
`...` use `""` as their name. A `(void)` parameter list, an unknown target,
or a target other than a function yields `nil`.

None of these operations constructs or modifies a function.

`x2c_header_declarations` returns the collected declarations from included
files whose path matches `header_suffix` (either the full path or after a `/`
segment boundary), in deterministic `(KIND NAME TYPE)` order where `KIND` is
one of `<function>`, `<typedef>`, `<struct>`, `<union>`, `<enum>`,
`<enumerator>`, or `<variable>`. It returns `nil` when no matching header was
collected.

`Type.resolve_member` performs ordinary member lookup for a `Type` and
identifier `String`, as `.` does. It returns `(field ACCESS TYPE)` for a
field, `(method BINDING SIGNATURE)` for a method when `call` is nonzero,
`(ambiguous PACKAGE...)` when imported packages each provide the method, or
`nil`. A method's callee expression is `(expr SIGNATURE (ident BINDING))`;
callers supply arguments according to its function `Type`. It does not
search delegate fields.

`Type.fields` resolves a typedef or qualified `Type` to a complete struct
or union and returns its named fields in source order as `(("name"
DECLARED_TYPE) ...)`. Unnamed fields are omitted; incomplete and non-aggregate
`Type`s are rejected. Each declared `Type` retains pointer, array, qualifier,
and bitfield modifiers.

`Type.resolve` follows the ordinary typedef chain and returns its canonical
type representation. `Type.layout` returns the ordered field records of
that representation, including unnamed members and padding. Each record is
`(NAME DECLARED_TYPE)`; an unnamed field has an empty name. Use `fields` for
named-member access and `layout` when every declared field affects a decision.
`Type.parts` separates a semantic type into its declaration base and
declarator modifiers as `(BASE MODIFIERS)`. `Type.parameters` and
`Type.return_type` split a function type into its parameter types and its
result. `Type.element` returns a pointer or array element type, and
`Type.is_integral` and `Type.is_pointer`, from `lib/type.x`, classify a
type without resolving it.

`Type.protocol_member` returns the protocol callable selected for member
`name` of a type, or `nil` when none is available in the current function.

`Code.value` returns a captured constant's value: for a literal, a `String`,
a number, or a `Symbol`, according to the literal. A typed quotation such as
`$!String{ $text }` builds a literal from a value. A literal whose text the
parser has already consumed, such as a multi-line interpolated `%"..."`, is
rejected; read its spelling with `Code.source_text` instead.

`Type.members` returns an enum's members in source order as `(("NAME"
VALUE) ...)`. `VALUE` is one of these:

- `nil` when the enum member has no explicit initializer,
- the literal's exact spelling as a `String` when the initializer is one
  literal, including its base, suffix, and character quotes;
- otherwise the initializer's expression node, which a generator can splice
  or walk.

Test it with `value is String` when both kinds can occur. A non-enum `Type`
is rejected.

`x2c_diagnostic_warn` reports a macro warning at the invocation with `String`
notes and returns, so expansion continues.

`x2c_enclosing` returns the innermost construct of the requested kind that
surrounds the invocation. It returns `nil` if none exists and rejects any
kind other than the four below.

`<declarator>` selects the declarator whose initializer directly contains the
invocation. A block item inside that initializer, as in a statement
expression, hides the declarator. The result is a declaration with one
declarator, `(declare BASE (bindings (bind NAME MODIFIERS)))`. The storage
class stays in `BASE`. Use `Code.type` to read the declared type.

`<statement>` returns the origin anchor `(at N (seq))` of the enclosing block
item. Use `x2c_diagnostic_fail_at` with this anchor to report an error at
that item.

`<function>` returns the enclosing function definition with an empty body
`(seq)`. You can inspect the result with `Code.name`, `Code.parameter`, and
`Code.body`.

`<unit>` returns a `String` expression containing the unit's path.

`x2c_place` contributes code beyond the expansion's result and returns.
It applies under the expansion's semantic transaction, as the effects of a
code-value carrier do. Placed code that declares a name the result uses
takes it from `x2c_binding_fresh`. `where` is one of these Lists:

- `(after-statement)` places code after the initialized declarator that
  `x2c_enclosing` returns, or otherwise after the enclosing block item.
  Splitting the declaration keeps the declarators through that point together.
  The split preserves the shared inline type and the initialization order.
  The placing expansion's result must be that declarator's complete
  initializer, through parentheses and typed expression shells. Otherwise,
  or when the declarator is not an item of a block, as in a `for` header,
  the compiler reports `managed initializer requires a complete block-local
  initializer` at the block item. Code placed outside any block item is
  rejected.
- `(block-exit)` runs code on every transfer that leaves the enclosing
  block after that declarator or block item, as `defer CODE` placed there
  with `(after-statement)` runs, under the same rules.
- `(function-entry)` places code at the entry of the enclosing function
  definition, after its parameters and before its first statement, in
  placement order. It applies to a macro, which runs while the parser reads
  the body, and to a rewrite rule, which runs while the body lowers. Code a
  macro places from a lambda body enters the function that holds the
  lambda; code a rule places there enters the lambda's own function. Code
  placed outside any function is rejected.
- `(unit-support)` adds declarations among the unit's file-scope support
  code; `(unit-support KEY)` adds them only for the first placement under
  `KEY`. Such code takes the names it shares with each result from
  `x2c_binding_for`.
- `(unit-init)` adds statements to the `finish` area of the unit's
  initialization, and `(unit-init AREA)` to the `protocol`, `prepare`,
  `statics`, or `finish` area, which run in that order.

Any other `where` is rejected as an unknown placement.

`Type.is_value` recognizes numeric scalars and enums, Symbol, Var, Atom,
String, List, and their typedef aliases. Pointer-shaped runtime handles such
as Array are not classified as values by this operation. `Type.tag_name`
returns a round-tripping compact Symbol from the full type-name String and
the current owning source file, relative to the compiler root when applicable.
This keeps private types with the same spelling in different files distinct.
Descriptor registration still checks collisions and capacity; a compact tag
does not establish type equality.

`Type.reverse_name` returns the conventional reverse-converter spelling
for base and participant name Strings, using the protocol registry's package
naming rules. For example, base `"Var"` and a registered package participant
`"geometry__Point"` produce `"geometry__Var_point"`.

`x2c_embed_text` reads a regular text file exactly, returns its contents as a
compile-time `String`, and records its canonical path as a translation
dependency. It accepts either a `String` path, resolved relative to the file
containing the call, or complete captured `String`-literal syntax, resolved
relative to the caller file where the literal was written. Absolute paths
remain absolute. A zero-byte file is valid. Invalid paths, non-regular files,
read failures, embedded NUL bytes, and `String` size overflow are diagnosed.
Written as an expression, `$x2c_embed_text("notes.txt")` embeds the text as a
`String` literal.

### Sharing compile-time definitions

Keep runtime code and compile-time definitions in the same ordinary source
module:

<!-- ignore: the include names a file beside the sample. -->
```x2c,ignore
#include "geometry.x"
```

Nonstatic macros, decorators, keyword aliases, and meta functions become
available at the include line. They also reach files that include this one.
Each canonical include path contributes once per translation unit, including
when an include cycle reaches a file again.

Public inline bodies can use ordinary function signatures declared later in
an include cycle. If a declaration producer creates a required signature,
place that production before the include that needs it. Looking ahead does
not execute later declaration producers.

A definition marked `static` stays in its declaring source file. For example,
`static macro Expression $helper(...)` declares a private macro, and
`meta static int helper(int value)` declares a private meta function.

Definition order determines which macro or alias later source uses. Macro
bodies retain their definition-time syntax; free runtime names follow the
expansion-site rules under [macro hygiene](#hygiene-and-generated-names).

### `meta` functions

A function definition may be marked `meta`. The marker precedes the whole
declaration, ahead of any storage class:

```x2c
meta int poly(int n) => n * n + 3 * n + 1;
meta static String label(String stem, int n) => %"$stem-$n";

int main(void) {
  printf("%d %s\n", $poly(7), $label("item", 2));
  return 0;
}
```

```text
71 item-2
```

`meta` is contextual. It marks a function definition, a bodyless function
prototype, a native function definition, an initialized file-static value, or
a protocol adoption.
Everywhere else it is an ordinary identifier, including as a file-scope name,
an assignment target, and a struct field. Types need no marker: compile-time
code can use any type visible to the compiler.

A bodyless `meta` prototype such as `meta double sin(double);` lets
compile-time code call a native function linked into the compiler. The
prototype must match the function's signature exactly. A [native
module](../guide/meta-functions.md#native-modules) can supply a function the
compiler does not link. If neither supplies it, the compiler accepts the
prototype but reports an error at a compile-time call.

A `macro Unit` expansion can emit bodyless `meta` prototypes at file scope.
They register just like handwritten prototypes in ordinary collection,
interfaces, direct `$` calls, and project `meta` helpers.

Writing `meta native` before a function definition declares the same kind of
native function. The compiler builds the body only for the program. See
[native C functions](../guide/meta-functions.md#native-c-functions).

A `meta` protocol adoption, such as `meta protocol Iter(List);`, adopts the
protocol and declares each of that conformance's witnesses the way a bodyless
`meta` prototype would. Availability stays explicit for each conformance: a
protocol body cannot be marked, and a witness the compiler does not link is
not available.

Marking a function `meta` has three consequences.

- The function joins the project meta module. Before translation, the
  compiler emits the bodied `meta` functions the inputs reach through the
  ordinary backend, compiles them with the host C compiler (`--meta-cc`),
  and links them into one cached helper program. Each `$` call runs in
  that helper; see
  [How a meta function runs](../guide/meta-functions.md#how-a-meta-function-runs).
  It is callable during translation by `$name(args)` from an x2c body.
  Inside a `meta` body, `$f(x)`
  is an ordinary call of `f`, because the whole body runs at compile time.
- The function is also emitted as C and behaves as an ordinary function at run
  time, unless it reaches a compiler query or a source-template constructor,
  directly or through another meta function. Such a function has no runtime
  form and none is emitted for it.
- A call without `$` always calls the emitted function, even with constant
  arguments.

A dollar-prefixed function call requires compile-time evaluation. Each
argument is a constant, arithmetic over constants, captured macro syntax, or
another dollar call; any other expression, such as a program variable, is
diagnosed. Visible macros retain precedence over meta functions with the same
name. In a macro body, a captured hole passed directly to a `$` call passes
its code. The runtime expression is not evaluated.

A directly forwarded hole retains its declared capture kind, including
`Function`, and complete captures retain their source text and path context.
Inside a macro template, an explicit call can supply a type, generated name
or syntax sequence as well as an expression; the ordinary slot binder checks
the returned value for that position.

Inside meta bodies, Unit and Stmt source macros used in expression
positions construct deferred invocation Lists from computed arguments. Normal
binding expands them when inserted into a program. Expression macros expand
normally. See
[source templates](../guide/generating-code.md#source-templates-from-meta-functions).

A `meta` body is ordinary x2c compiled as C, so every construct the unit
can compile runs at compile time with its C meaning; see
[C objects during compilation](../guide/meta-functions.md#c-objects-during-compilation).
A body that lets the address of its own storage outlive the call is
rejected where the address leaves.

Meta functions may pass and return represented values such as wide integers,
floating values, Strings and collections during compile-time execution.
Explicit `$name(args)` insertion accepts numeric values with their native Var
family, computed strings as C string literals, Symbols, identifiers and
nonempty expression-code Lists. Arrays and Maps are reconstructed as fresh
runtime collections, including nested collections; cycles and shared mutable
collections are rejected. Callable values and compiler addresses cannot be
materialized directly. A dollar call can pass or return a struct by value
when its fields have compile-time data representations, including nested
structs and fixed-size arrays. Raw pointers, unions and standalone C `bool`
have no such dollar-call representation. See
[C objects during compilation](../guide/meta-functions.md#c-objects-during-compilation)
and [result insertion](../guide/meta-functions.md#results-compute-or-insert).

When a `meta` function reads a file-scope variable, it reads the compiled
group's own instance. The compiler initializes that instance from the same
source initializer as the program's separate instance.

A `meta static` value belongs to its provider's compiled group. The project
helper initializes it afresh for each translation unit. For mutable `meta
static` values, the helper runs the initializers when a compile-time call
first reaches the provider in that unit. Including a provider without using
it runs none of those initializers.

A `meta` body runs as native code, with these consequences:

- A `meta` function defined by a macro expansion or a `$` call is an
  error; one written in an ordinary `.x` file joins
  the project meta module.
- A project `meta` body receives compiler facts as arguments and can query
  the compiler while its helper call waits.
- A raise in a body is a diagnostic at the `$` call. A crash, exit, or
  stack overflow ends the helper and is reported at the call; the
  compiler continues. A call longer than `X2C_META_TIMEOUT` seconds (60 by
  default) is stopped.
- A body may use runtime [Lisp](#runtime-lisp) when it runs in the project
  helper, which links the full runtime. A native module the compiler loads
  receives the compiler's core runtime exports, which omit Lisp.

A nonstatic `meta` function in an included `.x` module is callable during
translation and has an ordinary runtime declaration. Its provider source
contains the runtime definition. Repeated includes contribute the public
declaration once.

See [Meta Functions](../guide/meta-functions.md) for the authoring guide.

### Compiler-supplied definitions

The operations in `lib/meta.x` are bodyless `meta` prototypes supplied by the
compiler itself. The builtin macros, such as `foreach`, `class`, `with`,
`$scope`, `$auto`, and `$lock`, are ordinary x2c source that the compiler
reads before each unit, and they behave like macros defined in source.

An included `meta` definition that has been edited, or that reaches an edited
definition, is compiled with the unit's group like any other. The
[compiler architecture](../internals/architecture.md#shallow-parse-and-global-environment-discovery)
describes how definition hashes detect that change.
`x2c_meta_definition_hashes()` returns a `Map` from the name of each function
or initialized file-static value the unit has defined so far to a String hash
of that definition's code tokens.

A run-time call to a `meta` function that reaches a compiler query or a
source-template constructor is diagnosed where it is written. The diagnostic
gives the function and the reason.

Compiler facilities load before a unit's own source. A unit cannot define a
macro in the reserved `x2c.*` or `lisp.*` namespace. The other prelude
macros, such as `$scope` and `$lock`, follow the ordinary definition rules,
so a later definition of the same name shadows one for later invocations.

### Macro-visible syntax

The [AST grammar](../internals/ast-grammar.md) catalogs canonical List forms,
fields, positions, and stage variants. Internal bound and lowered forms in
that chapter do not introduce additional source syntax.

Compile-time code operates on the canonical parsed, typed `List` AST used by
`--dump-ast`, with source `(at ID NODE)` wrappers removed. Tags and semantic
`Type`s remain `List`s. Binding records are visible so syntax can be preserved
and compared, but their numeric IDs are opaque and must not be forged. Use
`Code.binding_spelling` when text is required.

The compiler records source locations separately from AST values. Use
`Code.source_text` to read the original spelling. Even if a macro returns a
new `List`, the compiler retains the history of definitions, invocations,
imports, and generated code for diagnostics.

The returned syntax must fit its position as an expression, field,
enumerator, block item, or translation-unit item. A `meta` call that occupies
a whole expression statement can return either an expression or a statement.
This rule applies both in ordinary functions and in macro expansions, as in
`macro Stmt $same(Stmt $code) => $same_of($code);`. A `meta` call inside a
larger expression must supply an expression.

Inside a macro expansion, the compiler treats every `List` result as code.
Elsewhere it treats only expression nodes, macro applications, quotations,
and identifiers as code. Any other `List` remains a runtime value.

At translation-unit scope, the compiler retains protocol declarations, macro
definitions, preprocessor nodes, and other compile-time-only items and
applies their effects in source order. It rejects malformed forms and forms
invalid at that position.

A `meta` function can construct canonical AST `List`s directly, including
static declarations. The compiler accepts the same structure whether it comes
from the parser, a `Match` capture, a template, or a handwritten `%(...)`
literal. The compiler does not verify every type or binding annotation in a
constructed `List` or reject it because of its origin. Like C pointer
operations, this form of metaprogramming is unchecked. If you want the
compiler to construct the syntax, use literal templates and the contextual
`x2c_*` operations.

### Named types and declaration production

`NamedType` captures `NAME TYPE;` or the forward form `NAME;`. The name comes
first, with no equals sign. `{ FIELDS }` abbreviates a value struct; `{ FIELDS
} *` declares a pointer representation, with `struct` optional before the
braces. Qualifiers, fields, arrays, and pointers use the ordinary type and
declarator grammar. The name is reserved before its fields are parsed, and the
complete definition supplies its representation. A forward declaration does
not imply a pointer. Layout must be complete wherever the ordinary type rules
require it.

The captured form is `(named-type NAME TYPE)`, where NAME is a String and TYPE
is the complete canonical type syntax; a forward uses an empty TYPE. This form
is constructible by any macro or `meta` function. Binding it publishes the same
ordinary typedef and aggregate declarations as the captured source.

A `Declaration` macro or `NamedType` decorator produces its declarations
once; the retained result and the forms it may contain are described under
[declaration bundle rows](../internals/ast-grammar.md#declaration-bundle-rows).

### Checked foreign aliases

The reserved target macro `$x2c.foreign.alias` binds one top-level x2c
function name directly to an ABI-compatible C function:

```x2c
$x2c.foreign.alias(fclose)
inline int File.close(File file);
```

The target must be one fixed-arity function declaration without a body or
initializer, and the argument must be one direct C identifier. Static aliases
remain private; non-static aliases are published in the generated header like
any other declaration. The generated C uses `_Static_assert` and `_Generic` to
check the exact function-pointer type before defining the lowered x2c name as
the native name. Calls and address-taking therefore use the native function
itself; no wrapper object, thunk, argument mapping, or initializer is emitted.
Variadic aliases are rejected.

### Typed callback adapters

The reserved expression macro `$x2c.callback.adapt` adapts one direct function
to an explicitly named callback typedef:

```x2c
typedef String (*StringCallback)(Var);

static StringCallback array_string =
  $x2c.callback.adapt(StringCallback, Array.str);
```

The target must name a fixed, non-variadic function-pointer typedef. The
source must be a direct free-function or `Type.method` designator, not a
function-pointer variable, lambda, bound receiver, or conditional expression.
Target and source must have the same arity and exact non-`void` return type.
Parameters may be exact, or a target `Var` parameter may be extracted to the
pointer/typedef owner or `Symbol` required by the source. The adapter performs
no numeric or general coercion and does not insert, drop, reorder, or default
arguments.

The compiler emits one translation-unit-local, statically typed thunk for each
source/target pair and reuses it within that translation unit. The thunk has a
prototype before any file-scope initializer that references it, and no
incompatible function-pointer cast is emitted. The expression therefore suits
private descriptor tables and other fixed C callback positions.

## Classes, regions, and managed declarations

### Class declarations

The shipped `class` keyword aliases the `$class` NamedType decorator. See
[Classes and System Macros](../guide/system-macros.md#which-methods-does-a-class-supply)
for the complete default-method inventory, construction, and lifetime examples.
A class preserves its explicit representation and ordinary
typedef ancestry. It adds replaceable methods through declaration defaults.
An explicit `new` suppresses its generated constructor and init requirement.
Derived classes forward the nearest applicable constructor; variadic forwarding
requires an explicit constructor.

An aggregate class gets a generated `new` when it defines one of these
initializers:

- `void T.init(T &, ...)` for a value, which also accepts the existing `T *`
  receiver;
- `void T.init(T, ...)` or `int T.init(T, ...)` for a heap pointer.

The generated `new` takes the parameters that follow the receiver. It calls
`init` on zero-initialized storage. A heap class obtains this storage from
its replaceable `T.alloc`. If an `int` initializer returns zero, the
constructor releases the storage and returns NULL.

Without an explicit initializer, flat value fields give the class a
positional constructor in declaration order. Unnamed bitfield padding is
omitted. Non-flat aggregates and aggregates containing resources require
`init`.

The heap defaults allocate through Scope and supply a `free` method for early
release. It accepts NULL and calls `void T.drop(T)` first if the class
defines that method. The defaults otherwise assume no ownership of fields.

Scalar and derived aliases keep their ordinary Var representation. Boxing
preserves a heap object's identity. For an aggregate value, boxing makes a
Scope-owned copy and requires compatible equal and hash operations. The
compiler generates those operations for supported value fields.

`str` and `repr` are independently replaceable. Aggregate value str delegates
to repr; heap str prints identity. Generated repr traverses printable fields
and uses addresses for opaque pointers and fixed arrays. Repeated identities
on the active rendering path print their pointer form. Descriptor registration retains the
runtime's worker-start freeze rule. Overflow descriptors extend the compact
descriptor table's capacity.

### Allocation regions

`auto { ... }` opens an allocation region and closes it on every exit.
The same prefix can wrap a control statement, such as `auto for (...) ...`,
or a function definition, such as `auto int f(void) { ... }`. An
expression-bodied function can use the prefix too. Normal `return`, `break`,
`continue`, and error transfer retain their meaning.

Region `auto` opens one region around its following statement and defers its
close inside an inner block containing that statement. `auto` around a loop
creates one region; `auto` around its body creates one per iteration.

`auto (pointer)` evaluates the Scope-pointer expression once, selects that
allocation destination for the following statement or function body, and
restores the previous destination on exit. It pushes that destination and
uses the same inner-block placement for a deferred pop. The pop restores the
previous destination without releasing the selected Scope. The argument is
required: empty `auto()` is not accepted, and more than one argument is an
invocation error.

Region `auto` needs no per-source import and retains normal runtime
declaration requirements. It uses native syntax and adds ordinary blocks and
defers and no hidden loops. These forms use the region operations and cleanup
boundaries. `$scope()` and `$scope(pointer)` are the decorator spellings of these forms,
and the `$scope` decorator follows the ordinary macro collision rules. Variable
declaration `auto` and initializer `auto` keep their distinct meanings below.

### Managed declarations and initializers

For types that participate in `Cleanup`, the position of `auto` determines
which value the runtime cleans up at block exit.

- **Declaration** `auto T name = expression;` cleans up the value of
  `name` at block exit. Reassigning `name` changes which value the runtime
  will clean up.
- **Initializer** `T name = auto expression;` saves the initial value of
  `name`. The runtime cleans up that saved value even if the program
  later assigns a different value to `name`.

Neither form releases a value on reassignment. Returning or storing an
alias does not cancel cleanup.

Declaration `auto` permits a program to fill a `Scope` slot after declaring
it, or to clear a staging buffer after transferring ownership. In this
example, cleanup uses the value of `work` when the function returns.

```x2c
~int main(void) {
auto Scope work = NULL;
auto (&work) { Array items = []; items.push(1); }
~  return 0;
~}
```

**Type inference.** The declaration `auto name = expression;` infers the
type of `name` from the initializer. Cleanup follows the declaration rule.
Inference requires a single plain name and an initializer with a known
type other than `void`. The declared name cannot occur in its own inferred
initializer.

Arrays and functions decay to pointers. The compiler removes outer type
qualifiers, including those hidden by a typedef, and applies the qualifiers
in the declaration. It preserves pointee qualifiers and the typedef's
methods and participation in `Cleanup`. It does not promote integers.

For example, a typedef for a const pointer yields a mutable pointer
variable. With a pointer to const data, the data remains const.

**Initializer syntax.** An `auto` immediately after `=` applies to the
entire initializer. For example, `Buffer buffer = auto Buffer.new();` means
the same as `Buffer buffer = $auto(Buffer.new());`. The keyword cannot
appear within an operator expression or a call argument.

A declaration group cannot combine declaration `auto` with initializer
`auto` or `$auto`, even through a forwarding macro. The compiler also
rejects an argument to `$auto` that is itself an `$auto` expression or the
plain name of a local that an earlier `$auto` manages. Either would
register the same value for release twice.

**Cleanup.** The protocol `Cleanup(T)` declares `void T.cleanup(T)`. A
type can adopt the protocol explicitly or inherit participation through
ordinary typedef ancestry. For other types, including ordinary scalars and
pooled `String` and `List` values, both forms of `auto` and `$auto` leave the
value unchanged and register no cleanup. A raw pointer does not acquire
a cleanup operation merely because it points to heap storage.

Initializers run once each, in source order. Each successful initialization
registers its cleanup before the next initializer runs. This rule also
applies within a compound declaration.

**Macro expansion.** `$auto(value)` is an ordinary expression macro. It
calls `x2c_enclosing` to identify the declarator being initialized, uses
`x2c_place` to place a release after that declarator, and returns `value`
unchanged. Parentheses and forwarding macros are permitted provided the
result is the entire initializer.

Once the declaration is complete, the compiler checks that the macro
result is the entire initializer for that declarator. It then binds the
release, which requires automatic storage. For a type that participates in
`Cleanup`, the compiler saves the initialized value in a private const
local and defers a call to `cleanup` on that local. The declaration retains
its type, binding identity, initialization conversions, and enclosing scope.

**Where permitted.** A managed declaration requires an initializer and
must declare a local object in a function block. The inference rules apply
only to block locals. They do not provide full C23 declaration support.

Managed declarations cannot declare static, external, or thread-local
objects, fields, or parameters. The compiler also rejects these forms in a
`for` header, an assignment, a return statement, a call argument, or an
operand of an operator.
There is no runtime expression helper or cleanup at the end of an
expression.

### Type-owned initialization

A translation unit may define one top-level initializer with the exact
signature `void TYPE.initialize(void)`, where `TYPE` is a typedef name. The
compiler calls it lazily at every non-static function boundary and guards it so
direct or recursive calls still execute its body once. Static functions are
internal helpers. They trust a non-static entry point or the initializer that
called them and do not repeat the generated guard.

Compiler-owned literal and static-runtime initialization runs after the guard
is set and before the method body. This makes calls from the initializer back
into static helpers in the same translation unit safe. Translation units that
need only literal caching retain a private synthetic initializer.

If a unit defines its initializer only inside conditional groups, non-static
functions call a private synthetic initializer. The compiler repeats the
conditions in that synthetic initializer. Where the definition is present,
the synthetic initializer calls it. Otherwise it runs the compiler's
initialization code itself.

The compiler places the synthetic initializer before the unit's first
function. A `#define` or `#undef` between that function and the initializer
definition can change the conditions. If the conditions disagree at the two
positions, the initializer body may never run, or the generated C may call an
initializer the preprocessor omitted.

Other initialization statements and runtime-valued static assignments belong in
the method body. Eligible file-static percent literals use the generated
sequence described under
[Static initialization](#static-initialization).
Top-level decorators are rejected.

### Type-owned shutdown

A translation unit may likewise define one top-level shutdown function with the
exact signature `void TYPE.shutdown(void)`. The compiler registers it once
through `Scope.shutdown_hook` when that unit initializes. When the unit also
defines `TYPE.initialize`, that guarded function registers it after its
complete generated initialization sequence; otherwise the unit's private
synthetic initializer registers it.

Shutdown hooks run in reverse registration order. A type initializer that
acquires process-lifetime resources therefore registers its matching shutdown
only after acquisition succeeds. Calling `TYPE.shutdown` directly still passes
through the unit's initialization guard.

## Values and literals

The tagged value model specified here is introduced gradually in
[values and Var](../guide/values.md).

### Array and Map literals

In operand position, a bare `[` begins an `Array` literal. Its
comma-separated elements are ordinary x2c expressions, each converted to
`Var`, and a trailing comma is accepted:

```x2c
int n = 4;
Array values = [1, n * 10, "text", <sym>, [n]];
```

A `{` whose first entry is a Map entry begins a `Map` literal. An entry is
`KEY: VALUE`, or an `Entry` macro invocation. A key that is a bare identifier
is an `Atom`, with the same spelling rules as a bare collection `Atom`. Every
other key, and every value, is an ordinary x2c expression. Parenthesize an
expression key that is a single identifier:

```x2c
int n = 4;
String name = "ada";
Map ages = {ada: 36, grace: n + 41, "text": 1, <sym>: 2, (name): 3};
```

A Map entry is identified by its first `:` that is outside nested brackets
and is not part of a `?:` conditional. A brace without such an entry remains a
C initializer. Inside an initializer, a bracketed index followed by
`=`, `.`, or `[` remains a designator; any other bracket is an `Array`
literal. Both literals build a fresh object at each evaluation, as `%[]` and
`%{}` do, and a declared typed `Array` or `Map` family builds its own
representation. Nested `[...]` and `{...}` are evaluated literals of the same
kinds; nested `List` data is written `%(...)`.

Elements, keys, and values are evaluated once each, left to right in source
order, as in the percent forms below.

`[]` is a fresh empty `Array`. The empty brace `{}` is a fresh empty `Map` when
its destination is a `Map`, a `Var`, an alias of either, or a type that
converts from `Map`. The same rule applies to `Array`. For any other
destination, `{}` is the native zero initializer. An element or value of a bare
`[...]` or `{...}` literal is the exception: there `{}` is an empty `Map`, so
`[{}]` holds one Map. Outside a declaration initializer, a brace that remains
an initializer becomes a compound literal of its destination, as an argument, a
`return` value, an assignment, or a `?:` arm: `Map m = ready ? {} : NULL;`
builds a Map, `Var v = ready ? {} : NULL;` holds a Map when `ready`, and
`return {3, 4};` in a function returning a struct builds that struct. An
anonymous struct or union destination has no compound-literal spelling and is
rejected.

The percent forms `%[...]` and `%{...}` below keep their quoted grammar. The
bare forms differ only in evaluating elements, values, and non-identifier
keys.

### Evaluated Lists and Maps

In an expression position, `$(` begins an evaluated `List`:

<div class="reading-wide">

```text
evaluated-list := '$(' [ evaluated-item { ',' evaluated-item } [ ',' ] ] ')'
evaluated-item := assignment-expression | '@' identifier | '@(' expression ')'
```

</div>

Each assignment expression is one element, converted to `Var` and consed in
source order. A comma expression needs its own parentheses to be one element,
as in `$((prepare(), value), other)`. `$()` is the empty `List`, and a
trailing comma is accepted. Ordinary `Var` conversion, `List` canonicalization,
caching, and lifetime rules apply, and a value that `List` construction
rejects, such as a `void` call, is rejected here too. A `List`-valued element
stays one element. An `@name` or `@(expression)` item splices a `List`'s
elements, with the conversion rules of a quoted `List` splice. Ordinary parentheses
keep C grouping and call syntax whatever the destination type, so `(a, b)` is
never a `List`.

`${` begins an evaluated `Map`, in an expression position or as an element of
quoted collection data:

<div class="reading-wide">

```text
evaluated-map   := '${' [ evaluated-entry { ',' evaluated-entry } [ ',' ] ] '}'
evaluated-entry := assignment-expression ':' assignment-expression
```

</div>

The only difference from a bare `{...}` Map is that a bare identifier key is
evaluated. Entry macro rows, duplicate keys, typed destinations, and fresh
identity follow the bare Map's rules. Each key is evaluated before its value,
and entries are evaluated in source order. `${}` is always a fresh empty
`Map`, whatever its destination. A nested bare `{...}` inside keeps the natural
key rule.

```x2c
String key = "answer";
int n = 42;
Map natural = {key: n};       // key is the Atom key
Map quoted = %{key: n};       // key and n are Atoms
Map evaluated = ${key: n};    // key is the String "answer", value 42
Map symbol = ${<key>: n};     // an explicit Symbol key
List row = $(key, n, ${key: n});
```

In a quotation's code, `$(` is a computed hole instead; see
[holes that name an expression](../guide/generating-code.md#holes-that-name-an-expression).
`${key: value}` there is an evaluated `Map` in the generated code.

### Percent literals, quote, and unquote

In operand position, `%` followed by a literal delimiter is the quoting sigil.
The delimiter selects the literal grammar for the contents. Here, quoting
means a change of parser context. Some percent forms evaluate their contents.
Binary `%` remains the modulo operator, and `%!` remains the lambda-literal
prefix.

`%"` and `%[` open literals after any token. Modulo by a string literal
is invalid C, and `[` cannot begin an expression, so a cast may
precede these literals: `return (Path) %"$base/$name";` quotes. A cast may
precede a bare `[...]` Array literal as well: `(Var) [1, 2]`.

In `%(`, `%{`, `%<`, and `%!` after an operand, including a closing
parenthesis or brace, the `%` is the modulo operator, except where a statement
begins:

- after the parenthesized condition of `if`, `while`, `for`, or `switch`, so
  `if (dirty) %(git stash).job().run();` quotes;
- after the `}` of a compound statement or declaration body, so a `%(...)`
  statement may follow the closing brace of a `foreach` body.

A brace counts as a body when the token before its `{` is one of these:

- `;`, `:`, `{`, `}`, `]`, or an identifier;
- `else`, `do`, `try`, `finally`, or `defer`;
- a `)` that closes a control condition, a `match` subject, or a
  parenthesized list after an identifier, as in a function header,
  `foreach`, `with`, or a decorator.

A compound literal or initializer brace follows an operator or a cast, so `%`
after it stays modulo: `(int){9} %(4)` is `1`.

The tokenizer has no type information, so it cannot distinguish a cast from a
parenthesized operand. After any other `)`, `%(`, `%{`, and `%!` are modulo,
as in `(a) %(b)`. Parenthesize such a literal after a cast:
`(List) (%(echo done))`.

The collection and string literal forms are:

| Form | Static type | Element syntax |
| --- | --- | --- |
| `%(a b c)` | `List` | quoted values separated by whitespace |
| `%<a b c>` | `SymbolSet` | literal compact `Symbol`s in dense order |
| `%[a, b, c]` | `Array` | quoted values separated by commas |
| `%{a: b, c: d}` | `Map` | quoted key/value pairs |
| `%"text"` | `String` | quoted text plus unquote |

The static type in that table is the default. The declared target may instead
be one of the optional typed families: a packed `Array` from `typed-array.x`, a
packed `Map` from `typed-map.x`, or a typed cons chain from `typed-list.x`. The
literal then builds that representation directly, and an element that does not
convert raises `<no-convert>`. A null source stays null.

The empty forms are `%()`, `%<>`, `%[]`, `%{}`, and `%""`. Each `%[]` or
`%{}` evaluation creates a fresh allocated object that can be mutated
immediately; null is not an empty `Array` or `Map`.

Inside a `List`, `Array`, or `Map`, a bare spelling is a case-sensitive `Atom`.
It is a compact `Symbol` when `Symbol` encoding reproduces the spelling
exactly; otherwise it uses `<lsym>`. Consequently, `%(name)`, `%[name]`, and
the key in `%{name: 1}` hold the same value as an explicit `<name>`, and the
angles are redundant. Use angles when bare collection syntax would read the
text as another value, as in `<1>` for the `Symbol` `1` rather than the integer
`1`, or when compact `Symbol` representation is required. The empty `Symbol`
must likewise be written `<"">` because a bare `Atom` cannot be empty. An
angle spelling that does not fit is rejected instead of falling back to
`<lsym>`.

Integer, floating, signed numeric, and character literals retain their
concrete types. A signed integer token is one value, not C's unary minus: it
selects the first signed type among its suffix's choices that holds the
signed value, in any radix, so `%(-0x80000001)` is the `long` value
-2147483649 and `%(-2147483648)` is an `int`. A `u` suffix keeps the unsigned
type C would choose and its modular negation, so `%(-1u)` is the `unsigned`
value 4294967295.

#### Interpolation

In a quoted collection, `$name` inserts the value of an identifier. Use
`$(expression)` for any x2c expression, including a call, member or index
expression, operator, cast, compound literal, `NULL`, enum constant, or comma
expression. To splice the elements of a `List` into a surrounding `List`, use
`@name` or `@(expression)`. Arrays and Maps have no splice form. The
identifier forms abbreviate the parenthesized forms.

Inside `%()`, `%[]`, `%{}`, and `%""`, the `$` sigil switches from the
literal grammar to x2c for one expression. After the converted result is
inserted, parsing resumes in the literal grammar. In `%()`, `@` makes the
same switch and splices the elements of the resulting `List`.

Each inserted or spliced expression in one literal runs once, from left to
right. Ordinary function arguments retain C's unspecified evaluation order.
An opening `${` in quoted collection data begins an evaluated Map. In String
text an unescaped `${` is an error.

A collection converts an inserted value to the representation the literal
requires. Under the ordinary conversion rules, `String` insertion accepts
`String`, `Symbol`, declared converters, `Var`, its aliases, and supported
numeric values.

A rewrite rule for `String.join` applies to calls you write, even inside a
`$` insertion. It does not apply to the join the compiler generates for
`%""`. See [collections](../guide/collections.md) for examples.

The parentheses are part of the unquote and contain one complete x2c expression,
including nested calls, indexing, casts, assignments, conditionals, comma
expressions, and nested literals. In a collection, `$name(...)` instead inserts
`$name` and then reads `(...)` as a nested symbolic `List`. In `%""`, the
parentheses after `$name` are text. A runtime call in any quoted form is
therefore `$(name(...))`. In `%""` and in a quoted `"..."` element, `$$` and
`\$` each produce one literal `$`: `%"a$$"` is `a$`.

Nested `(...)`, `[...]`, and `{...}` remain quoted `List`, `Array`, and `Map`
data, and nested `"..."` selects the x2c `String` grammar with its interpolation
and escape rules. None repeats the `%` sigil, because a bare `%` inside quoted
collection data is an `Atom`: `%(k %"txt")` reads as the three elements `k`,
`%`, and `"txt"`. `$("text")` instead inserts an ordinary C string expression.
Unescaped comma, colon, `]`, and `}` terminate collection Atoms; backslash
escaping or angle syntax expresses those bytes as data. `%<...>` accepts
literal `Symbol`s only and permits no interpolation or splicing.

Inside a quoted collection, `$($helper(...))` first unquotes into x2c and
then makes a compile-time call. `$name(...)` remains a macro invocation or
`meta` call in x2c, and a `$(...)` there is an evaluated List. These parser
contexts do not change Lisp `quote` or
`quasiquote`.

#### Lisp quote forms

For `List`s that will be evaluated as Lisp, `'`, `` ` ``, `,`, and `,@` are the
short forms of `quote`, `quasiquote`, `unquote`, and `unquote-splicing`. Each
wraps the one element that follows it, wherever it appears, so `%(...)` and
the Lisp reader construct the same `List` data from the same text. Reader
punctuation also ends a bare `Atom`: `%(a,b)` is `a` followed by
`(unquote b)`. These spellings do not replace x2c's `$` and `@`: those still
insert or splice x2c values while the `List` itself is being constructed.
A `@` followed by whitespace, `)`, or `=` is ordinary `@` or `@=`
atom data. `%(op @ a b)` remains a List of atoms; it does not authorize
matrix operator syntax.

#### Symbol sets

`%<...>` is an immutable ordered `SymbolSet`. An unescaped `>` closes the
literal unless it belongs to a quoted or angle-form member. For example,
`%<">" ">=" ">>">` contains three operator Symbols. After an operand,
`x %<foo>` means modulo by `<foo>`; `%<` opens a set where an operand begins.
Bare entries are compact `Symbol`s rather than `Atom`s, and their source
positions are their numeric
indexes. Entries must be literal spellings; interpolation, splicing, and
runtime expressions are not accepted. Every entry must survive compact `Symbol`
encoding exactly. Duplicate encoded `Symbol`s are a
compile-time error. `SymbolSet.index` returns the source-order index or `-1`,
`contains` tests membership, `getindex` performs the reverse mapping, and the
`Iter` protocol traverses members in source order. The compiler emits the
perfect hash and ordered membership table as static bytes, with no runtime
construction or allocation.

### String escapes

Percent strings are byte strings: they may span physical lines and their
`\x`, `\u`, and `\U` escapes consume one or two hexadecimal digits and
produce one byte, so `%"\u4142"` is `A42`.
Ordinary C string and character literals instead follow C escape widths,
including exactly four digits for `\u`, eight for `\U`, and one or more for
`\x`; an unescaped newline does not continue an ordinary C literal.

Adjacent ordinary C string literals form one expression even across comments
or newlines. Each literal keeps its own escape boundaries. For example,
`"\x41" "B"` contains `A` followed by `B`.

The result has the ordinary C string type. It converts to `String` where
required, including when the destination is a `class` or `typedef` alias of
`String` such as `class Path String;`.

If a method has no `char *` definition, a literal receiver converts to
`String` first. For example, `"hello".len()` is `5`. A `foreach` loop
iterates the literal as a `String`, and a raise detail accepts it as an
immutable `String`.

In those three positions, the compiler also recognizes a parenthesized
literal, a `?:` with two literal arms, or an object-like macro defined as a
string literal, such as `#define NAME "x"`. Both `(ready ? "on" :
"off").len()` and `NAME.len()` work. A macro name qualifies only while every
definition is a string literal and no `#undef` has removed it.

When one arm of `?:` is a `String` and the other is a C string literal,
the compiler retains the `String` type, including a typedef alias, in
either order. Using the result as a `String` or boxing it as a `Var`
converts the literal. For example, `(ready ? name : "abc").len()` returns
`3` when `ready` is false. A native pointer destination keeps the C
literal. In `const char *p = name ? name : "";`, the fallback is a
non-null pointer to an empty C string.

A name next to a literal participates in concatenation if it qualifies as
such a macro or if the unit cannot resolve it. This permits header macros
such as `PRId64` in `printf("%" PRId64 "\n", count)`. Concatenation does not
apply to percent strings or change quoted collection syntax.

### Literal caching

Immutable literal construction is cached for the process lifetime. This
includes an ordinary C string literal when its context promotes it to `String`,
as in `String name = "x2c";`; a dynamic `char *` or `char[]` value still
converts when the expression is evaluated. The ordinary literal keeps its exact
C escape spelling and decoding, and does not acquire percent-string escape
rules.

Cached `String`s, boxed `Var` values, and canonical `List` graphs are
allocated eagerly during translation-unit initialization and retained for the
process lifetime. A cached literal in a public inline function uses private
storage in each C translation unit that includes the generated header;
canonicalizers still make equal `String` and `List` values share their value
identity. A guarded call on the inline entry is the fallback on hosts where
eager constructors do not run. Therefore, an allocation failure for a cached
literal can occur before `main` runs.

Caching does not change the other identity rules: `List`s and non-empty
`String`s are canonical when constructed through their canonicalizers; `Array`s
and `Map`s are mutable identity-bearing objects and are constructed at each
evaluation. Non-empty `Array` and `Map` literals use counted construction.

### Static initialization

File-static `String`, `List`, `Array`, and `Map` declarations may use their
percent literals directly. A file-static `Var` may likewise use one of those
literal values:

```x2c
static String child = %"$root/child";
static String root = %"root";
static List names = %($root $child);
static Var literal_index = %{root: $root, child: $child};
```

The compiler leaves each C declaration zero-initialized and moves its
runtime assignment into the translation unit's guarded initializer. Literal
caches run first, followed by the assignments in dependency order; a
declaration may therefore depend on a later file-static declaration.
Independent assignments retain source order. Every object referenced by one
of these initializers must itself be file-static, and a dependency cycle is a
compile-time error. Native initializer operands expand at the original source
position: later macro definitions do not change them, `__COUNTER__` keeps
source order, and explicit inline tags remain visible at file scope. Native
macro invocations retain their normal stringizing and token-pasting rules.
Tags hidden inside an opaque native macro remain subject to native C scope.

A function-local `static` with a runtime initializer is initialized on first
use, when control reaches its declaration. This applies to aggregates
containing `String` or `Var` values, function calls, and values supplied by
function arguments.

Concurrent calls wait until the initializing call publishes the complete
object. If initialization raises an Error, a later call retries. The retry
does not undo earlier side effects. Recursive initialization, including a
cycle between initializing threads, raises `bad-state`.

Each thread initializes its own `static threaded` objects under the same
rules. Native constant initializers retain C static storage. A function name,
including the result of `$x2c.callback.adapt`, is constant.

Runtime-initialized local objects preserve their declared type, qualifiers,
array shape, and address across calls. Their storage lasts until process
shutdown, or thread teardown for `threaded` objects. This storage does not
extend the lifetime of values it refers to: an initializer allocating a Map
inside a temporary Scope still gives that Map the ordinary Scope lifetime.
Use an owner that outlives every use of the stored value. Failed initialization
retains the reserved address; the next attempt starts with zeroed storage.
Only successful initialization publishes the value, and retry does not change
referent ownership.

A `goto` or switch dispatch cannot bypass a runtime static declaration and
enter its remaining block. Put the declaration before the switch, or put it
inside a case's own block. A nested switch reached after initialization is
valid.

Native macro calls can be runtime initializers. A bare unknown native macro
name, however, retains native C initializer rules: its expansion may be either
a constant or a call, which x2c does not inspect. Use an explicit function call
when a runtime expansion needs first-use initialization. Native macro bodies
also cannot name a lowered local object implicitly; pass the object as a macro
argument so its ordinary bound expression is preserved.

### Symbols

`<name>` and `<"punctuated name">` produce a 64-bit immediate `Symbol`.
`Symbol`s are encoded, not allocated or entered in an intern table.

The encoding is selected from the payload:

- the restricted 5-bit alphabet preserves at most ten characters;
- the general 7-bit encoding preserves at most seven characters.

A source literal is accepted only when decoding the encoded value reproduces
its exact spelling. Case folding, `_`/`-` folding, and truncation are compile
errors in literals. `Symbol.new` remains the runtime encoding API and
truncates or normalizes dynamic input to the selected capacity.
`Symbol.try_new` instead reports whether dynamic input has an exact compact
representation and leaves its output untouched when it does not. Equality
compares the encoded value.

`Symbol`s also name outcomes and states. For example, `Lisp.read` returns
`<value>` or `<eof>`. It raises `<incomplete>` or `<malformed>`. `Error`
causes such as `<bad-sig>`, `<no-symbol>`, `<bad-arity>`, `<bad-types>`, and
`<bad-result>` are `Symbol`s too. Numeric enums remain appropriate when their
values are indexes, packed fields, arithmetic inputs, or external numeric
encodings.

For Lisp input, `<incomplete>` means more source can complete the current form:
an open list, string, block comment, or symbol literal, a reader prefix without
its form, or an escape cut off by end of input. `<malformed>` means the bytes
already prove the form invalid, such as a bad escape, raw string newline,
malformed number, invalid closed symbol literal, or stray closing parenthesis.
On either failure, `Lisp.read` leaves its cursor at the start of the form.

### Atoms

`Atom` is the canonical exact-name type used by `List` literals and Lisp. It is
`Var`-shaped and has two representations:

- an immediate compact `<symbol>` when encoding and decoding reproduces the
  exact spelling bytes;
- a private `<lsym>` whose payload is the canonical `String` pointer otherwise.

`Atom.intern` is the only function that maps a spelling to a representation.
Repeated construction of one spelling has identical `Var` bits. Two `Atom`s
are equal exactly when their `Var` bits are equal. `Atom.str` returns the
exact bytes, and `Atom` representation escapes delimiters, numeric-looking
prefixes, comment openers, whitespace, controls, and backslashes so both `%()`
and `Lisp.read` recover the same value.

Long `Atom`s follow the canonical `String` pool lifetime, which is described in
[scopes and lifetime](../guide/memory.md). Promoting a `List` also promotes
long `Atom` payloads contained in it; a standalone long `Atom` that must escape
a child `String` pool can promote its `Atom.str` before that pool is released.

For a side-by-side introduction to the two types, see
[symbols and atoms](../guide/symbols.md).

### `Var`, Null, and `void`

`Var` is the tagged value used by heterogeneous collections and generic
runtime APIs. Supported native source types round-trip through their matching
`Var` tags. `long`, `unsigned long`, `long long`,
`unsigned long long`, and `long double` use immutable scope-owned boxes while
`Var` itself remains eight bytes. Their tags are `<long>`, `<ulong>`,
`<llong>`, `<ullong>`, and `<ldouble>` respectively; the runtime derives their
widths from those C types. Explicit `i48/u48` tags complete the numeric family
set. The same names with `*` or `**` identify their pointer families.

Raw `Null` is the all-zero `Var`. Boxing a typed empty `String` or `nil` of
type `List` preserves the type tag. Empty `Array`s and `Map`s still require
allocated objects. Boxing a null pointer with either tag violates the
representation invariant. The runtime rejects malformed representations,
including null wide boxes and null `Array` or `Map` values. Every nonnull
pointer must refer to a live object established by its constructor.

The all-ones value `void` serves as a terminal marker or tombstone. The
status-bearing `Iter` and `Map` APIs report success separately from the
payload. The simpler calls `Iter.next`, `Map.get`, and `Map.del` return
`void` for exhaustion or absence.

Collection construction, `Array.push`, and `Map.set` reject `void`.
Collections can store raw `Null`.

Lowercase `void` is contextual. In a type position it retains C's no-result
type, including function returns, `(void)` parameter lists, `void *`, casts,
and `sizeof(void)`. In an expression position it is a `Var` literal for the
all-ones sentinel. Parentheses do not change that distinction: `(void)` is a
parenthesized sentinel expression when it stands alone, while `(void) call()`
and `(void *) pointer` are casts because an operand follows the complete type.

Two sentinel operands compare equal with `==` and identical with `===`;
`!=` and `!==` are their exact inverses. A sentinel and any ordinary value
compare unequal. `Var.equal`, `Var.fallback_equal`, `Var.same`, and the four
equality and identity operations accepted by `Var.binary` follow those rules.
`Var.str`, `Var.repr`, `Var.write_str`, and `Var.write_repr` all render the
sentinel as lowercase `void`.

Hashing, ordering, truthiness, iteration, conversion, arithmetic, compound
updates, and increment or decrement raise `<void-op>` when they receive it.

### Membership with `in`

The contextual `in` operator tests membership in a collection. It is the
operator spelling of the receiver's `contains` member, selected through the
`Var(T)` protocol, and it compiles to that same call:

```x2c
Map ages = {ada: 36};
List names = %(ada grace);
Array counts = [1, 2, 3];
String text = "hello";

int keyed = <ada> in ages;
int element = <grace> in names;
int value = 2 in counts;
int substring = "ell" in text;
```

A `Map` tests its keys, a `List` or `Array` its elements, and a `String` a
substring. The left operand converts to the member's parameter type, so a
`Var` holding the key works as well as a literal. A receiver whose type does
not implement a `contains` member is rejected with
`operator 'in' requires an implemented contains member`. The member comes
from a protocol the receiver adopts: `Var(T)` declares one, and the
one-member `Contains(T)` protocol gives membership to a type that holds
members without boxing them, as `SymbolSet` does. There is no `not in`
spelling; write `!(name in ages)`.

`in` is a keyword only between two operands, so `struct buffer *in` and
`int in = 0` remain ordinary names.

### Exact Var-tag tests with `is` and `is not`

The contextual `is` operator tests a `Var` value against a source type or an
exact tag `Symbol`. Add `not` after `is` to invert the result without wrapping
the test in `!()`:

```x2c
Var value = 42;

int integer = value is int;
int byte = value is u8;
int sequence = value is List;
int exact = value is <i32>;
int pointer = value is (Var *);
int absent = value is void;
int not_byte = value is not u8;
int present = value is not void;
```

The left operand must have static type `Var` or a file-scope alias of `Var`.
The result is `int`. The operator has relational precedence, and its left
operand is evaluated exactly once. A `Symbol` expression on the right is also
evaluated exactly once. A type selector is compile-time syntax and is not
evaluated. `is not` has the same precedence and evaluation rules, then
logically negates the exact-tag result. `is` and `not` remain ordinary
identifiers in all other positions, so variables named `is` or `not` and
calls such as `value.is(<i32>)` keep their meaning.

The test compares exact `Var` tags. It does not test numeric convertibility,
protocol ancestry, or C type identity. Qualifiers and aliases are resolved to
the tag family used by boxing, which means source types that share one tag
cannot be distinguished. For example, `char` and `signed char` both select
`<i8>`, while `int`, `int32_t`, and `i32` all select `<i32>`.

The right operand may be either a type or a `Symbol` expression. Accepted types
include a supported scalar or system numeric typedef, a builtin runtime type
such as `String`, `List`, `Symbol`, or `Var`, a visible type with a declared
`protocol Var(T)` conversion, or a package-qualified form of one of those
types. Supported pointer and double-pointer types are also accepted, but
declarator-shaped types must be parenthesized:

```x2c
static int pointer_tags(void) {
  int number = 0;
  int *pointer = &number;
  int **double_pointer = &pointer;
  Var pointer_value = pointer;
  Var double_pointer_value = double_pointer;
  return pointer_value is (int *) &&
         double_pointer_value is (int **);
}
```

If a pointer selector omits its parentheses, the compiler rejects it and shows
the parenthesized spelling. `Array`s, function types, unsupported pointer
depths, unknown types,
and aggregates without a `Var(T)` adoption have no tag to select and are
rejected. Enum selectors are rejected because enum values box as the shared
`<i32>` family and retain no nominal enum identity.

A literal or computed `Symbol` is used directly as the exact tag selector:

```x2c
Var value = 42;
Symbol wanted = <i32>;

int literal = value is <i32>;
int computed = value is wanted;
```

An unregistered `Symbol` cannot match a valid `Var` tag, so the result is
false. No other expression type is accepted on the right: numeric, pointer,
object, and `Var`-valued expressions do not stand for types.

Lowercase `void` is the only selector that is both a type spelling and a
value. It tests the all-ones absence sentinel through `Var.is_void`: `void is
void` is true, while the sentinel does not match any ordinary tag or type. Raw
`Null` has the pointer-family `<p48>` tag, so it matches `(void *)` and does
not match `void`; there is no `Null` selector.

A `Type` hole or a `Symbol`-valued `Expr` hole in an `Expression` macro may
occupy the selector position. An expanded type is resolved in the invocation
context, including pointer types:

```x2c
macro Expression $has_type(Expr $value, Type $T) => $value is $T;
macro Expression $has_tag(Expr $value, Expr $tag) => $value is $tag;

static int has_pointer_type(void) {
  int number = 0;
  int *pointer = &number;
  Var value = pointer;
  return $has_type(value, int *) && $has_tag(value, <i32*>);
}
```

### Dynamic numeric conversion

The public numeric conversion domain contains all 15 `Var` families: `i8/u8`,
`i16/u16`, `i32/u32`, `i48/u48`, `long/ulong`, `llong/ullong`, and
`f32/f64/ldouble`. `Var.convert(value, tag)` returns the converted value and
raises the specific `Error` cause when no conversion exists, the target is
invalid, the value is out of range, or the `Var` encoding is invalid.
Compiler-inserted `Var`-to-native numeric conversion applies the same rules.
A narrow target converts through that function and the target extractor; the
five wide targets use the site-carrying readers `Var.long_at`,
`Var.ulong_at`, `Var.long_long_at`, `Var.ulong_long_at`, and
`Var.long_double_at`, which allocate nothing. The scalar-named readers
`Var.int`, `Var.double`, and their siblings apply the same rules directly. A
matching tag reads its payload, and any other numeric tag converts through
`Var.convert`. The raw payload readers `Var.integer` and `Var.floating` and
the wide `*_value` functions remain exact low-level decoders.

Integer-to-integer conversion never uses a floating intermediary. It retains
the destination-width low bits; signed destinations interpret those bits as
two's-complement. Floating-to-integer conversion truncates toward zero when the
truncated result is representable. NaN, infinities, and out-of-range results
report `<conv-range>`. Integer-to-floating and floating
narrowing use normal host floating-point behavior.

These numeric rules do not define conversions between nonnumeric tags.
`String`, `Symbol`, collection, pointer, and custom-object values use their
declared conversions. Numeric-to-`String` interpolation boxes through the
verified numeric tags and renders with `Var.str`. A structurally valid
nonnumeric `Var` may convert to its own tag unchanged; conversions to other
tags must be defined separately.

To pass a `Var` as a variadic argument, supply the format as a single direct
static literal. This rule applies to `printf`, `fprintf`, `sprintf`,
`snprintf`, `String.printf`, `File.printf`, and `Buffer.printf`. You can
extend this family with a rewrite rule for a function such as a project
logger.

For numeric specifiers the compiler uses `Var.convert` to obtain the required
promoted C type. For `%s` it uses `Var.str`. Automatic conversion covers
numeric conversions, `%c`, `%s`, `*` width and precision, and the `hh`, `h`,
`l`, `ll`, and `L` modifiers. Supply explicit native arguments for other
modifiers, pointer and count conversions, wide strings and characters, and
positional formats.

With a static format, `%s` treats a `String` as nonnull text, including a
`String` returned by `Var.str`. An empty `String` prints nothing. Passing a
`List`, `Array`, `Map`, or `Symbol` directly to `%s` is an error. Pass the
result of `.str()` or `.repr()`.

### Dynamic truthiness and binary operators

When a condition has static type `Var` or a file-scope alias of `Var`, the
compiler applies the `Var.truth` base member in `if`, `while`, `do`, classic
`for`, `?:`, and unary `!`. A static protocol participant uses its eligible
`truth` member: an implementation, native alias, or base default. The compiler
applies the member independently to operands of `&&` and `||`, leaving C's
short-circuit evaluation intact.

Truthiness is false for numeric or `Symbol` zero, `Null` and null pointers,
canonical empty `String`/`List`, and empty `Array`, `Map`, `Block`, `Bytes`, or
`Buffer` values. It is true for nonzero values, NaN, infinities, nonempty
containers, and other nonnull objects. A nonnull `Iter` is true even when
exhausted; the test does not probe its producer.

If either operand of `+`, `-`, `*`, `/`, `%`, `<<`, `>>`, `&`, `^`, or
`|` has static `Var` identity and the other operand is `Var` or statically numeric,
both operands convert to `Var` and the result is `Var`. A nonnumeric operand is
rejected at compile time if its type is known statically, or at runtime if it
is held in a `Var`. Native-only expressions remain native C. Integer operations
promote their operands to a common integer type. Arithmetic and left shift
retain the low bits that fit that type; signed results interpret those bits as
two's-complement. Signed right shift fills the sign bits. A negative shift
count or a count at least the promoted left width fails, as does integer
division or remainder by zero. `String`-tagged `Var` values additionally accept
`+` with a `String` or raw C string operand. The result is a canonical
`String`; no other runtime tag is stringified implicitly.

Floating operands support `+`, `-`, `*`, and `/` in the widest participating
floating family. Host floating behavior includes infinities or NaN from
floating division by zero. Remainder, shifts, and bitwise operators reject a
floating operand. Direct `Var` lvalues support prefix and postfix `++`/`--`;
prefix returns the updated `Var` and postfix returns its original value. Unary
`-` uses an eligible `neg` protocol member for a static participant or the
`Var` base member for a dynamic value. Comparisons dispatch separately.
For a static participant, `==`/`!=` use an eligible `equal` member,
relational punctuation derives from `compare`, and `===`/`!==` remain
unconditional identity tests. Eligible means implemented, native, or a base
default. When the operands of a protocol operator are two different typedef
names that share an ancestor, such as an alias of `String` and a `String`, or
two aliases of `String`, the operator uses the eligible member of their
nearest shared ancestor. Equality, identity, and total ordering do not become
binary-arithmetic operations.

If either operand of a comparison is a `Var`, both convert to `Var`. Two
numeric `Var`s compare as their native C values would after the usual
arithmetic conversions. For example, `3 == 3L` and `-1 == 4294967295u` are
true, but `-1 < 1u` is false. A NaN is unequal to and unordered with every
value. For other `Var` operands, the compiler uses `Var.equal` for equality
and `Var.compare` for ordering.

The `===` operator compares the bits of its `Var` operands. Two numbers are
identical only if their types and bits match. Thus `NaN === NaN` is true and
`+0.0 === -0.0` is false.

The choice of comparison matters when searching a collection. A `Map`
compares keys with `Var.equal`, and sorting uses `Var.compare`. Both
distinguish numeric types. `List.unique` uses the same comparison as `Map`
keys.

Searches in a `List` or `Array` use `==`. If you search for `1.0` or `1L`,
the operations `index`, `contains`, `in`, and `Array.count` match an element
`1`. Likewise, `List.assoc` matches a key `1`.

For `==`, `!=`, `<`, `>`, `<=`, and `>=`, a C string literal opposite an
operand of static type `String`, or an alias reaching `String`, converts to
that type before ordinary protocol comparison. This applies in either operand
order, through parentheses around the literal, and to a `?:` whose arms are
both literals. Other C pointer expressions, including variables and casts,
retain their native comparison behavior. `===` and `!==` do not perform this literal conversion.

For `+`, when each operand is a `String`, an alias reaching `String`, a
`char` array, a `char *`, or a `const char *`, both convert to `String` and
the result is the `String` that `String.add` returns, so `path + ".o"`
concatenates.

A program's rewrite rule for an operator is tried before the built-in dynamic
operation; a rule whose pattern names a `Var` typedef such as `Money` receives
only those operands. Rules also match native prefix and postfix operators
and assignments to variables or fields. See
[Rewriting statements and operators](../guide/generating-code.md#rewriting-statements-and-operators).

Direct runtime calls to `Var.binary` additionally accept comparisons and eager
`&&`/`||`. The compiler does not use that eager logical path. It converts each
`Var` operand at its original C short-circuit position.

### Dynamic compound assignment

Native-only compound assignment remains native C. If a numeric compound
assignment involves `Var`, the compiler takes the address of an addressable
lvalue once. The runtime loads its current value, performs the dynamic
operation, converts the result to the declared target family, and stores once
only after every step succeeds. The expression result is that converted value.
A failed conversion, divide, remainder, or shift leaves the target unchanged.

This rule covers native scalar numeric and `Var` lvalues, including C indexing
and member access. The compiler selects a typed adapter from the resolved
storage family; plain `char` and `signed char` remain distinct storage types
even though both box as `<i8>`. Enum and bitfield targets are excluded.

`String`-tagged `Var` values accept `+=` with `String` or raw C string
operands. Native `String` lvalues accept the same `+=` spelling as
concatenate-and-rebind. Concatenation finishes before the binding is changed.

`Array` and `Map` elements support all ten numeric compound operators and
prefix/postfix `++`/`--`. The runtime performs the element read, operation,
stored-tag conversion, and write in one call. A missing `Map` key or
out-of-range `Array` index fails without insertion, growth, or mutation.
Numeric `+=` is the `Map` exception. A missing destination key is inserted with
the right-hand side as its initial value, as though the prior value were
numeric zero, and the inserted value keeps the right-hand side's numeric tag.
The read, modify, and write happen in one call; that is not a thread-safety
guarantee.

Additive initialization does not make `void` numeric. A missing or `void`
right-hand side still fails, as do nonnumeric `+=` and every other compound
operator when the destination key is absent. Successful insertion is a
structural `Map` change and may invalidate outstanding traversal state.

A direct, optionally parenthesized `Array` or `Map` indexed right-hand side
uses one typed cross-container helper. The source value is captured before the
destination is committed, including same-container and same-slot cases. A cast
or larger expression reads the source and then performs one destination update.
Each base, selector, and value expression is evaluated once, and C's operand
evaluation order remains unchanged.

Dynamic conversion, operators, and updates do not have parallel error-code
APIs. A failure raises its specific cause through the ambient `Error` channel.
Each of these causes is a shared cause, so it never returns to the operation.
Only a matching filtered `catch` receives it, and an interrupted update leaves
its target unchanged.

The `try_*` prefix remains for status results whose payload alone cannot
represent every successful result. Examples include `Map.try_get` for
presence, `Iter.try_next` for exhaustion, `String.try_long` for parse success,
and match/search operations for no-match. Those integer results indicate whether
a result exists or an operation applies. Failure causes still go through the
ambient `Error` channel.

## Indexing and slicing

Native C arrays and pointers retain C indexing. `Array`, `List`, `String`, and
`Map` also define indexed access.

A typedef of one of these four collections inherits its bracket reads. A
`getindex` method on the alias, or on the nearest typedef parent that declares
one, takes precedence over the inherited getter. A typedef of an ordinary C pointer keeps native indexing unless it
defines its own `getindex` method. Indexed writes and updates continue to use
the collection's mutation operations; a read override does not replace them.

- `Array`, `List`, and `String` accept negative indices.
- An `Array`, `List`, or `String` index is an `int`; a wider value is
  outside the supported domain and converts as any `Var`-to-`int`
  conversion does.
- Slice bounds and steps share that `int` domain; a wider value is
  truncated, so a step of 2^32 becomes 0.
- An out-of-range `Array` or `List` read returns `void`.
- An out-of-range `String` read returns `-1`; its indexed result is a byte
  represented as an `int`, not a one-byte `String`.
- A missing `Map` key returns `void` through `get` and bracket reads;
  `Map.try_get` reports presence separately.

- `Array` and `Map` indexed assignment are supported.
- `Array` and `Map` indexed compound assignment and prefix/postfix `++`/`--`
are supported as single-call updates.
- An `Array` indexed assignment or update raises `<bad-arg>` on a null
  `Array` or at an index outside its elements, and changes nothing.
- Numeric `map[key] += value` initializes an absent key from `value`; other
  indexed updates require an existing destination.
- `List` indexed assignment is not supported.
- `String` indexed assignment is not supported: `String` is immutable, and an
  in-place write would corrupt every equal `String` sharing its canonical
  storage. Use the copy-producing `String.withindex` result, or bind a
  transient `String.malloc` buffer to a `char *` and write that natively.

The optional typed families have different indexing rules:

- A packed `Array` from `typed-array.x` has a raw bracket: reads, writes, and
  compound updates index a concrete element pointer with no null test, no
  bounds test, and no negative-index normalization. An index outside the
  elements is undefined as it is for the equivalent C pointer. `try_get` is
  the checked read, and it does normalize a negative index.
- A packed `Map` from `typed-map.x` adopts `protocol Var`, so its `getindex`,
  `setindex`, `updateindex`, and `postfixindex` members provide bracket reads,
  writes, compound updates, and numeric postfix updates.
- For numeric packed arrays and maps, including families generated by
  `$array.of` and `$map.of`, a compound assignment keeps the right operand's
  numeric type until the arithmetic is complete. The result converts to
  the stored type. With an `int` value of `100`, `scores[key] *= 1.5`
  stores and returns `150`. The same applies when `1.5` comes from a `Var`,
  including an element of an `Array` or `Map`. With a `Var` right operand,
  the update uses the scalar element type's dynamic arithmetic. A failed
  operation or conversion leaves the element unchanged. For an absent map
  key, `+=` converts the initial value before inserting it.
- In 0.17.0, an indexed update through a `Var` holding the collection
  can convert the right operand to the element type before arithmetic.
  For example, suppose `scores` is a `MapIntInt` and a `Var` named `v`
  holds the same map. Then `v[key] *= 1.5` converts `1.5` to `1` and
  leaves `100` unchanged.
  Use `scores[key]` directly to preserve the multiplier.
- An explicit call to `updateindex` converts each argument to its declared
  parameter type before the call. A custom `updateindex` still handles
  bracket updates for its type.
- A typed cons chain from `typed-list.x`, such as `ListInt`, is a `List`
  typedef. Its bracket reads behave as `List` reads, including negative
  indices, and it rejects indexed updates as `List` does.

For an `Array`, `List`, or `String`, write `value[start:stop:step]`. You can
omit either bound and the step. A zero step is invalid. A negative `start`
counts elements from the end.

The sign of the step determines how to read a negative `stop`. Going forward,
count endpoints from the end. The endpoint -1 is the length, so `value[:-1]`
gives the entire value and `value[:-2]` omits the last element. The
[collections guide](../guide/collections.md#indexing-and-slicing) shows how
`Array.setslice` and `Array.remslice` use the same rule.

Going backward, a negative `stop` names the element to stop *before*. In this
case -1 means the last element.

`Array`-level and `Map`-level `+=` are unsupported; update an element
instead of the container binding.

## Lambdas

The literal forms are `%!(parameters) => expression` and
`%!(parameters) => { statements }`. An optional `using &name, &other` clause
between the parameters and `=>` captures those surrounding bindings by
reference.

An expression body parses through assignment precedence. An unparenthesized
comma separates arguments of an enclosing call; write `(first, second)` when
the comma expression itself is the lambda body.

Lambdas guarantee:

- an expression body produces its value; a native C `void` expression runs
  once and produces `void`;
- a block body accepts statements, including declarations, control
  flow, `defer`, and nested lambdas. `return expression;` converts the result
  to `Var`; bare `return;` and fallthrough produce `void`;
- bare parameters are `Var` values;
- nullary and multi-parameter forms work;
- unlisted automatic values referenced by the body become read-only snapshots
  when the lambda is created, provided their types convert to and from `Var`;
- assignment, updates, taking a captured binding's address, and passing it by
  reference require `using &name`. Explicit readers and writers share the
  original binding; adding another lambda cannot change a snapshot;
- globals and the enumerators of a local `enum` remain directly accessible.

```x2c
int value = 1;
Func read = %!() => value;
Func bump = %!() using &value => ++value;
value = 2;
printf("snapshot=%ld shared=%ld\n", read().integer(), bump().integer());
// snapshot=1 shared=3
```

Clause names resolve in the surrounding scope. Parameters and local
variables still shadow them. Repeated entries are redundant, and an entry
unused by the body creates no capture.

Typed parameter syntax retains the complete parameter declarator. A parameter
such as `int &value` aliases its caller's lvalue just as it does in a function;
a dynamic `Func` call checks the source type and qualifiers before passing the
address to its generated adapter. Value parameters are evaluated once and
boxed, while reference parameters take the lvalue's address without first
reading it.

A noncapturing lambda remains a generated C function. In an initializer,
assignment, argument, or return, it can adapt to a supported C callback type
such as `int (*)(int)`. This also works with a local typedef for the callback
type and with parentheses around the lambda.

Where a `Func` is expected, including in a `(Func)` cast, a fixed or rest
function or function pointer converts implicitly if the conversion supports
its parameters and result. After a cast, parenthesize the lambda, as in
`(Func) (%!(int a) => a * 13)`. Without the extra parentheses, the parser
reads `%!` after `)` as modulo.

Value parameters and results require a lossless `Var` conversion. Reference
parameters keep the address of the typed lvalue. If a pointer parameter has
no `Var` tag of its own, as with `const char *` or `struct timespec *`, it
accepts any pointer or `String` argument. A C string argument such as
`"localhost"` or a `char *` value converts to `String` as it would for any
`Var` destination, and an enumerator or `enum` object converts to its integer
value. An argument with no x2c type, such as an object-like C macro, is an
error; cast it or assign it to a typed variable first.

A struct parameter passed by value receives a `<p48>` pointer to the bytes to
copy. A struct result arrives as a `<p48>` pointer to a copy in the active
`Scope`. Native code passes the address as `void *` because a struct pointer
has no lossless `Var` conversion of its own.

Every conversion of a direct function or noncapturing lambda reuses one
file-static `Func` handle. The handle lives for the entire program.
Operations such as `Lisp.bind` that take ownership of a `Func` leave this
handle in place.

For a function-pointer expression, the compiler evaluates the expression once
and copies the exact pointer into a new `Func`. Later assignments to the
source pointer do not change the copy. A null function pointer yields a null
`Func` without allocating a binding.

C `...` functions do not convert implicitly. Rest functions retain their
calling convention, including any fixed parameters. Through `Func`, an
ordinary List argument still supplies one rest element. Use `@list` or
`@(expression)` to splice the elements as you would in a direct call.

A capturing lambda has static type `Func`; calling it directly returns `Var`.
The same is true after a noncapturing lambda converts to `Func`. Successful
effect-only calls and explicit `void` results produce `void` through either
route. `Func.apply` preserves that no-value result. A value parameter declared
as `Var` may receive it; a concrete typed value parameter rejects it. Rest
bindings reject it before constructing their argument `List`. A `Func` cannot
be passed as a context-free C callback because that ABI has nowhere to carry
its captured values. `List`, `Array`, `String`, and `Iter` higher-order
methods accept `Func` instead, so they can use captured callbacks without a
second API.

Each snapshot conversion executes once, in body first-use order, when the
`Func` is constructed. A reference capture uses a shared typed cell allocated
where the original binding is declared, preserving initializer order and
single evaluation. Calling the `Func` allocates no capture storage.

A default capture of an outer reference parameter snapshots its current
referent. `using &name` retains the caller's alias without another cell.
Reference captures retain the source's qualifiers: capturing a `const` object
by reference does not make it writable.

An array captured by reference keeps the bounds it was declared with. For a
variable-length array, the lambda records the element counts when it is
created, so a later change to the variable that sized the array has no
effect, and `sizeof` in the body gives the array's size. An array parameter
is a pointer, as in C, so the lambda shares that pointer.

Nested lambdas capture from their enclosing lexical environment. Sharing an
original variable requires `using &name` at every enclosing lambda. An inner
reference clause cannot reach through an enclosing snapshot. A nested
snapshot records the value when that inner lambda is constructed.

Capturing a pointer, `Array`, or `Map` copies its pointer value. The binding is
read-only, but its pointed-to contents remain mutable; later rebinding the
original variable does not retarget the capture. An aggregate without `Var`
conversions cannot be captured by value; capture a pointer or explicitly
capture the aggregate by reference.

Captured values and cells remain valid only as long as their owning `Scope`.
Caller objects and pointer-backed contents keep their existing lifetimes;
reference capture extends neither and adds no synchronization. Reused direct
function handles have file-static lifetime.

## Statements

### C control flow

x2c accepts C-style `if`, `switch`, `while`, `do`, classic `for`, labels,
`goto`, `return`, `break`, and `continue` statements.

#### `switch` on a String

A `switch` whose selector has static type `String`, or an alias of `String`,
selects its case by content. Each case label of that switch is a string
literal, including adjacent literals and a native macro that expands to one;
any other label is an error, and so is a label equal to an earlier one. A
label matches when `selector == "label"` holds under the ordinary `String`
comparison, so `case ""` matches the empty `String`, which is null. The
selector is evaluated once. Adjacent labels,
`default` in any position, fallthrough, `break`, an enclosing loop's
`continue`, nested switches, and labels inside nested blocks behave as in an
integer switch. A `char *`, `const char *`, or `Var` selector keeps C's
integer `switch`.

<div class="reading-wide">

```x2c
typedef String Color;

int classify(Color color) {
  switch (color) {
    case "red": return 1;
    case "green":
    case "blue": return 2;
    case "": return 3;
    default: return 0;
  }
}

int main(void) {
  printf("%d %d %d %d\n", classify("red"), classify("blue"), classify(NULL),
         classify("purple"));
  return 0;
}
```

```text
1 2 3 0
```

</div>

### System block decorators

`$lock` needs no per-source import. It retains normal runtime declaration
requirements and its explicit macro spelling.

`$lock(mutex)` evaluates a Mutex expression once, calls `lock`, then defers
`unlock` around its body. A failed acquisition registers no unlock. `$lock`
adds an ordinary block and defer and no hidden loop.

Region `auto` is specified under [allocation regions](#allocation-regions).

See [Classes and System Macros](../guide/system-macros.md) for examples and
expansions.

### Temporary assignments with `with`

`with (destination = value, ...) { body }` assigns temporary values to
storage and restores the previous values when the body exits:

```x2c
~typedef struct Settings { int mode, depth; } Settings;
~static Settings settings = { 1, 5 };
~int main(void) {
with (settings.mode = 2, settings.depth = settings.depth + 1) {
  printf("%d %d\n", settings.mode, settings.depth);
}
printf("%d %d\n", settings.mode, settings.depth);
~  return 0;
~}
```

```text
2 6
1 5
```

The parentheses, at least one entry, and the braced body are required.
Entries are separated by commas. Each entry is a simple `=` assignment;
`+=` and the other compound assignments are rejected. Parenthesize a comma
expression inside an entry, as in `with (count = (prepare(), 0))`.

Entries run from left to right. Each entry evaluates its destination once,
saves the value there, registers its restoration, and assigns the new value.
The assignments of earlier entries take effect before a later entry runs.
Each entry behaves like a nested single-entry `with`.

When control leaves the body, the runtime restores the destinations in
reverse order. This applies on reaching the end of the body, on `return`,
`break`, `continue`, or an outward `goto`, and on a raise. If evaluating a
later entry's value raises an error, the runtime restores the destinations
already assigned.

Each restoration uses the address saved on entry. Changing the variables used
to compute that address cannot redirect the write. Even if the body assigns
the destination again, the runtime restores the saved value on exit. Several
entries can name the same destination. All other effects of evaluating the
values or executing the body remain.

A destination must be addressable and assignable, and its storage must
outlive the body. Ordinary typing rejects a `const` destination. A bit-field
is not supported as a destination. Each entry adds an ordinary block and a
`defer`; `with` adds no runtime state.

`with` is contextual. The complete `with (...) { ... }` head begins a
temporary assignment, including after a control header such as `if (...)`.
Other forms use the ordinary name: both `with(41);` and `(with)(41);` call a
function named `with`, and `with(41)` can occur in an expression. A visible
function named `with` does not change the meaning of the braced temporary
assignment. A macro template may contain `with`. `import ... with` keeps its
meaning.

### Expression aliases with `alias`

`alias name to expression;` gives an expression a short lexical name.
`alias expression as name;` is the equivalent expression-first spelling.
The braced forms `alias name to expression { ... }` and
`alias expression as name { ... }` limit the name to their body.
In the expression-first braced form, `as name` may be omitted, and the name
is then `_`:

```x2c
~typedef struct Settings { int width, height; } Settings;
~typedef struct Window { Settings settings; } Window;
~int main(void) {
Window window = { { 3, 4 } };
alias settings to window.settings;
settings.width = 5;
alias window.settings {
  _.height = 6;
}
printf("%d %d\n", window.settings.width, window.settings.height);
~  return 0;
~}
```

```text
5 6
```

An alias holds no value. Each use of its name in an expression position
stands for the parsed expression, grouped as one operand. After
`alias a + b as sum;`, `sum * 2` means `(a + b) * 2`. An unused alias
evaluates nothing, and each use evaluates the expression again, so a call
used twice is called twice. A use can be assigned when the expression is
assignable. An alias expression may use an earlier alias.

Parenthesize an expression when its trailing type could consume the alias
body as a C compound literal. For example, write
`alias size to (sizeof(int)) { ... }` for a braced alias of `sizeof(int)`.

The expression keeps the bindings visible at the declaration. A later
declaration that hides one of its names does not change what the alias
names:

```x2c
~int main(void) {
int x = 1;
alias x as y;
{
  int x = 2;
  y = y + 10;
  printf("%d %d\n", x, y);
}
printf("%d\n", x);
~  return 0;
~}
```

```text
2 11
11
```

The name is visible from the end of the declaration to the end of the
enclosing scope. A braced alias's name ends at its closing brace. An inner
scope may declare the same name and hide the alias there. Inside a
function, the body of a braced alias is such a scope. A conflicting
declaration in the same scope is rejected with
`declaration 'name' is already bound`. The name is not substituted in
declaration names, field names, labels, types, or literal atoms.

An alias may appear at file scope, in a module member, among the
statements of a function, in a `struct` or `union` body, and in an `enum`
body. An alias in an `enum` body needs no comma after it. The semicolon
form contributes no statement, field, or enumerator. Inside a function, the
braced form is an ordinary block. The semicolon form cannot be the body of
`if` or another statement; use the braced form there.

At file scope and in a type body, a braced alias wraps declarations. Its
name ends at the closing brace, and the wrapped functions, fields, or
enumerators keep their ordinary placement:

```x2c
enum Kinds {
  alias 10 as base;
  ONE = base + 1,
  alias base * 2 { TWO = _, THREE, }
  FOUR
};

typedef struct Grid {
  alias 3 as side;
  int cells[side * side];
} Grid;

alias 100 as limit {
  static int capacity(void) { return limit; }
}

int main(void) {
  printf("%d %d %d %d %d %d\n", ONE, TWO, THREE, FOUR,
         (int) (sizeof(Grid) / sizeof(int)), capacity());
  return 0;
}
```

```text
11 20 21 22 9 100
```

A file-scope alias follows the source order of
[macro definitions](#compile-time-macros): an alias is visible in an including
file from the `#include` line onward. That alias belongs to the including file's
file scope: another alias or a declaration of its name there conflicts, in
either order. In a
[module unit](#module-blocks), a member's alias is visible to later members
and to the entry text after the module block.
`static alias name to expression;`, or the expression-first equivalent,
keeps the alias in its declaring file, or
in its member within a module unit, including while that member splices a
nested member. An alias inside a macro template belongs to that template:
its name does not capture a caller's name of the same spelling.

`unalias name;` removes the alias `name` that the current scope declares,
including a file-scope alias that an include delivered. Afterward the name
means what it meant before that alias, and the same scope may declare it
again:

```x2c
alias 100 as limit;
static int capacity(void) { return limit; }
unalias limit;
static int limit = 3;

int main(void) {
  printf("%d %d\n", capacity(), limit);
  return 0;
}
```

```text
100 3
```

`unalias` works at the positions of the semicolon form, including `struct`,
`union`, and `enum` bodies, where it needs no comma. It does not reach an
alias of an enclosing scope, which ends with that scope; naming no alias of
the current scope is an error, and so is `unalias` as the body of `if` or
another statement. A file-scope removal of a public alias reaches the files
that include this one at the include line, so a file that aliases a name
and then removes it leaves nothing visible to its includers.

`alias`, `unalias`, `as`, and `to` are contextual words. `as` separates an
expression from its name; `to` separates a name from its expression only
immediately after `alias name`. Elsewhere they stay ordinary identifiers.
`alias` and `unalias` each stay an ordinary name where they continue an
operand, as in `alias = 3;` or `alias(4)`. A typedef named
`unalias` keeps its meaning, and so does a typedef named `alias` where no
`as` follows and the declaration does not start with `alias name to`.

### Foreach

`foreach (declaration in expression) statement` evaluates the expression
once and visits its elements. A comma may take the place of `in`. The
declaration has no trailing semicolon and may bind one name or destructure a
key and value. Use `(Type key, OtherType value)` for independently typed
bindings, as in `foreach ((String word, int count) in counts)`. Each binding
receives the ordinary conversion from its cursor output or iterator element:

```x2c
~int main(void) {
~  List values = %(1 2 3);
~  Map map = {1: 10, 2: 20};
~  int total = 0;
foreach (int value in values) total += value;
foreach (int key in map.keys()) printf("%d\n", key);
foreach (int (key, value) in map)
  printf("%d=%d\n", key, value);
foreach (int value in values) total -= value;
~  return total == 0 ? 0 : 1;
~}
```

The declared element type can supply a matching `try_next` cursor for the
source. Otherwise, cursor-backed collections use their own `try_next` member.
Native cursors need no `Iter` adoption and deliver typed outputs directly.
Other values convert to `Iter`, and each yielded `Var` converts to the declared
loop type when that conversion exists. [Iteration](../guide/iteration.md) covers
the loop forms and the `Iter` protocol in tutorial order.

Foreach uses `Iter.try_next`. A boxed `Var` without a registered iterator
adapter produces an already-exhausted iterator. A receiver with a statically
known type and no visible exact or inherited `Iter` conformance is rejected as
not iterable.

### Iterator destination omission

Iterator sources and lazy operations take a final `Iter` destination pointer.
That argument may be omitted for calls nested in an iterator expression that
is consumed immediately by `try_next`, `next`, `list`, `array`,
`foldl`, `any`, `all`, `find`, `count`, `sum`, `product`, `min`, `max`, or
`foreach`.

For every missing destination, x2c passes a distinct zero-initialized
`struct Iter` compound literal. Its automatic lifetime is the enclosing block,
so every source remains valid while the final consumer runs. Explicit final
destinations are preserved, including a mixture of explicit and omitted
destinations in one chain. Calls nested in iterator-valued arguments, such as
both inputs to `zip` or `map2`, are completed recursively.

Only iterator destinations can be omitted. x2c has no general default
arguments. An iterator assigned to a local, returned from a function, boxed, or
passed to an arbitrary call still requires explicit storage at every stage.
`unzip` also remains explicit because its two result iterators share one
caller-owned `UnzipShared` buffer.

### Match

`match (expression) { case pattern: statement ... default: statement }`
evaluates its subject once and executes the first matching case.
[Pattern matching](../guide/match.md) introduces the pattern language with
worked examples.

Patterns use `List`-literal notation. `?` and `*` are anonymous wildcards.
Named binders are `?IDENT` and `*IDENT`, where `IDENT` is
`[A-Za-z_][A-Za-z0-9_]*`. Binder keys are canonical `Atom`s, so long and
case-sensitive identifiers work in recursive, prepared, and compiled match
paths. A sigil-leading `Atom` with any other suffix is a malformed pattern:
recursive matching fails, `MatchPlan` reports `binder-name`, and compiled
`match` syntax reports a positioned diagnostic.

Pattern operators and predicate names are compact `Symbol`s. The
`?binder?`, `*binder?`, and `!op?` spellings are reserved control vocabulary
only in their `!is` predicate operand positions; they are not named
binders. Nested `List` patterns, literal comparison, default selection, and the
`!not`, `!or`, `!and`, `!set`, `!quote`, and `!is` forms are supported. `break`
exits the `match`; `continue` targets an enclosing loop.

Runtime-built patterns may interpolate an interned `Match` operator in head
position and retain the literal operator's semantics. Source `match` arms
require literal operators so the compiler can prove binder availability. Named
binders inside `!not` operands are not definitely assigned; binders under
`!or` or membership-style `!set` must occur in every alternative; `!quote` is
opaque.
Arm binders are semantic `Var` or `List` locals and support method syntax.

`?(typename name)` declares a native typed capture. Its exact `Var` tag must
match the tag tested by `value is typename`; mismatches fail the pattern without
conversion. The type applies to every unquoted occurrence of that binder in
the arm, including `?name` and alternative branches. Repeated names retain
their equality constraint. The shorthand lowers to existing `!is` predicates
and ordinary local declarations; explicit `!is` captures remain `Var` locals.
The opener `?(` is adjacent; `? (String text)` is a wildcard followed by
a sublist pattern.

Inside `?(`, `typename` is ordinary source type syntax rather than literal
List data: write `?(String text)` or `?(List payload)`. The compiler stores
named types such as `String` as Strings in type syntax. The type List
`%("String")` therefore differs from `%(String)`, which contains an `Atom`;
see [quotations](#quotations). Typedefs use their underlying `Var` tag,
so `?(Type type)`, with `typedef List Type`, tests for a List payload without
validating its contents as type syntax. The tag test precedes the native
local declaration.

An arm may place `if (expression)` before its colon. The expression runs
after matching, with captures visible, and uses ordinary truth conversion.
False tries the next arm; errors propagate normally. A successful guard runs
the body once.

A program's rewrite rule for `match` runs first; a rule for `switch` does not
see the `switch` that `match` lowering writes. Statement rules also match
`if`, `while`, `do`, `for`, `return`, blocks, and expression statements.
A replacement may include the original statement, which is lowered once.

### Pattern conditions

`subject ~= pattern` returns an `int` indicating whether the subject matches.
It evaluates the subject once, has equality precedence, and uses the same
patterns and typed captures as `match`.

```x2c
List row = %(pair 2 3);
if (row ~= %(pair ?(int a) ?(int b)) && a < b) {
  printf("%d %d\n", a, b);
}
```

Captures are visible on the right of `&&` and in the true arm of `if`.
Parentheses preserve that visibility. Captures do not enter `else` or the
following statement. Negation, `||`, and other operators do not export
captures. An outer variable with the same name remains visible outside the
successful scope. A later pattern in an `&&` chain can shadow an earlier
capture.

Unlike a `match` statement, a pattern condition does not introduce a target
for `break`. A `break` or `continue` in the true body retains its ordinary
loop or switch target. Pattern conditions use the existing match lowering:
simple static patterns become direct C tests; complex patterns can use the
cached runtime matcher. A constant List with no pattern features compares
List identity first. The empty List needs only a null comparison. Other
literal Lists keep value matching when identities differ: Strings, boxed
numbers, and Lists built in independent Pools can have equal contents with
different identities.

### Errors and cleanup

#### `try`, `catch`, and `finally`

`try` requires a following `catch`, `finally`, or both. A bare `catch:`
handles every cause; a filtered `catch` handles only matching causes.

A `try` may have adjacent `catch` arms:

<!-- ignore: illustrative `Block` and reporting callbacks are omitted -->
```x2c,ignore
try block.reserve(n);
catch %(alloc-fail * (bytes ?count) *): return 0;
catch %(bad-arg *rest): report(rest);
catch: return -1;
```

The newest `Error` is matched as `%(CODE *DETAIL)`. Filtered arms use the same
pattern and binder rules as `match`; `?name` declares a `Var`, `*name`
declares a `List`, and the first matching arm runs. The code position takes a
bare `Symbol`, a binder, or any single pattern, so
`%((!or ?code bad-enc conv-range) *cause)` selects either code and binds it. A bare `catch:` is the
optional default and must be last. Every filter expression is evaluated once
when the `try` is entered.

When a filtered arm matches, it consumes the errors accumulated since its
registration. Before the arm runs, control passes through each intervening
cleanup frame and runs its `finally` and `defer` cleanup. A `finally` body
cannot define a label because the compiler repeats its statements on each
path out of the region.

The runtime removes the selected arm's registration before entering the arm.
If the arm raises a replacement `Error`, the search for a handler continues
outward. If no arm matches, the original `Error` continues outward unchanged.

Catch bindings are borrowed for the duration of the arm. To keep them longer,
make a copy with `Error.snapshot`.

Even with optimization enabled, generated `Error` transfer preserves changes a
protected body makes to automatic locals and parameters. This includes direct
assignments and writes through pointers to those variables.
The compiler supplies the required volatile C representation for those values
and for the transfer state its frames carry; source code does not need
optimization-specific qualifiers for ordinary assignments in `try`, `catch`,
or `finally`. `Error` transfer does not restore the process signal mask; code
that changes a signal mask must restore it.

#### `raise`

`raise %(CODE (KEY VALUE)...);` records one structured `Error`. Every `KEY` is
a bare `Symbol` read by this syntax, and `CODE` is either a bare `Symbol` or
`$name`, a variable converted to `Symbol`; each `VALUE` is one expression.
Values are restricted recursively to `Null`/`nil`, numeric and enum values,
`Symbol`s, `Atom`s, `String`s, and `List`s of permitted values. `void`,
pointers, mutable containers, resources, custom objects, and other
identity-bearing values are invalid. A value whose own type is invalid is a
compiler error; invalid contents of a `List` or `Var` value raise
`<bad-types>` when the `raise` runs. The compiler
evaluates the converted code and values once each, left to right, and builds
their literals when the `raise` runs.

#### Shared causes

The table below lists the shared causes. The policy of each is `<abort>`,
and a process cannot change it. A shared cause never returns to its raising
call: observing handlers cannot consume it, and only a matching filtered
`catch` transfers control. For a literal `raise` of one of them, generated C
places `__builtin_unreachable()` after the runtime `raise` call so C control
flow has the same rule.

| Code | Cause |
| --- | --- |
| `<alloc-fail>` | allocation failed |
| `<size-limit>` | a size, length, or capacity is unrepresentable |
| `<invariant>` | an impossible internal state was reached |
| `<bad-state>` | a valid object is in the wrong lifecycle state |
| `<init-fail>` | process-owner initialization failed |
| `<bad-arg>` | an API precondition failed with no better code |
| `<bad-enc>` | a `Var` encoding is invalid |
| `<void-op>` | `void` was used as a dynamic value |
| `<bad-types>` | operand types do not support the operation |
| `<bad-target>` | a requested conversion target is invalid |
| `<no-convert>` | no requested conversion exists |
| `<conv-range>` | conversion exists but the value is out of range |
| `<bad-op>` | an operator is unsupported |
| `<div-zero>` | integer division or remainder by zero |
| `<bad-shift>` | a shift count is invalid |
| `<no-member>` | a dynamic value has no such member |
| `<bad-sig>` | a native or Lisp callable signature is invalid |
| `<bad-arity>` | a callable received the wrong argument count |
| `<no-symbol>` | a native symbol cannot be resolved |
| `<bad-result>` | a native result cannot be represented |
| `<not-call>` | a value cannot be called |
| `<call-stack>` | evaluation exceeds its call budget or stack depth |
| `<interrupt>` | the evaluation session has been interrupted |
| `<unbound>` | a program name has no binding |
| `<malformed>` | external syntax or serialized input is invalid |
| `<incomplete>` | external input needs more data |
| `<format>` | formatting failed without output |
| `<not-found>` | an external resource does not exist |
| `<io-fail>` | another external I/O operation failed |
| `<cmd-fail>` | a command or pipeline exited with a nonzero status |
| `<join-fail>` | a worker transferred captured errors at join |

Unknown codes also default to `<abort>`. A process may set a policy only for
unknown and user-defined codes.

#### `defer`

Use `defer` to run a statement when control leaves the current block.
Deferred statements run in reverse registration order. Cleanup runs on normal
exit and as control leaves blocks on a `return`, a `goto`, or an `Error`
transfer to a selected `catch`, up to the function boundary.

A `break` or `continue` runs cleanup only as far as the enclosing loop or
`switch` it targets. Any `defer` or cleanup frame registered outside that
boundary remains in place for a later exit, `return`, or `Error` transfer.

Cleanup does not run if an uncaught `Error` aborts the program or native code
calls `exit` or `longjmp`. See [errors and cleanup](../guide/exceptions.md)
for examples of `defer` with `try` and `finally`.

A `return` expression is evaluated and saved before its cleanups run; the
saved result is returned afterward. A `goto` within the same cleanup ancestry
runs no cleanup. An outward `goto` runs every cleanup region it exits. A
`goto` into a protected cleanup region, or into a sibling protected region,
is rejected at compile time, and so is a `case` or `default` label that
would enter a region its `switch` body opened before it.

## Types and conversions

x2c accepts normal C type forms plus runtime types such as `Var`, `List`,
`Array`, `Map`, `String`, `Symbol`, and `Iter`.

Typedef declarations are supported at file scope and inside compound
statements. Local aliases follow lexical scope and shadowing. Their uses are
resolved while that scope is available, preserving the meaning of
file-scope types, including their methods and converters. Local typedefs stay
inside their C blocks and are not exported. A locally defined aggregate also
stays in its block; it cannot supply a type to a lambda helper lifted outside
that block.

Direct and chained file-scope aliases of `Var` behave like `Var` in boxing,
extraction, initialization, assignment, function arguments, returns, and
comparisons. Declarations and signatures retain the source alias. This rule
is specific to `Var`; other file-scope typedefs gain only the methods and
converters declared by their own ancestry.

A typedef and the type it names may substitute for each other in either
direction. An `Array` can therefore be used as a `Block`, and an `Ast` as a
`List`, without conversion. Two typedefs of a common type cannot substitute
for each other this way: they may describe different contents despite sharing
a C representation. Thus `ArrayInt counts = someArrayDbl;` is a type error
whose message gives the required sibling converter, `ArrayDbl.arrayint`. The
`Array.arrayint` converter instead converts from the common Array ancestor. A
cast still permits reinterpretation.

The compiler warns with code `conversion` when source spells a
conversion that its destination already performs. Translation continues.

A cast is reported when its operand already has the cast type, qualifiers
included. The comparison uses the declared x2c type, so casts between a
typedef and its underlying type, or between two typedefs of one C type, are
not reported. Neither are `(void)` casts, or casts of an operand whose C type
x2c does not track, such as a pointer difference or a character constant. A
cast of a C string literal is not reported. The cast keeps the literal native
where x2c would otherwise promote it to a `String`.

A converter is a method that takes only its receiver and is named for its
result type, with `str` for `String`. The compiler warns about an explicit
call if the destination would make the same call. Examples include `String
name = sym.str();`, `f(x.var())`, and `printf("%s", v.str())`.

The compiler checks initializers, assignments, `return` values, declared call
arguments, interpolation holes, and `Var` values consumed by printf-family
formats. For a printf-family call, the format must be a literal the compiler
reads. A computed format, such as a `const char *` variable or a name defined
by an object macro, performs no conversion.

The destination must select the same converter. For example, an explicit
converter to a typedef of `Var` can differ from the boxing operation a
`Var` destination performs, even with the same C result type. Receivers and
operator operands do not count as destinations here. Neither does a parameter
with a qualifier the result lacks, as can happen with `const char *`.

These explicit calls differ from the implicit crossing and are not reported:

- `.str()` on a `Var` at a typed destination, and any other converter call
  on a `Var` in an interpolation hole or a printf-family value. Holes and
  formats render a `Var` through `Var.str`, which displays any value. The
  implicit crossing to `String` displays any value but `void` and `Null`,
  which it reads as NULL, while `.string()` reads the String payload and raises
  `<no-convert>` for another tag.
- An explicit reader such as `.list()` or `.map()` at a destination of its
  type. The implicit crossing reads the payload or NULL through
  `Var.list_payload` and its relatives, while the explicit reader raises
  `<no-convert>` for another tag.
- A `Var` read into a numeric type other than `Symbol`, such as `v.int()` or
  `v.integer()`. The implicit crossing calls `Var.convert` and then reads the
  result. `Var.int` already converts, and `Var.integer` returns 0 where
  `Var.convert` raises.
- A reader other than `str` into `String` on another type, such as
  `File.string`. The implicit crossing calls the type's `str` converter.
- A call bound from macro-constructed syntax, and a call inside the function
  that implements the crossing, such as `value.list()` inside `Var.row` for
  a `List` typedef `Row`.

Supported primitive C specifiers are order-independent and normalize to one
compiler spelling. For example, `double long` becomes `long double`, and
`long unsigned long` becomes `unsigned long long`. Invalid combinations such
as `long float` are structured type errors at the original source token.
Numeric literal radix, magnitude, and suffix determine the annotated native
family; integer promotions and the usual arithmetic conversions then operate
on that canonical identity. A literal beyond the supported native integer
families is a structured type error.

Conversions remain context-sensitive outside the numeric domain. A source
expression may be boxed to `Var`, converted through an established target
conversion, or rejected. Scalar typedefs retain their declared annotation but
use the underlying scalar family for arithmetic and conversion to or from
`Var`.

A converter is the source method named for its target: `Source.target` for a
plain target and `Source.str` for `String`. Lookup uses the source type's exact
converter when it declares one; otherwise it walks the source's typedef chain
and uses the nearest converter declaration. Thus a `typedef List Row` may be
assigned or interpolated as a `String` through `List.str` without a forwarding
`Row.str`. The generated call still names `List_str`, and direct C calls retain
the converter's declared ABI. Lookup stops without a call when the target
itself occurs in the chain, since typedef identity already handles that
crossing.

Type qualifiers take part in that decision. `const`, `volatile`, and
`restrict` are retained on the declared type of a function result, a global
object, a record field, and a local, including one imported from a C header.
Handing such a value to a target that is the same type without one of those
qualifiers is a structured type error, because that conversion passes the
same address on unchanged. A conversion that copies through a converter is
unaffected: `const char *` still becomes a `String` through `String_new`. A
qualifier on the value being copied, as opposed to what it points at, is not
part of the comparison, so `char *const` converts to `char *`.

A pointer to `void` is held to the same rule even though its base type differs
from the source's, because it also passes the same address on unchanged.
`void *` therefore does not accept a `const char *`; `const void *` does.

## Preprocessing

In ordinary translation, x2c retains C directives and reads the declaration
and layout information it needs from native macros. It leaves macro expansion
to the C compiler.

x2c treats `__cplusplus` and `_MSC_VER` as never defined. A compiler built
for a host other than Windows also treats `_WIN32`, `_WIN64`, and
`__CYGWIN__` as never defined.

x2c skips the first branch of `#if 0` and the first branch of any group that
begins by requiring a never-defined name, such as `#ifdef _MSC_VER`. If the
group begins with `#ifndef` or `#if !defined` of such a name, x2c skips all
branches after the first.

The compiler parses every other branch, including the `#else` of `#if 1`.
Together those branches must form valid x2c syntax.

Use `--cpp` on `translate`, `build`, or `run` when existing C needs macro
expansion to supply grammar. This enables x2c's C expansion engine before
declaration collection and parsing. It does not enable discovery of x2c
module blocks, member paths, imports, or meta declarations inside C macros.
Write new x2c code with x2c macros and language features instead.
`--no-cpp` suppresses this expansion as well as symbol collection.

### Optional C macro expansion

With `--cpp`, a macro is visible when the unit defines it, when an `.x` file
or a header that x2c reads through its own include search defines it, or when
a `-D` option defines it. The runtime's macros are visible in every unit
outside `lib/`. The macros of a system header, or of any header x2c does not
resolve, stay for the C compiler, and so do `__FILE__`, `__LINE__`, and the
other predefined names.

An included file starts with the macro environment of its own standalone
translation. Definitions made only by its includer do not change that file's
conditional groups. An include cycle sees the active file's definitions
before that include.

For each direct include, x2c replays the reached files in source order.
Within that replay, the first visit fixes each file's contribution; later
visits reapply it. A later direct include starts a fresh replay, so a
completed include cannot retain an earlier cycle's incomplete exports.

A use of a visible macro is replaced by its expansion with C99's rules:
object-like and function-like macros, `#` and `##`, `__VA_ARGS__`, GNU C's
`, ## __VA_ARGS__`, `__VA_OPT__`, and rescanning, during which a macro does
not expand inside its own expansion. String and character literals are not
expanded. The generated C holds the expansion where the macro was used,
while the `#define`, `#undef`, conditional, and
`#include` directives stay where they were written. Every token of an
expansion has the location of the use, so a diagnostic there points at the
use and adds a note that names the macro and where it is defined.
With `--cpp`, `--dump-tokens` prints the expanded tokens and marks each one
with the macro whose use produced it. Without the switch, it prints the
ordinary source tokens.

Within signed `long` arithmetic, a condition is decided when every name it
tests is visible, is known never to be defined, or is a literal. Unsigned
operands, integer magnitudes, and intermediate results outside that range
remain undecided. Left shifts of negative values, left shifts whose results
do not fit, and shift counts outside 0 to 63 also remain undecided.
`defined NAME` fails after `#undef NAME`. x2c output is compiled as C by a
GNU-style compiler, so with `--cpp`, `__GNUC__` is always defined. The
never-defined names of ordinary translation stay never defined. Only
`defined`, `#ifdef`, and `#ifndef` decide `__GNUC__`: its value is unknown,
so `#if __GNUC__ >= 4` is undecided. Only the taken arm of a decided group
parses: the tokens of the other arms are trivia, and an `#include` in one is
not read. The directives around them stay in place and are emitted. A
function defined in two arms of one conditional is one definition.

Any other condition, such as `#ifdef __APPLE__` or a test of a name that a
system header may define, is undecided, and every arm of its group parses.
The arms must therefore form syntax that x2c can parse together. A macro
that an undecided arm defines or undefines expands in the rest of that arm.
After the group, the macro is conditionally defined: its uses stay
unexpanded for the C compiler, which keeps the generated C correct for each
arm.

`-D NAME`, `-D NAME=VALUE`, and `-U NAME` on `translate`, `build`, and `run`
reach the C compiler and requested host preprocessing. With `--cpp`, they
also define and undefine macros for x2c's expansion engine, as do a project
profile's defines. They do not enable expansion themselves or change how
x2c reads the runtime and its prelude. C generated with these options needs
the same options when it is compiled, because conditional directives remain.

### Host preprocessing

When host preprocessing is required, x2c passes the source pathname and
every include directory to the host `cc` as separate argv elements. x2c does
not interpret spaces or shell metacharacters in these paths. The host
process receives the source path, so quoted includes and its diagnostics
retain source-file context.

The active host-preprocessed stream is shallow-parsed only to establish the
global environment. Full parsing, diagnostics, and emitted source still come
from x2c's own token stream.

If host preprocessing fails, x2c prints the host preprocessor's captured
standard error, reports a structured driver diagnostic at the first directive,
and exits with a nonzero status. Partial host
stdout is never parsed after failure. `--no-cpp` bypasses this discovery pass;
`--dump-cpp-text` exposes the successful host output.

### Directives in the generated C

The compiler keeps directives as AST nodes in source order, both at file
scope and inside compound statements. This includes a directive immediately
before `}`.

A directive can separate a statement from the construct that governs it. This
applies after `if (...)`, `else`, `while (...)`, `for (...)`, `do`, `switch
(...)`, `defer`, `try`, `catch ...:`, `finally`, a match arm's `:`, or a
statement macro such as `foreach`. Directives can also precede a continuation
such as `else`, the `while` of a do-while loop, `catch`, or `finally`.

If a conditional group opens at that position, the compiler keeps the
corresponding statement in each subsequent branch and the closing directive.
For example, a `foreach` loop keeps a group with one statement per branch
inside the loop. As in C, any additional statement in a branch follows the
governed statement.

Directives between match arms stay in place. A conditional arm appears
exactly when C compiles the branch containing it.

An include that x2c cannot resolve remains in the emitted C. Translation
without host preprocessing can therefore succeed with an active missing
header; native compilation rejects it. Explicit host preprocessing also
rejects an active missing header. A missing include in an inactive branch
such as `#if 0` does not prevent compilation.

A function body that follows the declarations keeps the conditional arm it
was written in, and it can use a macro defined later in the file. It is
emitted before a later `#undef` and before any conditional group that
contains one, so the macro definitions in effect where it was written apply to
it. A body written inside a conditional arm is also emitted before a later
`#define` or `#include` and before any conditional group that contains one.
C therefore selects its arm with the macros in effect where it was written.
For example, a body inside the include-guard idiom `#ifndef GUARD`,
`#define GUARD`, ..., `#endif` stays in the generated C.

### C headers and native declaration macros

A C source file renamed from `.c` to `.x` is an x2c translation unit. A C
header stays a `.h` file reached with `#include`; x2c collects its
declarations and the native compiler reads it from the generated C.

At file scope, `extern "C" {` opens a linkage group and a `}` closes it, even
with an `#include` between them; the group's declarations are file-scope
declarations, and its braces are not emitted. Any string literal is accepted
as the linkage name. `extern "C"` before a single declaration is read as
`extern`.

When a macro has definitions in undecided conditional groups, x2c leaves
expansion to the C compiler. The macro can still appear before or among
declaration specifiers in a unit or a collected header.

An empty definition such as `#define RLAPI` contributes nothing. A definition
of `static`, `extern`, or `inline` supplies its storage class, as in `#define
JSMN_API static`. A definition such as `signed int` supplies builtin type
words. If the body names another prefix macro, x2c uses that macro's
interpretation. A storage class also applies after the type, as in `int LOCAL
f(void)`.

Attributes alone add nothing to the type. For example, given `#define WEAK
__attribute__((weak))`, the unit's generated C retains `WEAK` in `WEAK int
weak_value = 5;` even if another branch defines the macro as empty. The
generated header declares `extern int weak_value;`.

A function-like macro whose body contains its parameter among such prefixes
wraps a type. In `CJSON_PUBLIC(const char *) f(void);` the type is the one
inside the parentheses. The macro adds nothing to the type even if its body
includes an attribute.

When definitions differ across branches, `static` takes precedence, followed
by a prefix without a qualifier, then a qualified prefix. For example, zlib
defines `z_const` as `const` in one branch and as empty in another. x2c
treats a name defined to any other text as a typedef name.

In a collected header, a name with no visible definition contributes nothing
immediately before a builtin type word, qualifier, storage class, or
`inline`. For example, in `API int f(void);`, only the C compiler may know
the definition of `API`. An undeclared name also contributes nothing before a
second name followed by a declarator. In `API handle *open(void);` and `API
bool ready(void);`, the second name is the type. A definition in another
header is not visible in the header that uses the macro.

A GNU attribute or a function-like attribute macro after a declarator or
parameter, `int a __attribute__((unused)) = 1, b = 2;` or
`int f(int x __attribute__((unused)));`, is kept as text after that
declarator and applies to it alone, as in C. An attribute on the prototype
of a function the unit defines is written before the type on both the
prototype and the definition x2c generates. Attributes are not part of the
signature compared between a prototype and its definition. A definition
without `static` after a `static` prototype keeps the prototype's internal
linkage. `__inline`, `__inline__`, `__restrict`, and `__restrict__` are the
standard keywords. A collected header may also place attributes after
`struct`, `union`, or `enum` and after an aggregate's closing brace, as in
`struct S { char c; int i; } __attribute__((packed));`. Collection reads
past them, and C applies them. A unit does not accept these two positions.

A field of a foreign struct whose type x2c cannot resolve can be indexed; the
C compiler alone types the result.

## Runtime Lisp

x2c programs can embed Lisp sessions for DSLs, configuration, and interactive
work, as the Lisp shell in `examples/programs/lisp.x` does. `Lisp.new()`
creates a session with the standard environment from `etc/init.xlisp`, and
`lisp.eval`, `Lisp.eval_string`, and `Lisp.eval_file` evaluate forms and
`.xlisp` files at run time.
[Embed Lisp](../library/overview.md#embed-lisp) shows the host API.
The compiler itself does not evaluate Lisp; compile-time code is x2c, as
described under [compile-time calls](#compile-time-calls-and-operations).

Lisp conditions treat only `nil` (the empty List) and `void` as false. Every
other value is true, including numeric zero and the empty string. Thus
`(cond (0 "yes"))` returns `"yes"`; this differs from a C condition.

`len` and `length` count elements in Lists, Arrays, and Maps, or bytes in
Strings. `ref` and `get` use the collection's native index or key.
`contains?` tests membership. `keys` and `values` return Lists in Map
traversal order. `array?` and `map?` test the native value type.
`car`, `cdr`, and the tail of `cons` require a List.

`map` and `filter` preserve the input collection type. For Maps the
callback receives each value and the result retains the corresponding
keys. For Strings the callback receives each byte. `foldl` visits the
elements in traversal order and calls the procedure with the accumulator
first. `reverse` returns a reversed List, Array, or String.

A native function with a `Func` parameter can take a Lisp lambda. The
callback can run while its originating session is active. Invoking the
callback in another session raises `<bad-state>`. A package can use
`lisp.own(ptr)` to transfer a Scope allocation to the session. The
allocation's finalizer runs when the session closes. A frozen session
rejects the transfer with `<bad-state>`.

The standard environment also binds `Json.parse`, the `Time`, `Url`,
and `Path` operations, String encoding and decoding for base64, hex and
percent escapes, `Random.uuid_v4`, and `Args.parse`.

Evaluation raises `<call-stack>` if nested forms or calls exhaust its stack
allowance, or if it uses up its call budget. Tail calls avoid growing the
stack but still spend calls, so a loop can reach the budget too. Use
`lisp.call_budget(n)` with a positive number to set that session's budget.
Each outer `eval`, `apply`, or `eval_string` starts a fresh budget; catching
an exhausted-budget error inside the evaluation does not reset it.

`$lisp.bind(lisp, "name", function)`, `$lisp.binding(group, "name")`, and
`$lisp.install(lisp, group)` bind direct x2c functions into a session.
`lisp.bind("name", function)` is the method form of the single-function
binding. It also accepts an existing `Func` without creating another handle.
The `$lisp.bind` spelling needs no include. The macros
live in `lib/lisp-bindings.x`. A bound function stays an ordinary x2c
function, callable natively and from Lisp. Binding a direct function creates
a fresh `Func` handle, which the session releases in `Lisp.destroy()`.

To resolve a free name in a `lambda` or `defmacro` body, Lisp searches the
lexical environment of the definition and then the session's globals. A
binding of the same name at the call site has no effect. A lambda created
inside a binding form retains the values bound there. If a macro needs a
value from its caller, pass it as an argument.

A `let` binding is not visible inside its own initializer. A lambda a `let`
binds therefore cannot call itself by that name, and the self-call reports
`(unbound (name h))`. Write such a helper as a `defun`.

```text
(let ((h (lambda (n) (h n)))) (h 3))   error: (unbound (name h))
(defun h (n) (h n))                    reads its own name
```

`Lisp.adopt(child, parent)` makes a session read its parent's definitions for
names it does not bind. The child cannot replace an inherited definition.
`def` on an inherited name raises
`(bad-state (operation "def") (reason "inherited") (name NAME))`. This covers
`defun` and `defmacro`, which are `def`. The standard environment defines
many ordinary words, including `filter`, `last`, `map`, `search`, `len` and
`apply`, so a library adopted by children needs its own names for its own
definitions. A child's definitions live in its own bindings, so one child
never changes what another reads. The host API `Lisp.set_global` can shadow an
inherited name in the child's own bindings without changing the ancestor.
Lisp `def` still rejects that name, including after a host binding shadows it.

`eval` is an ordinary procedure. The form it is given is evaluated in the
session's globals, not in the bindings around the call, so
`(let ((z 7)) (eval (quote (add z 1))))` reports `(unbound (name z))`. Build
the form with the value in it when a local has to reach `eval`.

Standard Lisp exposes the `List` matcher of [Pattern
Matching](../guide/match.md) as six names. `match` tests a whole subject. It
returns association-list bindings, `nil` on failure, and truthy `(())` for a
match with no named binders. A pattern describes a `List` shape, so a subject
that is not a `List` fails without raising. `bound` reads one binder out of
that alist. `search` finds the first matching subtree. `match-replace` and
`search-replace` rewrite the whole subject or the first matching subtree from a
template. `match-case` tries each clause's pattern in order and evaluates the
first body whose pattern matched, with that pattern's binders in scope as
variables; a final `(else body)` clause runs when nothing matched.

```lisp
(match-case form
  ((add ?a ?b) (+ ?a ?b))
  ((neg ?a)    (- 0 ?a))
  (else        0))
```

A clause's pattern is quoted implicitly and written as `List` syntax, with the
same `?binder` and `*binder` spellings. A binder keeps its `?` where the body
reads it. Without an `else` clause an exhausted `match-case` is `nil`.

A string in Lisp source takes the escapes of an x2c
[percent string](#percent-literals-quote-and-unquote), so `"\x41"` and
`"\u41"` both read as `A`. Unlike a percent string, it cannot hold a raw
newline.

A session can also reach the core value types directly. A Lisp value in
a session is an x2c `Var`: a Lisp list is a `List`, a Lisp string is a
`String`, and a quoted name is a `Symbol`. The operations below are the
library's own, so a Lisp program and its x2c host compute with the same
`List`, `String`, `Map`, and `Array`.

<div class="reading-wide">

```text
List.getindex  List.last     List.index    List.contains
List.get       List.assoc    List.array    List.sort

Array.new      Array.len     Array.push    Array.getindex  Array.setindex
Array.take_last Array.shift  Array.unshift Array.insert    Array.remove
Array.index    Array.find    Array.contains Array.count    Array.join Array.list

Map.new        Map.len       Map.get       Map.getindex    Map.setindex
Map.contains   Map.del       Map.getdefault Map.setdefault Map.list

String.len     String.find   String.rfind  String.count    String.contains
String.startswith String.endswith String.getindex String.getslice
String.add     String.lower  String.upper  String.capitalize
String.repeat  String.replace String.join  String.split    String.split_lines
String.partition String.rpartition String.find_all
String.remove_prefix String.remove_suffix String.escape String.unescape

Var.tag        Var.kind      Var.is        Var.parse       Var.convert
Var.integer    Var.floating  Var.is_null

Symbol.len     Symbol.str    Symbol.compare
```

</div>

Each name takes the arguments its [library](../library/index.md) entry
documents and behaves identically. `Var.parse` reads a `String` as an `int`,
`double`, `string`, `symbol`, or `char`, and `Var.convert` changes a value's
numeric tag, which is how Lisp code narrows a `double` to an integer.
`Map.list` returns a map's entries as `(key value)` pairs, because a `Map`
cursor has no Lisp representation.

The Lisp core keeps its own spellings for cons-cell and text work. `car`,
`cdr`, `cons`, `length`, `reverse`, `string-append`, `substring`, `lower`,
`str`, and `repr` keep their Lisp names and call the same code. Note that
Lisp's `assoc` returns the matching pair while `List.assoc` returns its
second value, as the library documents. Lisp `assoc` and `member` compare with
`Var.equal`; `List.assoc` and `List.contains` use `==`.

An operation whose parameters or result have no `Var` representation is not
available, which excludes `Iter` cursors, pointer out-parameters, variadic
entry points, and `char *` parameters. `Lisp.new()` loads these names from
`etc/init.xlisp` for every program that embeds Lisp.

## Diagnostics

By default, the compiler stops translating a unit after 20 errors. Warnings
do not count toward this limit. The compiler suppresses duplicate reports.
See [Compiler diagnostics](cli.md#compiler-diagnostics) for `--max-errors`
and the message that reports the stop.

When the parser rejects a top-level declaration, it skips the rest of that
declaration and resumes at the next one. This lets the compiler report
independent errors in source order, with at most one parse error per
declaration. Tokenization, symbol collection, transformation, generation, and
emission each stop at the first error.

Use `--diagnostics-file` to write the same diagnostics as JSON Lines. The
[command-line reference](cli.md#compiler-diagnostics) describes the fields.

Locations retain `file`, one-based `line` and `column`, token
`length`, and absolute byte `position`. The source renderer uses `length` for
the caret width.

### Region warnings

Three codes come from the region check described in
[Scopes and Lifetime](../guide/memory.md#lifetime-warnings).
In ordinary program code these are warnings. Findings in a `meta` body are
errors. Pass `--strict-regions` or put `#pragma x2c strict-regions` in a
translation unit to make region findings there errors too.

| Code | Reported for |
| --- | --- |
| `region` | A value allocated inside a region is reachable after the region ends. The message gives the way the value leaves, and the note gives the line that opened the region. |
| `after-free` | A local is read after a call freed it, such as `Scope.free`, `Scope.realloc`, `Array.free`, `Array.list_free`, or a `cleanup`. |
| `bad-free` | `Scope.free` or `Scope.realloc` is given a literal, a local's address, or other storage no Scope allocator returned. |

The compiler infers summaries from bodies in the current unit. For calls
across units, it reads public `$region.effect` contracts from the callee's
interface. A contract can describe allocation, release, or where arguments
flow. A call to an unannotated external function has an empty summary.
See [The Region Model](../guide/regions.md) for contract forms and limits.

Ordinary translation checks returned addresses, static stores, known
retaining operations, and tracked releases, including through helpers.
Strict translation, meta-function checking, and `x2c graph certify` also
check raw stores of frame addresses through pointers to parameters or
unknown destinations. Raw pointer arithmetic, untracked native storage,
and callbacks can hide lifetimes from the checker.
