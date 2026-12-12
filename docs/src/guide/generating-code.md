# Generating Code

A [`meta` function](meta-functions.md) can take the code being compiled as a
`List`, inspect it, and return new code for the compiler to insert. Read
[Compile-time Macros](macros.md) first. The macro declares
what code to capture; the `meta` function implements the transformation
in x2c. Include `meta.x` to use the compiler's operations: the methods of
`Code` and `Type`, and the `x2c_` helpers.

## Calling a meta function from a macro body

A macro body can call a meta helper with `$helper(args)`. Passing a captured
hole directly supplies its code to the helper; it does not evaluate the
future runtime expression. This form works for code transformations such as
the field query below. Complete captures also retain their source information
for text and location queries; constructed subtrees do not acquire it.

```x2c
#include "meta.x"

typedef struct Point { int x, y, z; } Point;

meta static List field_count(TypeInfo type) =>
  $!int{ $(((List) type.assoc(<fields>)).len()) };

macro Expression $probe.count(Expr $value) => $field_count($value);

int main(void) {
  Point p = { 1, 2, 3 };
  printf("count %d\n", $probe.count(p));
  return 0;
}
```

```text
count 3
```

The macro declares the holes and result kind. Its body calls the `meta`
function that performs the transformation.

`field_count` declares its parameter `TypeInfo`, so it receives a description
of the argument's type rather than its code. The compiler computes that
description at the `$` call:

```text
((name "Point") (kind struct) (type ("Point"))
 (fields (("x" (int)) ("y" (int)) ("z" (int)))) (methods ()))
```

Use `List.assoc` to read the parts of the type description.

- `name` gives the type's name, or `""` for an unnamed type.
- `kind` is `struct`, `union`, `enum`, `pointer`, `scalar`, or `other`.
- `type` is the canonical type.
- `fields` lists the named fields of a struct or union as `(name type)`
  rows in declaration order.
- `methods` lists the names of the type's direct dotted methods.

If a function needs both the code and its type, pass the same hole twice, as
`shape_reads` does below.

The function's result determines the expansion. A `List` that a
quotation built represents code. A typed quotation of one value, such as
`$!int{ $count }` or `$!String{ $name }`, is an expression holding that
value.

A `Stmt` macro can use the same arrow form. Its body is then the statement
`$helper(args);`, and the helper may return any statement that fits where
the macro is invoked, not only an expression:

```x2c
#include "meta.x"

meta static List repeated(List code) => %(block $code $code);

macro Stmt $sample.twice(Stmt $code) => $repeated($code);

int main(void) {
  int n = 0;
  $sample.twice(n += 2;);
  $sample.twice(if (n == 4) puts("four"););
  printf("%d\n", n);
  return 0;
}
```

```text
four
four
4
```

`repeated` receives each captured statement as code and returns a block
that holds it twice. The second invocation passes an `if` statement, which
an expression position could not accept. A `$helper(args);` statement in
an ordinary function may also return a statement. There, only an expression
node, a macro application, a quotation, or an identifier is code. A
`%(block ...)` such as the one `repeated` builds is data there and becomes a
runtime `List` value. A helper for ordinary code therefore returns
statements as a `$!{ ... }` quotation.

### Methods, source text, and embedded files

A `TypeInfo` parameter's `methods` part lists the type's direct dotted methods.
A generator can test for one and build the dotted call, which the compiler
resolves as it would the same call in source:

```x2c
#include "meta.x"
meta static List project_write(TypeInfo type, List receiver, List value) {
  List methods = type.assoc(<methods>);
  if (!methods.contains("write")) return %();
  return $!( $receiver.write($value) );
}
```

The list does not search delegate fields. A delegated result would also need the
field-projected receiver, which this operation does not return. Generated
dotted calls still use delegation during ordinary expression resolution.

To read the exact source text of a complete captured argument, declare
the parameter `Source` and use `Code.source_text`:

```x2c
#include "meta.x"
meta static String project_text(Source value) => Code.source_text(value);
macro Expression $project.source(Expr $value) => $project_text($value);

int main(void) {
  return strcmp($project.source(1 /* kept */ + 2),
                "1 /* kept */ + 2");
}
```

Passing a complete capture to a meta helper preserves the source information
for this query. Forwarding it through another source macro does too.
Constructing or selecting an AST subtree does not invent source text; use
`List.repr()` to render code data.

