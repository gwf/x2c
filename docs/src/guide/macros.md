# Compile-time Macros

An x2c macro generates source at compile time. You write a template in x2c
and declare which kinds of syntax the macro accepts and produces. The
compiler parses, binds, and checks the types in the template and its
arguments as it does for ordinary source. Macro arguments are parsed source,
not fragments of preprocessor text.

Use a `$` name to invoke a global macro. Call a local macro by its bare name
inside the block where you defined it. In both cases, hygiene prevents
collisions between generated names and names in the caller.

For the built-in uses of macros, including `class`, region `auto`, `with`,
`$lock`, and initializer `auto`, see [Classes and System
Macros](system-macros.md).

Choose according to what the code does:

- a function computes with runtime values;
- a meta function also computes during compilation;
- a macro constructs source at translation time;
- a decorator transforms the expression or source item immediately following
  it.

Start with templates. Use meta functions when the result requires
computation.

## A first expression macro

The result kind follows `macro`; typed holes appear in the invocation pattern:

```x2c
~
macro Expression $project.minutes(Expr $value) =>
  $value * 60;
~
~int main(void) {
~  int seconds = $project.minutes(2);
~  return seconds == 120 ? 0 : 1;
~}
```

Read the definition from left to right:

| Source | Meaning |
| --- | --- |
| `Expression` | the expansion must be one expression |
| `$project.minutes` | the explicit, qualified invocation name |
| `Expr $value` | bind one caller expression to `$value` |
| `$value * 60` | insert that expression into the replacement |

The `$` marks macro syntax. It does not make a runtime variable dynamic.
Macro names are in their own namespace, so qualification is useful for
project and library names. The `x2c.*` namespace is reserved for
compiler-shipped facilities.

The replacement preserves ordinary evaluation rules. If a hole appears twice,
the caller's expression appears twice and may be evaluated twice. Use a
generated temporary when the macro promises single evaluation, or use a
function when that fits better.

## Local expression shorthand

Use `alias` when one scope repeats an expression and does not need a
reusable macro:

```x2c
~typedef struct Point { int x, y; } Point;
~typedef struct Shape { Point origin; } Shape;
~int main(void) {
~  Shape shape = { { 0, 0 } };
alias shape.origin as origin;
origin.x = 1;
origin.y = 2;
~  return shape.origin.x == 1 && shape.origin.y == 2 ? 0 : 1;
~}
```