`x2c_embed_text` reads a regular text file into a compile-time String and
records it as a build dependency. A captured String literal retains the
caller's file location for resolving a relative path:

<!-- ignore: notice.txt is the external file being illustrated -->
```x2c,ignore
#include "meta.x"
meta static String project_notice(Source path) => x2c_embed_text(path);
macro Expression $project.notice(Literal $path) => $project_notice($path);

String notice = $project.notice("notice.txt");
```

A captured path stays relative to its caller even when the macro is defined
in an imported file. A project meta function also accepts an absolute
String path; a relative one needs the `Source` that locates it.

Empty files are valid. Directories, embedded NUL bytes, unreadable files and
files too large for a String are rejected.

## Source templates from meta functions

A Unit or Stmt macro used as an expression inside a meta function
constructs a deferred template invocation. Its arguments are values computed
by the meta function. The returned code expands when inserted into the
program, using ordinary macro substitution, scope and binding rules.
Expression macros retain their usual expansion behavior.

```x2c
macro Unit $sample.make_function(Name $name, Expr $result) {
  int $name(void) { return $result; }
}

meta static List build_function(String name, int n) {
  List node = $sample.make_function(name, n * 2);
  return $(node);
}

macro Unit $sample.make_answer() { @build_function("answer", 21) }

$sample.make_answer();
int main(void) {
  printf("%d\n", answer());
  return 0;
}
```

```text
42
```

The constructor returns one code node. The helper wraps it in a List because
`@` inserts a sequence of nodes. It does not return an already expanded
function declaration for the helper to inspect. Name, Type, parameter and
statement captures still follow the source macro's declared hole kinds.

A decorator can choose a template based on the function it captures. Here
the `meta` helper selects one of two named Stmt templates, then the decorator
inserts the selected invocation into the function body:

<div class="reading-wide">

```x2c
#include "meta.x"

static int calls = 0;

macro Stmt $sample.counted(Stmt @body) {
  calls++;
  @body
}

macro Stmt $sample.plain(Stmt @body) {
  @body
}

meta static List choose_body(List function) {
  List body = Code.body(function);
  String name = Code.name(function);
  List node = name == "tracked" ? $sample.counted(body) : $sample.plain(body);
  return $(node);
}

macro Decorator $sample.count_if_tracked(Function $function) {
  @choose_body($function)
}

$sample.count_if_tracked()
static int tracked(void) { return 7; }

$sample.count_if_tracked()
static int ordinary(void) { return 9; }

int main(void) {
  printf("%d %d %d\n", tracked(), ordinary(), calls);
  return 0;
}
```

```text
7 9 1
```

</div>

`choose_body` runs while the compiler expands the decorator. It reads the
captured function, computes the choice, and returns a deferred invocation.
The chosen template expands when the returned code is inserted. Its body
capture becomes the function's statements; `calls++` runs only when `tracked`
is called at runtime. The template names are known in source, while `meta`
chooses which one to use for each function.

The reverse gradient generator in `packages/autodiff/src/autodiff-macros.x`
uses this pattern.
Its `ad_reverse_with` returns an invocation of the `ad.gradient` source
macro. The macro contains the generated function declaration, tape storage,
reverse-pass label and cleanup. Meta helpers compute the parameter and
statement sequences. The macro owns the fresh scratch names and passes those
same names to the fragment helpers, keeping all generated references in the
intended function scope.

## Quoting code with `$!`

If a `meta` function uses a template only once, you can write it inline as a
quotation. Use `$!( expression )` for an expression and `$!{ items }` for
statements. For other kinds of code, put the category before the braces, as
in `$!Unit{ ... }` or `$!Field{ ... }`.

Within the quotation, `$name` inserts the value of the local variable
`name`. Its first use determines what it supplies. A syntax position takes
syntax. A number, String, or Symbol becomes a literal. Use `@name` to splice
a local `List` or `$(expression)` to insert a computed value.

<div class="reading-wide">

```x2c
#include "meta.x"

meta static List numbered(List subject, List arms) {
  Array cases = [];
  int index = 0;
  foreach (List arm in arms) {
    cases.push($!{ if ($subject == $index) $arm });
    index++;
  }
  return cases.list_free();
}

macro Stmt $sample.choose(Expr $subject, Stmt @arms) {
  @numbered($subject, $arms)
}

int main(void) {
  int pick = 1;
  $sample.choose(pick, printf("zero\n");, printf("one\n");, printf("two\n"););
  return 0;
}
```