The name lasts to the end of the enclosing scope. The braced form
`alias shape.origin { ... }` limits the name `_` to its body. Like a macro
hole, every use substitutes the original expression and may evaluate it
again. `alias` creates neither a runtime temporary nor a reusable macro.
See [expression aliases](../reference/language.md#expression-aliases-with-alias).

## Keep a generator inside one block

Use a local macro when one function or nested block needs a typed generator:

```x2c
~static int scaled_sum(int scale, int value) {
macro Expression scaled(Expr $input) =>
  $input * scale;

return scaled(value);
~}
```

You can call `scaled` from its definition to the end of the block, including
in nested blocks. An inner definition temporarily hides the outer one. A
later definition in the same block replaces the earlier one for subsequent
calls.

The compiler resolves free names such as `scale` at the call site, just as
it does for a global macro, unless you list them with
[`using`](#keep-a-file-scope-name-with-using). Names in the arguments also
resolve at the call site.

The spelling of the call determines which definition the compiler uses.

- `scaled(value)` selects the local macro in preference to a file-level
  `keyword` alias or an ordinary function.
- `(scaled)(value)` calls a function.
- `$scaled(value)` selects a global or imported macro. A local and a global
  macro can therefore share a name.

Without parentheses, a bare name is an ordinary identifier. The exception is
a local [decorator](#decorators-transform-one-target) with no explicit
parameters. Write `name TARGET`, as you would for a keyword alias. See
[local keyword spellings](#give-macros-local-keyword-spellings).

Local expression, statement, field, `Map`-entry, and enumerator generators keep
their usual result positions. Local decorators are available when their target
also occurs inside the block. `Unit` generators and decorators over functions
or translation-unit items remain global because they have no invocation
position inside the local name's lifetime. A macro may generate a local
definition; it has the same source-order visibility and capture behavior as a
direct one.

`alias` remains the smaller choice when the only need is repeated substitution
of one expression. A local macro is worth defining when it needs typed
holes, declarations, control flow, computed source, or more than one input.

<a id="holes-say-what-binds"></a>

## Hole syntax kinds

Every hole has a syntax kind:

| Hole kind | Accepts |
| --- | --- |
| `Expr` | an expression |
| `Name` | an identifier binding |
| `Type` | a type |
| `Param` | a function parameter |
| `Function` | a complete function definition |
| `Macro` | one compile-time macro value or definition |
| `Decl` | one declaration without its trailing semicolon |
| `Stmt` | one block item |
| `Field` | one struct or union field |
| `Entry` | one `Map` `key: value` row |
| `Enumerator` | one enum member |
| `Unit` | one translation-unit item |
| `Literal` | one literal, such as `42` or `<char>` |

The reference lists [every hole kind](../reference/language.md#holes-and-sequences),
including the less common `NamedType`, `DeclaratorRow`, `Catch`,
`Captures`, and `MatchRow`.

An `@` prefix makes the final hole a sequence. The replacement uses the
same prefix to splice the captured sequence:

```x2c
~
macro Expression $project.call(
  Expr $callee,
  Expr @arguments
) =>
  $callee(@arguments);
~
~static int add(int left, int right) {
~  return left + right;
~}
~
~int main(void) {
~  return $project.call(add, 20, 22) == 42 ? 0 : 1;
~}
```

A `raise` template can also insert expression holes for the error code and
field keys. A sequence hole between field pairs supplies alternating key and
value expressions, in source order:

```x2c
macro Stmt $fail(Expr $cause, Expr $op, Expr @fields) {
  raise %($cause (operation $($op)) @fields);
}
```

Here `$($op)` inserts the captured x2c expression into the literal payload.
The holes are substituted before the ordinary raise expression binding and
lowering; they do not evaluate Lisp code.

Typed holes tell the reader whether an argument is an expression, binding,
type, declaration, or sequence, without requiring knowledge of the AST.

## Type holes are compile-time generics

A `Type` hole lets one `Unit` macro generate the same typed interface for
several concrete C types. Each invocation is checked independently and emits
ordinary declarations and functions specialized to the types it receives:

```x2c
~typedef struct { int value; } IntValue;
~typedef struct { double value; } DoubleValue;
~
macro Unit $value.family(Type $box, Type $item) {
  static inline $box $box.new($item value) {
    $box box = { value };
    return box;
  }

  static inline $item $box.get($box box) {
    return box.value;
  }
}

$value.family(IntValue, int);
$value.family(DoubleValue, double);
~
~static double measure(void) {
~  IntValue count = IntValue.new(3);
~  DoubleValue ratio = DoubleValue.new(0.5);
~  return count.get() * ratio.get();
~}
```

Each expansion is a distinct C type. `IntValue.get` returns `int`,
`DoubleValue.get` returns `double`, and the generated C has no runtime type
parameter or hidden cast. The caller supplies named concrete types, and the
macro builds their shared implementation.

## Result kinds match source positions

The declared result kind determines where an invocation may appear:

| Result kind | Invocation position |
| --- | --- |
| `Expression` | expression |
| `Stmt` | statement |
| `Field` | struct or union body |
| `Entry` | `Map` literal row |
| `Enumerator` | enum body |
| `Unit` | translation unit |
| `Declaration` | translation unit |
| `Decorator` | as a prefix immediately before its target |

An `Entry` macro can produce zero, one, or several comma-separated `Map` rows.
`Entry` holes capture complete rows, and `@rows` captures or inserts
a row sequence. A row of an evaluated `{...}` Map literal can invoke the macro
directly. A quoted `%{...}` Map reads data, so `$(...)` crosses into x2c
before invoking either a `$handler(...)` or a keyword alias:

```x2c
macro Entry $project.handler(Literal $key, Expr $value) {
  $key: $value
}

int main(void) {
  int open = 1, close = 2;
  Map handlers = %{
    $($project.handler("open", open)),
    $($project.handler("close", close))
  };
  return handlers.len() == 2 ? 0 : 1;
}
```

`Stmt` macros are useful for a small, repeated control-flow shape:

```x2c
~
macro Stmt $project.guard(Expr $condition) {
  if (!$condition) return 0;
}
~
~int positive(int value) {
~  $project.guard(value > 0);
~  return value;
~}
```

A `Stmt` macro whose body is one expression statement, or one invocation of
another `Stmt` macro, can write it after `=>`, like an expression macro:

```x2c
~
macro Stmt $project.note(Expr $value) =>
  printf("%s\n", %"value $($value)");
~
~int main(void) {
~  $project.note(42);
~  return 0;
~}
```

That expression may also be a call to a `meta` function that returns a
statement, as shown under
[Compute with meta functions](#compute-with-meta-functions).

An expression macro is not a statement macro, and a unit macro cannot appear
inside a function. The compiler diagnoses the mismatch at the invocation.

### Private names

Declare scratch bindings normally. A declaration written literally in a macro
body and every literal reference to it receive a private binding for each
expansion:

```x2c
~
#include "meta.x"
meta static List project_type(TypeInfo type) => type.assoc(<type>);

macro Stmt $project.swap(
  Expr $left,
  Expr $right
) {
  $project_type($left) temporary = $left;
  $left = $right;
  $right = temporary;
}
~
~int main(void) {
~  int left = 1;
~  int right = 2;
~  $project.swap(left, right);
~  return left == 2 && right == 1 ? 0 : 1;
~}
```

The helper `project_type` is a `meta` function, explained under
[Compute with meta functions](#compute-with-meta-functions). It returns a
type into the declaration's type slot. The same explicit
call form also supplies expressions and generated names in their own slots.

Each invocation receives a compiler-private binding for `temporary`, so a
name the body declares never collides with caller source.

### Free names resolve where the expansion lands

If a macro body uses a name it doesn't declare, the compiler looks it up
where you invoke the macro. The same declaration would apply if you wrote
the expansion there by hand. That declaration can be a local variable.

```x2c
static int scale = 3;

macro Expression $scaled(Expr $value) => $value * scale;

int main(void) {
  printf("%d\n", $scaled(2));
  {
    int scale = 10;
    printf("%d\n", $scaled(2));
  }
  return 0;
}
```

```text
6
20
```

The second call reads the block's `scale`, as `2 * scale` written there
would. Names the caller writes in arguments resolve at the call site too. A
macro that should reach a caller's variable by design takes the name as a
`Name` argument, as `$repeat` does in the
[reference](../reference/language.md#hygiene-and-generated-names).

### Keep a file-scope name with `using`

To keep a particular file-scope declaration even when the caller uses the
same name, list the name with `using`. Put the list after the signature of
an `Expression` macro or at the start of a braced body.

```x2c
static int scale = 3;
static int bump(int value) => value + 1;

macro Expression $scaled(Expr $value) using scale => $value * scale;

macro Stmt $bumped(Name $target) {
  using bump;
  $target = bump($target);
}

int main(void) {
  int scale = 10, bump = 0;
  printf("%d\n", $scaled(2));
  $bumped(bump);
  printf("%d %d\n", scale, bump);
  return 0;
}
```

```text
6
10 1
```

For each listed name the compiler keeps the declaration and type visible at
file scope where you defined the macro. You can list a function, object, or
enumerator declared in that file or an included header. You can also list a
native name such as a C library function.

If the caller declares a local with the same name, the compiler gives the
local a different name in the generated C. The expansion still refers to the
file-scope declaration. You cannot list a type name. The compiler always
resolves type names in the body at the expansion site.

List every helper that a macro calls when the macro is meant for other
files. A helper reached from another translation unit must be nonstatic, or
`module` within a module unit, because a `static` function is private to
its own unit.

### Generated names with `using $name`

Use a leading `using $name;` directive only when a `meta` call or a
nested macro needs a private `Name` hole before an ordinary declaration can
introduce it:

<!-- ignore: project_generate is the external generator being illustrated -->
```x2c,ignore
macro Unit $project.generated() {
  using $private;
  @project_generate($private)
}
```

The directive creates syntax identity, not runtime storage. It can therefore
name a generated helper function or label as well as an automatic variable.
All `using` directives must precede the body's ordinary items.

The three spellings of `using` do different things:

| Spelling | Where | Effect |
| --- | --- | --- |
| `using name` | macro signature or first body item | keep the file-scope declaration of `name` where the macro is written |
| `using $name` | first body item | create a fresh private name for each expansion |
| `using &name` | lambda | share a captured local by reference |

## Put reusable macros in ordinary source modules

An ordinary `.x` file may hold runtime code, macro definitions, keyword
aliases, and meta functions. Include the module
wherever its public definitions are needed:

<!-- ignore: project-macros.x is the external file being illustrated -->
```x2c,ignore
#include "project-macros.x"
```

Nonstatic definitions become available at the include line, including through
transitive includes. Use `static macro` or `static keyword` for helpers that
belong only to the declaring file. Ordinary includes are tracked translation
dependencies and each canonical file contributes once per unit; include
cycles terminate without loading a second copy.

A package publishes the nonstatic macros and aliases its entry source and
ordinary includes define. `import "name";` makes that syntax available at the
import position.

Prefer a qualified name such as `$test.main` or `$project.logging.trace` in a
shared module. It identifies the project or library at each call and avoids
ambiguous short global names.

## Decorators transform one target

A decorator receives the following expression or source item as its required
first parameter. Invocation arguments follow normally:

```x2c
macro Decorator $project.trace(
  Function $function,
  Expr $label
) {
  printf(
    "[%s] enter %s\n",
    $label,
    $Code.name($function)
  );
  defer printf("[%s] leave\n", $label);
  @Code.body($function)
}

$project.trace("request")
int answer(int value) {
  return value * 2;
}
~
~int main(void) {
~  return answer(21) == 42 ? 0 : 1;
~}
```

`$Code.name` and `@Code.body` receive the complete captured function.
`Code.name` returns its name, and `Code.body` returns its body as the
sequence that `@` inserts.

There is no semicolon after the decorator invocation. Decorators stack
closest-first, and each expansion must leave exactly one target for the next.
A function decorator preserves the function's original name, storage,
signature, and method ownership.

A statement macro or statement decorator may be used directly as an `if`,
`else`, or loop body when its production contains exactly one statement.
An explicit compound statement or `do { ... } while (0)` counts as one; an
unwrapped sequence of block items does not. The compiler never inserts
braces, so the production still determines scope and control flow.

An `Expr` target makes the decorator a prefix expression:

```x2c
~static int checked(int value) {
~  return value;
~}
macro Decorator $project.checked(Expr $target) =>
  checked($target);
~int main(void) {
~  int value = $project.checked() (20 + 22);
~  return value == 42 ? 0 : 1;
~}
```

An expression decorator has the precedence of a prefix unary operator. For
example, `$project.checked() value + 1` checks only `value`. To check the
sum, write `$project.checked() (value + 1)`.

The target can be a primary, postfix, unary, or cast expression. Surrounding
binary, conditional, assignment, and comma operators fall outside it. If you
chain decorators, the one closest to the expression applies first.

### Call a type's macros with method syntax

A decorator or Expression macro named after a type, as `$Panel.section` is,
can be called on a receiver of that type. The receiver becomes the first
argument:

```x2c
~#include <stdio.h>
typedef struct Panel { int depth; } Panel;

int Panel.label(Panel panel, int n) => panel.depth + n;

macro Expression $Panel.label(Expr $panel, Expr $n) =>
  $panel.label($n) * 10;

macro Decorator $Panel.section(Stmt $body, Expr $panel) {
  {
    printf("section %d\n", ($panel).depth);
    $body
  }
}

int main(void) {
  Panel panel = { 2 };
  panel.section() printf("%d\n", panel.label(3));
  return 0;
}
```

```text
section 2
50
```

`panel.section() TARGET` is `$Panel.section(panel) TARGET`, and
`panel.label(3)` is `$Panel.label(panel, 3)`. The macro shadows the method
of the same name. Written in `$Panel.label`'s own template,
`$panel.label($n)` is the method, so the macro wraps it. Other templates use
method forms too, as `$panel.section() ...` with a hole receiver. The
[method-form rules](../reference/language.md#method-form-macros) state when
a statement is a decorator application.

### Give macros local keyword spellings

A `keyword` declaration removes the qualified `$` spelling while preserving
the macro's existing invocation grammar. This makes a parameterized decorator
look like a new control construct without adding a new parser for its header:

```x2c
macro Decorator $control.range(
  Stmt $body,
  Name $index,
  Expr $start,
  Expr $stop
) {
  {
    int begin = $start, end = $stop;
    for (int $index = begin; $index < end; $index++) $body
  }
}

keyword range $control.range;

~static void consume(int value) { printf("%d\n", value); }
~int main(void) {
range(index, 0, 3) {
  consume(index);
}
~  return 0;
~}
```

`range(index, 0, 3) TARGET` is exactly
`$control.range(index, 0, 3) TARGET`. The macro still handles the typed
`Name` and `Expr` arguments, hygiene for its private bounds, and parsing of
the following block.

Ordinary macros can use the same declaration. Their parentheses remain
mandatory, even when they take no arguments:

```x2c
#include "meta.x"
meta static List project_type(TypeInfo type) => type.assoc(<type>);

macro Stmt $control.swap(
  Expr $left,
  Expr $right
) {
  $project_type($left) temporary = $left;
  $left = $right;
  $right = temporary;
}

keyword swap $control.swap;

~int main(void) {
~  int left = 20, right = 22;
  swap(left, right);
~  return left != 22 || right != 20;
~}
```

`Decorator` arguments use the same comma-separated typed and sequence
parameters as direct macro calls. A decorator with no explicit arguments uses
`ALIAS TARGET`; one with arguments uses `ALIAS(arguments) TARGET`. An
all-sequence decorator uses `ALIAS() TARGET` when the sequence is empty, so a
parenthesized target of a zero-argument decorator remains unambiguous.

A `Decl` argument ends at the invocation's comma or closing parenthesis;
`foreach` also accepts `in` after its declaration. The trailing semicolon is
omitted. A `Decl` accepts one declarator with an optional
initializer, or flat destructuring with two or more simple identifier targets.
For example, `foreach (int value in values)` supplies `int value` as one `Decl`
argument.

The declaration and uses are source ordered. A public alias in an included
module becomes available at that include; a `static keyword` declaration
stays in its source file. A module may keep an alias beside its macro:

<!-- ignore: compiler-keywords.x is the external file being illustrated -->
```x2c,ignore
#include "compiler-keywords.x"

swap(left, right);
```

A later alias does not reinterpret an earlier macro template. Use
`static keyword swap $swap;` when the short spelling is private, while the
qualified macro remains public.

## Map rows into code

Use `expand` when one macro should generate code for each row of a table.
Write the compile-time List after `expand`, then the macro it should apply:

```x2c
expand %(("red" 1) ("blue" 2))
macro Unit(Name $name, Expr $value) {
  int $name(void) { return $value; }
}

int main(void) {
  printf("%d\n", red() + blue());
  return 0;
}
```

```text
3
```

Each List item is an argument row. A flat List such as `%(1 2 3)` supplies
one argument per item. Wrap a List in a one-element row when that List is
itself one argument. Name holes receive spelling Strings, as above.

The generator's result kind determines where the output belongs. Use `Stmt`
for block items, `Field` for fields, `Enumerator` for enum entries, `Entry`
for Map entries, and `Unit` or `Declaration` for file-scope code. `expand`
adds no block and follows ordinary macro binding and hygiene. Empty input
generates nothing, but still requires the correct result kind. A braced
generator ends at `}` without an extra semicolon.

An `Expression` generator produces one expression per row. A scalar
expression position accepts exactly one result. Inside another template,
use a sequence splice for several results:

```x2c
~static int sum(int left, int right) { return left + right; }
macro Expression $sample.squares() =>
  sum(@expand (%(2 3)) macro Expression(Expr $value) => $value * $value);
~int main(void) { return $sample.squares() == 13 ? 0 : 1; }
```

The parentheses around the List target preserve its literal interpretation
after the sigiled name. This does not add runtime argument splicing.

`expand` is a decorator that returns another decorator. The first captures
the rows expression; the second captures a `Macro` target. The mapping itself
is a meta helper. The same continuation rule lets your decorators return
decorators for subsequent targets. See
[decorators that return decorators](../reference/language.md#decorators-that-return-decorators).

## Compute with meta functions

Write compile-time calculations as ordinary x2c functions marked `meta`.
A macro calls one with `$helper(...)`; its captured holes supply code rather
than the future runtime values of those expressions:

```x2c
meta static int project_offset(void) => 2;

macro Expression $project.answer(Expr $base) =>
  $base + $project_offset();

int main(void) {
  printf("%d\n", $project.answer(40));
  return 0;
}
```

```text
42
```

Include `meta.x` when the calculation needs compiler operations for
diagnostics, identifiers, types, bindings, source text or function bodies.
The [Meta Functions](meta-functions.md) chapter introduces these operations;
the [language reference](../reference/language.md#compile-time-calls-and-operations)
specifies them.

A helper can also receive a captured statement, a description of a type
(`TypeInfo`), or the exact source text of an argument (`Source`).
[Generating Code](generating-code.md#calling-a-meta-function-from-a-macro-body)
shows each.

Prefer source templates for generated code and meta functions for the
calculations that supply their arguments. Compile-time code is always x2c.
Lisp remains a runtime library for DSLs, such as the Lisp shell in
`examples/programs/lisp.x`.

### Generate several views from one table

A meta function can keep one table of facts from which small macros generate
enums, lookup tables, switch cases, declarations, and repetitive functions.
Changing the table then changes every generated form.

Use a table when the outputs repeat the same facts. Write names, types, and
status values explicitly so a reader can understand the generated code without
working through the generator. Keep unrelated outputs as direct source.

## Declare methods and converters before adoption

The compiler scans includes and file-scope `Unit` macros before parsing the
whole file. During that scan it loads included macro definitions, expands
the macros, and applies preceding top-level definitions when a macro expansion
needs them. Generated private helpers stay available in their source module.
Public declarations and protocol rows reach includers. The full parse binds
the retained result without rerunning the macro expansion.

A generated public function definition can complete a preceding prototype in
the same expansion when their canonical signature and ownership agree.

Put converter and public method prototypes before an adoption so that first
scan can classify the conformance and downstream code can discover the
functions. Included macro definitions survive intervening preprocessor
includes, so a definition can be included before the headers its invocations
need.

## Choosing the smallest tool

Use:

- a function for runtime computation;
- a meta function for compile-time calculation and compiler queries;
- a protocol for explicit participation in shared typed behavior;
- a macro for repeated source whose invocation has one obvious expansion;
- a decorator for uniform policy on one following expression or source item;
- direct source when generation would hide more than it removes.

Count the macro's definition as well as its calls: a useful macro reduces the
total, preserves useful diagnostics, and makes each binding clear.

For a complete generator built from these pieces, see [Automatic
Differentiation](autodiff.md): a `Type`-hole family for dual numbers, and
`Unit` decorators whose meta functions transform a function's typed code
into its derivative.

For the complete hole grammar, result validation, hygiene rules, limits, and
compiler operations, see [Compile-time macros in the language
reference](../reference/language.md#compile-time-macros).

## Where to go next

- [Meta Functions](meta-functions.md) shows how to run x2c during translation.