```text
one
```

</div>

A quotation works like an anonymous macro applied immediately to the locals
its body names. The arguments are the syntax or values in those locals.
Declarations in the body are private to the expansion. Other names resolve
at the point of insertion. Once applied, the quotation retains nothing from
the function.

In templates, quotations, and runtime list literals, `$` inserts a single
value and `@` splices a sequence. To insert a quotation into a `%(...)`
list, first assign it to a local, then insert the local with `$`. Native C
varargs still use `...`.

You can splice `@name` into call arguments, braced initializers such as `$!(
{ @items } )` or `(T){ $first, @rest }`, and array literals such as
`%[@items]`. For map entries, write `%{$(@rows)}`.

A quotation expands when the compiler binds, splices, or resolves the code.
You can return it, pass it to a slot, or insert it in another quotation. If
you build expression syntax by hand, you can put a quotation in a call's
argument list or a declaration initializer. The compiler expands it when it
resolves that expression.

A local declared `Type` fills a type position, which lets a quotation
declare a variable whose type it computes:

```x2c
meta static List counter(String name) {
  Type type = %(unsigned);
  return $!{ $type $name = 0; };
}
```

A `Type` spells C type keywords such as `unsigned` and `char`, and the `*`
of a pointer, as Symbols. It spells every other type name as a String:
`%("String")`, `%(* "Point")`, `%(struct "Tag")`. `%(String)` holds an
`Atom`, so it is an error where it fills a type. The compiler reports
`type name 'String' must be a String: write %("String")`.

### Holes that name an expression

A `$name` hole needs a local. When the value is a field, an element, or the
result of a call, `$(expression)` inserts it without one:

```x2c
#include "meta.x"

typedef struct Call { List callee; List arguments; Type result; } Call;

meta static List scaled_call(List callee, List a, List b) {
  Call d = {.callee = callee, .arguments = $(a, b), .result = %(int)};
  return $!( ({
    $(d.result) value = $(d.callee)(@(d.arguments));
    value * $(d.arguments.len());
  }) );
}

macro Expression $sample.scaled(Expr $f, Expr $a, Expr $b) =>
  $scaled_call($f, $a, $b);

static int sum(int a, int b) => a + b;

int main(void) {
  printf("%d\n", $sample.scaled(sum, 2, 5));
  return 0;
}
```

```text
14
```

The parentheses hold ordinary code of the function that contains the
quotation.
The function evaluates each `$(...)` once, when it evaluates the quotation,
before the quotation builds its code. Holes are evaluated in the order they
are written. Names in the parentheses resolve where the quotation is written.
A name that the quotation's body declares is not visible there,
because the body is code for another place. A `$(...)` hole therefore means
the same as a local declared just before the quotation and named with `$`:

```x2c
~#include "x2c.x"
~#include "meta.x"
~#include <assert.h>
~typedef struct Call { List callee; List arguments; } Call;
meta static List expression_holes(Call d) {
  return $!( $(d.callee)(@(d.arguments)) );
}

// The same call with named holes:
meta static List named_holes(Call d) {
  List callee = d.callee;
  List arguments = d.arguments;
  return $!( $callee(@arguments) );
}
~meta static List sample_call(List callee, List a, List b, int named) {
~  Call d = {.callee = callee, .arguments = $(a, b)};
~  return named ? named_holes(d) : expression_holes(d);
~}
~macro Expression $sample.call(Expr $f, Expr $a, Expr $b, Expr $named) =>
~  $sample_call($f, $a, $b, $named);
~static int sum(int a, int b) => a + b;
~int main(void) {
~  int first = $sample.call(sum, 2, 5, 0);
~  int second = $sample.call(sum, 2, 5, 1);
~  assert(first == 7 && second == 7);
~  return 0;
~}
```

The expression's declared type gives the hole its kind, as a local's type
does. A `Type` expression fills a type position, as `$(d.result)` does
above. A `String`, `int`, or `Symbol` expression inserts a literal, so
`$(d.arguments.len())` inserts `2`. A `List` expression inserts the syntax it
holds. `@(expression)` splices a `List`, like `@name`. Each `$(...)` or
`@(...)` is a separate hole, even when two are spelled alike.

Because `$(` is a hole in a quotation's code, a quotation cannot spell the
evaluated List constructor there. Build that List from a percent literal
with runtime insertions instead: `$!( %( $(a) $(b) ) )` generates a List of
the runtime `a` and `b`. A `${key: value}` in a quotation's code is an
evaluated Map in the generated code, not a hole; its names resolve where the
code lands.

A `$(...)` belongs to the innermost quotation that contains it. To put one
quotation's code inside another, write the inner quotation as a hole:
`$!( $inner * $($!( $a - $one )) )` builds the inner code first and inserts
it.

Inside a `%(...)`, `%[...]`, `%{...}`, or `%"..."` literal in a quotation's
body, `$(...)` keeps its literal meaning: it inserts a value when the built
code runs. Inside that insertion the code position returns, so
`$($(expression))` there inserts a value that the function computes:

<!-- ignore: a meta function fragment without its includes -->
```x2c,ignore
$!( %(answer $(calculate())) )      // calculate() runs in the built code
$!( %(answer $($(amount + 1))) )    // amount + 1 runs while building
```

A template Array splices a computed sequence through the same
code boundary: `%[$(@(items))]`. This constructs template slots; ordinary
Arrays and Maps do not support runtime splicing. A List's `@(expression)`
still runs when the generated program constructs that List.

Literal characters need no new staging operator. Write an ordinary string
such as `"$ @"`, or `%"\$ @"` for a percent string. Quoted atom escapes
such as `%(\$ \@)` preserve sigils as data.

A computed `$(...)` hole works only in quotations. A named template has no
function to evaluate it in; it computes with a `$meta(...)` call, which runs
where it expands. In a named template's code, `$(a, b)` is an evaluated
List in the generated code.

<a id="code-that-knows-its-type"></a>

### Code with an explicit type

Normally the compiler determines the type of a quoted expression when it
binds the code at the point of insertion. You may need the type sooner, or
you may use the code somewhere the compiler never binds it again. In either
case, write the type between `$!` and the braces that enclose the
expression.

<!-- ignore: a meta function fragment without its includes -->
```x2c,ignore
meta static List doubled(List value) {
  List twice = $!double{ $value * 2 };
  // Code.type(twice) is (double) already.
  return twice;
}
```

`$!T{ expression }` builds the expression where it is written and gives it
the type `T`. `T` is one identifier that names a type, such as `int` or
`String`. Put any other type in parentheses: a type of several words, as in
`$!(unsigned long){ ... }` or `$!(char *){ ... }`, or a `Type` local or
`$(...)` hole whose value is the type, as in
`$!($result){ $callee(@arguments) }`. A kind name such as `Unit` or
`Type` after `$!` always names a kind, so a type spelled like one also takes
parentheses: `$!(Type){ ... }`.

A typed quotation states the type the code has. It converts nothing, so
write a cast inside the braces when the code needs one.

The rest of the code is built the way a quotation builds it, with two
differences:

- Nothing is bound. Holes keep the syntax their locals hold, a binding
  becomes a reference to it, and a number, String, or Symbol becomes a
  literal. A number keeps its exact value and type, and a String is a
  String literal when `T` is `String`. A `@items` sequence makes each
  number, String, or Symbol it holds a literal in the same way. A name the
  expression reads without
  declaring stays a name and is bound wherever the code is bound, if it is
  bound at all.
- The code declares nothing. A typed quotation has no expansion to keep
  names private to, so a name it needs comes from a hole, such as a local
  that holds `x2c_ident("total")`. For the same reason it applies no
  template; build that code first and insert it. Inside another quotation,
  write a typed quotation as a hole: `$($!int{ $b })`.

Only the outermost expression receives `T`. Inner expressions carry no type
until something binds them. Write `T` exactly: the compiler trusts it as it
trusts the type a typed call already carries.

A typed reference to a binding the function holds is the shortest form:
`$!($type){ $binding }` is the expression that reads `binding` as a `type`.

### Types and parameters

A quotation can also build a type or one parameter. `$!Type{ ... }` holds a
type written as a cast writes it. It builds the `Type` List that a `Type`
local holds:

```x2c
~#include "x2c.x"
~#include "meta.x"
~
typedef struct Point { int x; int y; } Point;

meta static String point_types(void) {
  Type point = $!Type{ Point };
  Type pointer = $!Type{ const $point * };
  Type reader = $!Type{ int (*)($point *) };
  return point.repr() + " " + pointer.repr() + " " + reader.repr();
}
~
~int main(void) {
~  printf("%s\n", $point_types());
~  return 0;
~}
```

```text
("Point") (* const "Point") (* (func ((* "Point"))) int)
```

A `Type` local or a `$(...)` hole of type `Type` stands for a type in the
braces. The declarator around it builds a new type from it, so
`$!Type{ const $point * }` is a pointer to a constant `Point`. A type name
keeps its spelling: `$!Type{ String }` is `%("String")`.

`$!Param{ ... }` holds one parameter declaration. Put the parameters in a
function with a sequence hole:

```x2c
~#include "x2c.x"
~#include "meta.x"
~
meta static List sum_function(String name, int count) {
  Array params = [];
  List total = $!( 0.0 );
  for (int i = 0; i < count; i++) {
    List x = x2c_ident(%"x$i");
    params.push($!Param{ double $x });
    total = $!( $total + $x );
  }
  List declared = params.list_free();
  List function = $!Unit{ double $name(@declared) { return $total; } };
  return $(function);
}
macro Unit $sample.define_sum(Literal $name, Literal $count) {
  @sum_function($name, $count)
}
$sample.define_sum("sum3", 3);   // sum3(1.0, 2.0, 3.5) is 6.5
~
~int main(void) {
~  printf("%g\n", sum3(1.0, 2.0, 3.5));
~  return 0;
~}
```

```text
6.5
```

Both build their List where they are written, as a typed quotation does.
Nothing binds them until the function that holds them is bound. The braces
may not declare a name of their own. A parameter takes its name from a hole,
so the body reads it through the same `x2c_ident(...)` local. There is no
`$!Decl{ ... }`, because `$!{ ... }` and `$!Unit{ ... }` already build
declarations.

<a id="what-the-compiler-answers"></a>

## Compiler queries

`lib/meta.x` declares the compiler operations. An operation on a value is
a method of its type: `Code` for captured code and `Type` for a semantic
type. The rest are `x2c_` helpers with no value to act on, such as
`x2c_ident`, `x2c_invocation_line` and `x2c_diagnostic_fail`. Code is built
with quotations, so the module declares no constructors.

`x2c_ident`, `Code.name`, `Code.binding_spelling`, `Type.parts`,
`x2c_diagnostic_fail` and `x2c_diagnostic_warn` work in every `meta`
function. The queries that read the compiler's symbol table, such as
`Code.type`, `Type.fields` and `Type.resolve`, also work in every `meta`
function: the compiler evaluates a project function's query while the call
waits, using the state at the call's site. `TypeInfo` and `Source`
parameters still deliver a description in one argument. The operations
are grouped here by the task, not by signature; the
[module reference](../library/modules/meta.md) lists every declaration, and
the [language reference](../reference/language.md#compile-time-calls-and-operations)
gives their semantics.

### Building code

A quotation builds the code, and a typed quotation of
one value, such as `$!int{ $count }`, is the literal expression that holds
it. `x2c_ident` checks a name and returns identifier code, which a
quotation uses where the code reads the name:

```x2c
#include "meta.x"

meta static List call_of(String callee, List argument) {
  List name = x2c_ident(callee);
  return $!( $name($argument) );
}

macro Expression $probe.twice(Expr $value) => $call_of("twice", $value);

static int twice(int n) => n * 2;

int main(void) {
  int n = 21;
  printf("twice %d\n", $probe.twice(n));
  return 0;
}
```

```text
twice 42
```

<a id="asking-about-types-and-fields"></a>

### Querying types and fields

A `meta` function receives a type as a
`TypeInfo` parameter, described above, or uses the compiler
queries below. `Code.type` returns the canonical `Type`
of an expression or binding. `Type.fields` returns the named fields
of a struct or union `Type`, each as a metadata row whose first element is
the field name. `Type.layout`, `Type.resolve` and
`Type.is_value` provide further type information for generated code.
`Type.parts` reads only the `Type` it receives.
`Type.resolve_member` identifies which field or method a member access
selects. This information is stored in the compiler's symbol table, so a
macro body cannot derive it from the code it captured.

### Source text and location

A `Source` parameter contains a captured hole and its original text, in the
form `((text T) (file F) (syntax S))`. Use `Code.source_text` to read the
text or `Code.binding_spelling` to get the name used in a declaration.

If the capture is a `String` literal naming a file, `x2c_embed_text` reads
that file and records it as a translation dependency. The path is relative
to the source file containing the literal. You can also pass an absolute
`String` path.

To locate the macro call, use `x2c_invocation_file`, `x2c_invocation_line`,
and `x2c_invocation_column`.

### Failing with a diagnostic

`x2c_diagnostic_fail` reports a message at
the invocation and stops the expansion. It does not return. Use it when the
argument is wrong in a way the macro can see:

```x2c
#include "meta.x"

meta static List one_word(Source node) {
  String text = Code.source_text(node);
  if (text.contains(" "))
    x2c_diagnostic_fail("this argument must be one word");
  return $!String{ $text };
}

macro Expression $probe.word(Expr $value) => $one_word($value);

int main(void) {
  int seconds = 90;
  printf("word %s\n", $probe.word(seconds));
  return 0;
}
```

```text
word seconds
```

The helper receives the complete capture with its source text, which
`Code.source_text` reads. A computed subtree is code data, not a new source
capture, and cannot be passed as a `Source`.

Writing `$probe.word(seconds * 2)` instead reports the message at that
invocation:

```text
sample.x:15:23: macro: this argument must be one word
  printf("word %s\n", $probe.word(seconds * 2));
                      ^
```

`x2c_diagnostic_fail_at` reports under a category, such as `<macro>` or
`<type>`, at a node the macro received, such as one captured statement,
instead of at the invocation.

### Placing code beyond the result

Use `x2c_enclosing` to get the syntax around a macro invocation. You can
request the initialized `<declarator>`, the block item (`<statement>`), the
`<function>`, or the `<unit>`.

Use `x2c_place` when you need to add code outside the expansion result. The
placement specifies where the code belongs.

- `%(after-statement)` follows the declarator or block item.
- `%(block-exit)` runs on every subsequent exit from the block, as a
  `defer` at that point would.
- `%(function-entry)` follows the parameters and precedes the first
  statement. Multiple placements keep their original order.
- `%(unit-support KEY)` adds a file-scope declaration once per key.
- `%(unit-init)` adds code to the unit's initialization.

In a lambda body, a macro places entry code in the function containing the
lambda. A `$rewrite` rule that runs while the compiler lowers the lambda
body places it in the lambda's own function.

In a `defer` finalizer, a macro places entry code in the function containing
the `defer`. The compiler rejects an attempt to place entry code from a
`$rewrite` rule while lowering the finalizer, because the finalizer runs as
a separate callback.

If expansion fails, no placed code remains. To declare a name in placed code
and use it in the result, call `x2c_binding_fresh(role)`. The compiler names
the binding. For `%(unit-support KEY)`, use `x2c_binding_for(KEY, role)` so
that every use of the same key in the unit refers to the same binding.

Here the counter runs after each statement that traces a value.

```x2c
#include "meta.x"

static int traced = 0;

meta static List trace_after(List value) {
  x2c_place(%(after-statement), $!{ traced++; });
  return value;
}

macro Expression $trace(Expr $value) => $trace_after($value);

int main(void) {
  printf("%d %d\n", $trace(1), traced);
  printf("%d\n", traced);
  return 0;
}
```

```text
1 0
1
```

`$auto` is written this way: it places a release after the declarator it
initializes, and the declaration checks that the expansion is its complete
initializer before it binds that release.

### Rewriting statements and operators

A `$rewrite` rule can match an `if`, `while`, `do`, `for`, `return`, a
block, or an expression statement. A replacement can include the source
statement. The compiler lowers that source once. The cleanup pass owns
`defer`.

Operator rules can match assignments to variables and fields, native
prefix operators, and native postfix operators. Match the operand type to
restrict a rule to your own type. For example, a rule for `Level += int`
can pass the address of the selected `Level` and the increment to a
function that bounds the result.

### Rewriting a function definition

The `$rewrite` decorator in `rewrite.x` registers a `meta` function as a
rule for the code its macro builds. To match function definitions, use a
`Unit` macro whose body is one function definition or a single `Function`
hole.

The compiler offers each program definition to the rule once, after binding
and type checking and before lowering the body. This includes definitions
your own `meta` code places or returns. A `meta` function that uses only the
runtime library also has a runtime form, an ordinary C function in its unit.
The rule receives that definition too.

The compiler skips definitions it creates during lowering. These include
lambda functions, `defer` cleanup functions, `Func` adapters, protocol
forwarding methods, and the compiler's own replacement definitions.
Statements from your program inside those functions still reach the
statement rules.

Return the original definition to decline a match, or return a replacement.
The compiler offers a replacement to the other rules and lowers it as
written. It never sends the replacement back to the rule that produced it.

If a pattern specifies a return type, as in `int $name(...)`, the compiler
tries it only on definitions with that return type and storage. It tries
these rules before rules with a hole in that position.

```x2c
#include "rewrite.x"

static int entries = 0;

macro Unit $any_function(Function $function) { $function }

$rewrite($any_function)
meta Code count_entries(Code function) {
  if (!Code.name(function).startswith("counted_")) return function;
  match (function) case %(function ?type ?declarator ?):
    return %(function $type $declarator
      (block $($!{ entries++; }) @(Code.body(function))));
  return function;
}

int counted_next(int x) { return x + 1; }

int main(void) {
  counted_next(1);
  counted_next(2);
  printf("%d\n", entries);
  return 0;
}
```

```text
2
```

The compiler's shipped components lower language features with the same
`$rewrite` decorator. A program definition spelled like a shipped
component's `meta` function or helper is a separate definition: shipped
rules and templates resolve their own names to the copies the compiler
links.

## Functions that need the compiler

Compiler queries exist only inside a compiler. A `meta` function that
calls one, directly or through another `meta` function, therefore has no
valid runtime form, and the compiler emits no definition for it. A body
containing a source-template constructor is also compile-time-only, as are
its meta callers. A call to
one from a runtime body is diagnosed where it is written. Calling
`one_word` from an earlier section at run time gives:

```text
sample.x:19:22: macro: 'one_word' can only be called at compile time
    List n = one_word(node);
                     ^
  note: reason: it reaches a compiler operation, so no unit emits a
  definition for it; call it from a macro or another meta function
```

In the complete shape example below, `shape_names` and `shape_reads` construct
source code and have no runtime forms. The consumer uses their returned code.

A `meta` function that needs no compiler query, like `poly` above,
keeps both forms and is emitted normally.

## A complete example

This example uses two source files. `shape.x` holds the `meta` functions and
the macros that call them. `shape_fields` reads the fields from the `TypeInfo`
the compiler sends. `shape_names` and `shape_reads` turn those fields into code.

```x2c
#include "meta.x"

/* The named fields of a struct-typed expression, in declaration order. */
meta static List shape_fields(TypeInfo type) => type.assoc(<fields>);

/* One `String` literal holding those field names, comma separated. */
meta List shape_names(TypeInfo type) {
  Array names = [];
  foreach (List field in shape_fields(type)) names.push(field.car());
  return $!String{ $(String.join(", ", names)) };
}

/* `{ p.x, p.y, p.z }`, built from the fields rather than written out. */
meta List shape_reads(List receiver, TypeInfo type) {
  Array reads = [];
  foreach (List field in shape_fields(type)) {
    String member = field.car();
    reads.push($!( $receiver.$member ));
  }
  List items = reads.list_free();
  return $!( { @items } );
}

macro Expression $shape.names(Expr $value) => $shape_names($value);

macro Expression $shape.reads(Expr $value) => $shape_reads($value, $value);
```

The second file includes `shape.x` and uses its public macros. The include
also makes its nonstatic meta functions available.

<!-- ignore: this program includes the shape.x file above -->
```x2c,ignore
#include "meta.x"

#include "shape.x"

typedef struct Point { int x, y, z; } Point;

int main(void) {
  Point p = { 2, 3, 4 };
  int reads[3] = $shape.reads(p);
  printf("names %s\n", $shape.names(p));
  printf("reads %d %d %d\n", reads[0], reads[1], reads[2]);
  return 0;
}
```

```text
names x, y, z
reads 2 3 4
```

The field names never appear in the program. The compiler supplied them, and
the `meta` functions built `"x, y, z"` and `{ p.x, p.y, p.z }` from them.

## Where to go next

- [Deriving Record Mappings](deriving-records.md) shows how to generate
  conversions from a struct's fields.
