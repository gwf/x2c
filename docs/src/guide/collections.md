# Strings, Lists, Arrays, and Maps

x2c keeps C's `char *`, `struct`, and `malloc`, and adds four runtime data
types: `String`, `List`, `Array`, and `Map`. Much of the compiler and runtime
is built with them.

Four rules apply throughout this chapter:

- Brackets and braces evaluate. `[a, b]` builds an `Array` and
  `{key: value}` builds a `Map` from ordinary x2c expressions. Only a bare
  identifier key is quoted, as an `Atom`. `$(a, b)` builds a `List` of
  evaluated elements, and `${key: value}` evaluates every key.
- Percent quotes. The delimiter after `%` selects the literal grammar for
  the contents: `%"..."`, `%(...)`, `%[...]`, `%{...}`, or `%<...>`.
- Dollar unquotes. Inside quoted `List`, `String`, `Array`, or `Map`
  content, `$name` or `$(expression)` inserts one ordinary x2c value.
- `String` and `List` are immutable and canonical: equal values share
  storage. `Array` and `Map` are mutable: each object has its own identity,
  even when its contents equal another's.

All four are represented by C pointers and can be boxed into `Var`, so they
can share a heterogeneous container. See [Values and Var](values.md) for
boxing and conversion.

## Array and Map literals

A bracket in operand position builds an `Array`, and a brace whose entries are
`key: value` builds a `Map`. Elements, values, and keys are ordinary x2c
expressions, except that a bare identifier key is an `Atom`:

```x2c
int port = 8080;
String host = "localhost";

Array ports = [80, 443, port];
Map server = {host: host, port: port, tags: ["web", <public>]};
Map empty = {};

printf("%s %s %d\n", ports.repr(), server[<host>].repr(), empty.len());
```

```text
[ 80, 443, 8080 ] "localhost" 0
```

Write `<public>` for a symbol value. Put a computed key in parentheses, as
in `{(host): port}`.

`[]` always creates a fresh `Array`. The meaning of `{}` depends on where
you use it. A `Map` or `Var` destination gets a fresh empty `Map`, and an
`Array` destination gets a fresh empty `Array`. For a struct or scalar, `{}`
is the C zero initializer.

Wherever x2c expects a `String`, you can use a plain string literal. You can
also call methods directly on a literal. For example, `"x2c".len()` is `3`.

### Evaluated Lists and Maps

Parentheses in C group and call, so a plain `(a, b)` is a comma expression,
whatever its destination. `$(a, b, ...)` builds a `List` instead: each
element is one ordinary x2c expression, and its value is converted to one
`Var` element. `$()` is the empty `List`, also written `%()` and called
`nil`; it is the null pointer. A trailing comma is allowed, as in
an Array literal.

A natural Map reads a bare identifier key as an `Atom`. `${key: value}` reads
every key as an expression, so a variable key supplies its value:

```x2c
String key = "answer";
int n = 42;

List row = $(key, n + 1, [n]);
Map natural = {key: n};
Map evaluated = ${key: n};

printf("%s %s %s\n", row.repr(), natural.repr(), evaluated.repr());
```

```text
("answer" 43 [ 42 ]) { <key>: 42 } { "answer": 42 }
```

The compiler evaluates each element, key, and value once, in source order. A
nested `List` counts as one element. To insert its elements individually,
splice it with `@name` or `@(expression)`, just as in a quoted `List`. If
`xs` is `%(1 2)`, then `$(0, @xs, xs)` produces `(0 1 2 (1 2))`.

To make a comma expression a single element, put parentheses around it as in
`$((prepare(), value), other)`.

`${}` always creates an empty `Map`. The meaning of `{}` still depends on
its destination. Within `${...}`, a nested `{...}` still quotes a bare
identifier key. Write `${...}` again to evaluate the nested keys.

The table compares the default forms and their explicit quoting or evaluation
prefixes:

| Source form | Result | Reading rule |
| --- | --- | --- |
| `%(a b)` | `List` | Quoted data; bare names are `Atom`s. |
| `$(a, b)` | `List` | x2c expressions, converted to `Var` elements. |
| `[a, b]` | `Array` | x2c expressions. |
| `%[a, b]` | `Array` | Quoted data with comma separators. |
| `{a: b}` | `Map` | A bare identifier key is an `Atom`; the value is an expression. |
| `%{a: b}` | `Map` | Quoted keys and values. |
| `${a: b}` | `Map` | Keys and values are x2c expressions. |

The percent forms below quote their contents. Use them for symbolic data
such as ASTs, patterns, and configuration trees, where the names are the
content.

## Percent literals

In operand position, `%` followed by a literal delimiter is the quoting
sigil. The delimiter selects both the result type and the grammar used
inside it. "Quoted" means a literal grammar is reading the contents. It does
not mean every percent form holds unevaluated symbolic data.

| Form | Builds | Element syntax |
| --- | --- | --- |
| `%"text"` | `String` | quoted text, with `$name` / `$(expr)` unquote |
| `%(a b c)` | `List` | quoted symbolic content; bare names are `Atom`s |
| `%<a b c>` | `SymbolSet` | quoted literal `Symbol`s only |
| `%[a, b, c]` | `Array` | quoted comma-separated values |
| `%{k: v, k: v}` | `Map` | quoted key/value pairs |

The empty forms are `%""`, `%()`, `%<>`, `%[]`, and `%{}`.

```x2c
List codes = %(200 301 404);
Array queue = %[10, 20, 30];
Map status = %{200: "ok", 404: "missing"};
String greeting = "hello, world";

printf("%s %s %s %s\n",
       codes.repr(), queue.repr(), status.repr(), greeting.repr());
```

```text
(200 301 404) [ 10, 20, 30 ] { 200: "ok", 404: "missing" } "hello, world"
```

The four forms print differently. `repr` is the readable representation for
each type, and the `List` form round-trips through the Lisp reader
(`Lisp.read`).

For numbers, `repr` includes the C suffix for the boxed type when one
exists. For example, it prints `5u` for an `unsigned`, `5l` for a `long`,
and `0.1f` for a `float`. It uses the shortest decimal spelling that
preserves a floating-point value.

The Lisp reader accepts the printed `int` and `double` forms unchanged. It
does not recognize the suffixes on other numeric types.

### Quoted data and x2c expressions

Inside `%(...)`, `%[...]`, and `%{...}`, a bare spelling is an `Atom`,
an exact, case-sensitive name. Use `$name` to insert one identifier expression
or `$(expression)` to insert any other x2c expression.

```x2c
int radius = 3;

List named = %(radius);      // one Atom whose text is "radius"
Array named_too = %[radius]; // the same Atom in an Array
Array valued = %[$radius];   // one element holding the number 3
List inserted = %($radius);

printf("%s %s %s %s\n", named.repr(), named_too.repr(),
       valued.repr(), inserted.repr());
```

```text
(radius) [ <radius> ] [ 3 ] (3)
```

These forms quote symbolic data such as ASTs, patterns, and configuration
trees, where the names are the content. A short `Atom` uses the compact
`Symbol` representation; a longer one retains its exact spelling in an
`<lsym>`. To put an x2c value in that quoted content, unquote it with `$name`
or `$(expression)`.

Bare `(...)`, `[...]`, and `{...}` nest `List`, `Array`, and `Map` data inside
any of these collection forms. Bare `"..."` is an x2c `String`, with the same
interpolation and escape rules as `%"..."`. `$("...")` instead inserts an
ordinary C string expression. Arrays and Maps have no splice form.

A quoted context applies to nested bare delimiters, so
`%(record (name ada) [red, green] {state: ready})` holds quoted data at every
level. Once an insertion enters x2c, the natural forms apply again:
`%(record $([red, green]))` holds an `Array` of two variable values. A
`${key: value}` element in quoted data is an evaluated `Map`, not an
insertion.

### Inserting and splicing into List literals

`%()` supports four insertion forms:

- `$name` inserts one value named by an identifier.
- `$(expression)` inserts one value from an arbitrary expression.
- `@name` splices a `List`'s elements into the surrounding `List`.
- `@(expression)` splices the `List` an expression produces.

```x2c
String name = "quartz";
List tail = %(3 4);

List one = %(mineral $name);
List computed = %(len $(name.len()));
List spliced = %(1 2 @tail);
List reversed = %(1 2 @(tail.reverse()));

printf("%s\n%s\n%s\n%s\n",
       one.repr(), computed.repr(), spliced.repr(), reversed.repr());
```

```text
(mineral "quartz")
(len 6)
(1 2 3 4)
(1 2 4 3)
```

`$` leaves `List` grammar, parses and evaluates one x2c expression, converts
the result to one `List` value, and returns to `List` grammar. `@` makes the
same crossing and splices the evaluated `List`'s elements instead of inserting
one value. The identifier forms are the short versions of the parenthesized
expression forms.

The parentheses after `$` hold one expression, so a comma there is C's comma
operator: `%(head $(prepare(), value))` inserts only `value`, after calling
`prepare`. Inside that expression, `$(...)` is again an evaluated `List`. With
`x` equal to `7`:

| Source | Value |
| --- | --- |
| `%(head $x)` | `(head 7)` |
| `%(head $(x))` | `(head 7)` |
| `%(head ($x))` | `(head (7))` |
| `%(head $($(x)))` | `(head (7))` |

With `xs` equal to `%(7 8)`, `%(head $(xs))` holds a nested `List`, while
`%(head @(xs))` is `(head 7 8)`.

### Lisp reader prefixes in List literals

A `List` passed directly to `Lisp.eval` can use the familiar reader prefixes
instead of spelling out their names:

```x2c
~int main(void) {
~auto lisp = Lisp.new();
lisp.set_global("tail", %(3 4));
List result = lisp.eval(%(`(1 ,(+ 1 1) ,@tail)));
~return result == %(1 2 3 4) ? 0 : 1;
~}
```

That literal constructs the same data as
`%(quasiquote (1 (unquote (+ 1 1)) (unquote-splicing tail)))` and evaluates
to `%(1 2 3 4)`. `'` is `quote` the same way, so `%('foo)` is
`%(quote foo)`. A `List` literal reads these prefixes as Lisp source does, and
evaluation gives each form its meaning. `$` and `@` are x2c interpolation
and splicing, performed while constructing the `List`.

Parentheses delimit the x2c expression being unquoted. Nested calls, indexing,
assignments, conditional expressions, and other parentheses stay part of
that expression:

```x2c
String name = "quartz";
String source = "feldspar";
int count = 0;
List called = %(result $(name.upper().len()));
List assigned = %(result $(count = source.len()));
```

Inside `%()`, `$name(...)` reads differently. `$name` inserts one value, and
the following `(...)` is a nested symbolic `List`. Write `$(name(...))` when
the unquoted expression is a runtime call. Inside `%""`, parentheses after
`$name` are text, so the same runtime call is again `$(name(...))`.

Nested `(...)` in `%()` stays quoted `List` data. Bare `"..."`, `[...]`, and
`{...}` switch to `String`, `Array`, and `Map` literals. All four retain quoted
data syntax, and `String` takes `$` unquote the way `%"..."` does:

```x2c
String source = "quartz";
List shapes = %(
  (nested symbolic list)
  "len=$(source.len())"
  [$(source.len()), 2]
  {name: $source}
  $(source.upper())
);
```

Do not repeat the `%` sigil on those. A bare `%` inside `%()` is an `Atom`, so
`%(k %"txt")` is the three elements `k`, `%`, and `"txt"`. Write
`%(k "txt")`.

### Atom spellings inside Lists

A bare name in `%()` is an `Atom` and preserves its exact bytes, however long.
The `Atom` is a compact `Symbol` when the encoding reproduces those bytes, and
the private `<lsym>` representation otherwise. Do not write `<ready>` inside
a `List`. `ready` produces the same compact value, and a long bare name keeps
its full spelling.

The C preprocessor skips names inside a literal. For example, after `#define
ROWS 64`, the list `%(ROWS 4)` still contains `(ROWS 4)`. Reading its first
element as a number gives you the numeric value of the `Symbol`.

To insert 64, unquote a typed expression such as `%($((long) ROWS) 4)`. The
cast supplies the type. Writing `$ROWS` alone leaves the type unknown
because the x2c type checker never sees the preprocessor's replacement text.

The compiler warns if a bare name in a literal matches an earlier
object-like `#define` in the same unit. It cannot issue that warning for
macros in included C headers.

Angle brackets quote text that `List` syntax would read as another kind of
value. `1` is an integer, `<1>` is the `Symbol` `1`, and `<"a b">` quotes a
`Symbol` containing a space. The escaped bare `Atom` spellings `\x31` and
`a\ b` produce those same `Symbol`s. An angle spelling that does not fit the
compact encoding is rejected instead of becoming an `<lsym>`. `<"">` is the
empty `Symbol`, which has no bare `Atom` spelling.

```x2c
List names = %(ready VeryLongExactName 1 <1>);
printf("%s %s\n", names.getindex(0).tag().str(),
                   names.getindex(1).tag().str());
```

```text
symbol lsym
```

[Symbols and Atoms](symbols.md) covers the two representations and when to
use each.

### Ordered Symbol sets

`%<...>` declares a closed, immutable set of compact `Symbol`s. Its source
order is also its dense numeric order, starting at zero:

```x2c
SymbolSet colors = %<red green blue>;

printf("%d %d %d\n",
       colors.index(<green>),
       colors.contains(<blue>),
       colors.index(<orange>));
```

```text
1 1 -1
```

Bare entries are `Symbol`s, so write `%<red green blue>` rather than
`%< <red> <green> <blue>>`. Angle brackets still spell a `Symbol` explicitly.
A member whose spelling is not a bare word is quoted, and the quotes may hold
the `>` that would otherwise end the literal:

```x2c
SymbolSet assignments = %<"+=" "<<=" ">>=">;
```

Interpolation and splicing are not supported. Every member must be known
when the file is compiled. Two spellings that encode as the same `Symbol` are a
compile-time duplicate error.

`index` maps a `Symbol` to its source-order integer and returns `-1` for a
nonmember. `contains` is the corresponding membership test. `getindex` maps an
integer back to its `Symbol`, accepts negative indexes, and returns zero when
out of range. A `SymbolSet` also supports `foreach (Symbol value in colors)` in
source order. `<blue> in colors` is the operator spelling of that test: a
`SymbolSet` adopts the one-member `Contains(T)` protocol, so the
[`in` operator](../reference/language.md#membership-with-in) reaches it
without the set becoming a boxed `Var` container.

The compiler generates a perfect hash and the ordered `Symbol` table as one
read-only byte string. A lookup computes one candidate index and checks the
`Symbol` stored there. It does not allocate, initialize a runtime table, or
search the set. The byte string has static lifetime, so a literal is valid in
file-static declarations and public inline code.

### String interpolation

`%"..."` quotes text. `$name` and `$(expression)` unquote one value when its
type converts to `String`. Text after `$name` stays text, so a call needs the
parenthesized form, as in `%"answer: $(calculate(x))"`. `@` is ordinary text
in a `String`, and an unescaped `${` there is an error: write
`$(${key: value})` to insert an evaluated `Map`.

```x2c
String who = "world";
String greeting = %"hello, $who";
String shouted = %"$(who.upper())!";
printf("%s %s\n", greeting, shouted);
```

```text
hello, world WORLD!
```

Supported native numeric expressions interpolate directly:

```x2c
String who = "world";
printf("%s\n", %"$who has $(who.len()) bytes");
```

```text
world has 5 bytes
```

An already-boxed `Var` interpolates through its `String` conversion, the same
text `str()` returns. Extract the native value to interpolate it as that type
instead:

```x2c
Var answer = 42;
printf("%s\n", %"answer=$(answer.integer())");
printf("%s\n", %"boxed=$(answer)");
```

```text
answer=42
boxed=42
```

`$(...)` unquotes one x2c expression inside a quoted `List`, `String`, `Array`,
or `Map`. Inside it, a `meta` call inserts a compile-time result into a quoted
collection:

```x2c
~meta static int answer(void) => 40 + 2;
List generated = %($($answer()));
Array generated_array = %[$($answer())];
```

The outer `$(` unquotes from `List` grammar into x2c. The inner `$answer()` is
read in x2c as a `meta` call, just as `$macro(...)` is a macro invocation.
None of these parser meanings change Lisp `quote` or `quasiquote`. `%!`
is still the lambda-literal prefix, and `%` between two operands is still
modulo.

Percent strings are byte strings. They may span physical lines, and their
`\x`, `\u`, and `\U` escapes consume one or two hexadecimal digits instead
of C's fixed escape widths. C `"..."` literals keep C rules. The escape table
is in [the language reference](../reference/language.md).

### File-static literals

A file-static x2c object can keep its literal beside its declaration:

```x2c
static String endpoint = %"$scheme://example.test";
static String scheme = "https";
static List labels = %(service $scheme $endpoint);
static Array routes = [endpoint];
static Map route_by_name = %{default: $endpoint};
static Var boxed_labels = %(boxed $scheme);
```

The compiler builds these values once in the translation unit's guarded
initializer. Cached immutable pieces are ready before the assignments, and
referenced file-static objects are assigned before their dependents, so a
forward reference such as `endpoint` to `scheme` is valid. A referenced
object without `static`, or a cycle among the declarations, is diagnosed at
compile time.

## Immutable versus mutable

### List and String are canonical

`cons` canonicalizes `List`s: constructing the same head and tail twice returns
the *same cell*. `String.intern` canonicalizes non-empty `String`s the same
way. Equal content means an identical pointer, and equality is a pointer
compare.

```x2c
List literal = %(1 2 3);
List built = cons(1, cons(2, cons(3, NULL)));
printf("same cell: %d\n", literal == built);
printf("nil is the null pointer: %d\n", %() == NULL);
```

```text
same cell: 1
nil is the null pointer: 1
```

`List` and `String` operations do not mutate their input. They return new
canonical structure, sharing whatever they can:

```x2c
List x = %(1 2 3);
List longer = x.append(%(4));
printf("x=%s longer=%s\n", x.repr(), longer.repr());
```

```text
x=(1 2 3) longer=(1 2 3 4)
```

You can hand a `List` or `String` to any function without copying it, store it
in several places, and use it as a `Map` key. Nothing can change it under
you.

### Array and Map are objects

`Array.new`, `Map.new`, `[]`, and a `{}` whose destination is a collection
each produce a fresh allocated object with its own identity. Two separately
written empty literals are two different `Array`s. Assigning one to another
variable aliases it.

```x2c
Array a = [1, 2, 3];
Array alias = a;
Array copy = a.copy();
alias.push(4);
printf("a=%s alias=%s copy=%s\n", a.repr(), alias.repr(), copy.repr());
printf("distinct empty literals: %d\n", [] === []);
```

```text
a=[ 1, 2, 3, 4 ] alias=[ 1, 2, 3, 4 ] copy=[ 1, 2, 3 ]
distinct empty literals: 0
```

Mutating operations return the same object. For example, `array.sort()`
sorts `array` in place:

```x2c
Array numbers = [5, 3, 9, 1];
Array sorted = numbers.sort();
printf("numbers=%s  same object=%d\n", numbers.repr(), sorted === numbers);
```

```text
numbers=[ 1, 3, 5, 9 ]  same object=1
```

`Array.reverse` behaves the same way. `Array.copy`, `Array.concat`,
`Array.map`, and `Array.getslice` return new `Array`s. The generated
[Array reference](../library/modules/array.md) says which operations mutate
and what identity each returns.

### Empty values are not all alike

```x2c
String empty = "";
List nil = %();
Array none = [];
Map blank = {};
printf("empty String is null: %d  nil is null: %d\n",
       empty == NULL, nil == NULL);
printf("empty Array allocated: %d  empty Map allocated: %d\n",
       none != NULL, blank != NULL);
```

```text
empty String is null: 1  nil is null: 1
empty Array allocated: 1  empty Map allocated: 1
```

The empty `String` and the empty `List` *are* the null pointer. An empty
`Array` or `Map` is an allocated object. `Null` is not a valid empty `Array` or
`Map` value, and boxing a null pointer with either tag breaks an invariant.

Emptiness tests follow from that. A bare condition on `String`, `List`,
`Array`, or `Map` uses its `truth` protocol member, so every empty collection
is false even when an empty `Array` or `Map` owns storage. Compare the pointer
when you are asking about the allocation instead of the content:

```x2c
Array none = [];
Var boxed = none;
printf("pointer test: %d   boxed truthiness: %d\n",
       none != NULL, boxed ? 1 : 0);
printf("static truthiness: %d   len test: %d\n",
       none ? 1 : 0, none.len() == 0);
```

```text
pointer test: 1   boxed truthiness: 0
static truthiness: 0   len test: 1
```

### Equality and identity are explicit

```x2c
Array left = [1, 2];
Array right = [1, 2];
printf("array structural: %d  identity: %d\n",
       left == right, left === right);

Map a = {k: 1};
Map b = {k: 1};
printf("map structural: %d  identity: %d\n", a == b, a === b);
```

```text
array structural: 1  identity: 0
map structural: 1  identity: 0
```

`Array.equal` and `Map.equal` compare contents, and `==`/`!=` call them.
They compare elements and values with `==`, so two numbers compare as their
native values do in C. `===`/`!==` are the identity operators for typed
objects and boxed `Var` values; two numbers are identical when they have the
same type and the same bits. Boxed `Array` and `Map` hashing is
identity-based, so they make poor `Map` keys:

```x2c
Map by_list = {};
by_list[%(1 2)] = "found";
printf("List key, rebuilt: %s\n", by_list[cons(1, cons(2, NULL))].repr());

Map by_array = {};
by_array[[1, 2]] = "found";
printf("Array key, equal contents: %s\n", by_array[[1, 2]].repr());
```

```text
List key, rebuilt: "found"
Array key, equal contents: void
```

Key your `Map`s with `String`s, `Symbol`s, `Atom`s, or numbers. Those compare
by content. Keys compare by `Var.equal`, which agrees with `Var.hash`, so a
number key also keeps its type: `3` and `3L` are two keys although
`3 == 3L`. Searching a `List` or `Array` with `index`, `contains`, `count`,
or `assoc` uses `==` instead, so it finds `3` when given `3L`.

```x2c
Map by_number = {};
by_number[3] = "int";
by_number[3L] = "long";
printf("keys: %d  [3] == [3L]: %d\n", by_number.len(), [3] == [3L]);
```

```text
keys: 2  [3] == [3L]: 1
```

For a `List` key, both `List.equal` and `List.hash` use the exact bits of
the head and the identity of the tail. Because cells are canonical, this
takes constant time.

For small numbers, `Symbol`s, `Atom`s, canonical `String`s, and nested
`List`s, the bits in the `Var` identify the content. For an `Array` or a
`Map`, they identify the object's address.

The same distinction matters for wide numbers. A `Var` stores the address of
a `Scope`-owned box for a `long`, `unsigned long`, `long long`, `unsigned
long long`, or `long double`. If you build two lists by boxing the same
`long` twice, the boxes have different addresses. The lists are different
keys.

```x2c
Var first = Var.box_long(5l);
Var second = Var.box_long(5l);
Map counts = {};
counts[$(first)] = "boxed";

printf("same number, rebuilt key: %s\n", counts[$(second)].repr());
printf("small number key: %s\n", %(5) == %(5) ? "matches" : "differs");
```

```text
same number, rebuilt key: void
small number key: matches
```

Key on the number itself, or on a `String` or `Symbol` spelling of it, when a
value that wide has to be part of the key.

`==` on two `List`s is the same test, boxed in a `Var` or not, so it keeps
numeric types apart even though `==` on two numbers follows C:
`%(1 2) == %(1L 2L)` is 0, while `(Var) 1 == (Var) 1L` is 1. Pattern
[literals](match.md#literals) compare numbers the same way.

## Working with Lists

A `List` is a canonical cons chain, as in Lisp. `car` gives the head, `cdr`
gives the tail, `nil` is `NULL`, and the composed accessors `cadr`, `caddr`,
`cddr`, and the rest are available.

```x2c
List form = %((op add) (args 1 2) (flag on));
printf("head: %s\n", form.car().repr());
printf("second: %s\n", form.cadr().repr());
printf("args value: %s\n", form.assoc(%(args).car()).repr());
printf("length: %d\n", form.len());
```

```text
head: (op add)
second: (args 1 2)
args value: 1
length: 3
```

`List.assoc` treats the `List` as an association list of `(key value ...)`
pairs and returns the `cadr` of the first matching pair. `List.get` dispatches
on the key: integers index, anything else does an `assoc` lookup. `assoc`,
`index`, and `contains` match with `==`, so `1.0` finds the pair keyed by
`1`, which a `Map` keyed by `1` would not.

The functional `List` operations take `Func`. A fixed nonvariadic function or
function pointer converts automatically, and you can pass a capturing lambda
directly. Each element is supplied as a value. The first callback invocation
rejects a reference parameter, so the callback never receives an alias into
`List` storage. Empty inputs do not invoke or
arity-check the callback. The
[language reference](../reference/language.md#lambdas) has the conversion and
lifetime rules.

```x2c
List numbers = %(1 2 3 4);
List doubled = numbers.map(%!(x) => x * 2);
List big = numbers.filter(%!(x) => x > 2);
Var total = numbers.foldl(0, %!(a, b) => a + b);
printf("%s %s %s\n", doubled.repr(), big.repr(), total.repr());
```

```text
(2 4 6 8) (3 4) 10
```

A null callback raises `<bad-arg>` through `Func` only when an operation
needs to call it. This rule applies to `map`, `filter`, `foldl`, `map2`,
`scan`, `find`, `any`, and `all` wherever `List`, `Array`, `String`, or
`Iter` provides them. Lisp nil callbacks follow the same rule.

Empty inputs require no call. On an empty input, `find` returns `void`,
`any` returns false, and `all` returns true. A fold with a `void` seed and a
single element returns that element without invoking the callback. The
exception is `zip_with`, which yields two-element `List`s when the callback
is null.

Transformations and folds keep the callback's `Var` result. The predicates
`List.filter`, `List.find`, `List.any`, and `List.all` apply `Var`
truthiness, so they accept more than an `int` result. Direct functions,
function-pointer values, and capturing lambdas all use the same methods.

The other operations are `reverse`, `concat`, `last`, `index`, `contains`,
`sort`, `unique`, `head`, `tail`, `flatten`, `flatten_all`, `sublis`,
`array`, and `str` / `repr`. `List.len` walks the chain, so it is O(n). Do
not call it inside a loop over the same `List`.

You cannot write through a `List` index; see
[Indexing and slicing](#indexing-and-slicing) below. For scratch state you
mean to mutate, use an `Array`.

[Pattern Matching](match.md) takes `List`s apart using the same `%()` notation,
with `?binder` and `*binder` holes naming the parts.

### Typed cons chains

`typed-list.x` declares seven `List`s whose car always carries one known tag:
`ListChar`, `ListShort`, `ListInt`, `ListFloat`, `ListDbl`, `ListString`, and
`ListSymbol`. They are typedefs of `List` sharing its canonical pool, so a
typed chain and the plain literal that spells it are the same cells, and `%()`
builds one when that is the declared type. An element of the wrong tag raises
`<no-convert>`.

They give you typed methods, not more speed. `cons` is still a pool probe.
Use `typed-array.x` for indexing or bulk numeric storage, and these for
sharing, canonical identity, or a chain.

```x2c
#include "typed-list.x"

int main(void) {
  ListInt values = %(4 5 6);
  printf("car=%d last=%d\n", values.car(), values.last());

  int total = 0;
  for (ListInt cursor = values; cursor; cursor = cursor.cdr())
    total += cursor.car();
  printf("total=%d\n", total);

  ListString words = %("alpha" "beta");
  List widened = values;
  printf("first=%s widened=%s\n", words.car(), widened.str());
  return 0;
}
```

```text
car=4 last=6
total=15
first=alpha widened=( 4 5 6 )
```

`car` and `last` return the element type. The structural methods inherited
from `List` return `Self`, so `cdr`, `reverse`, `sort`, `append`, `head`,
`tail`, and the slices keep the typed spelling without generated wrappers,
and a walk never reconverts. `car` of `nil` is the element's zero, not `void`.
There is no `long` family, because `Var.box_long` allocates a `Scope`-owned box:
a cell would outlive its car and every `cons` would miss the pool.

These types inherit List bracket reads: `values[0]` returns a `Var`. Use `car`
for the family's native element type and `nth_cdr` for a tail. Predicate-only
`filter` keeps the typed spelling, since it cannot replace an element.
Operations such as `map`, whose callbacks can produce new values, need a
widening assignment to `List`, as above.

## Working with Strings

A canonical `String` is an interned `char *`. It is NUL-terminated, so it
passes straight to `printf("%s", ...)` and to any C function that takes a
string. Every operation works on bytes: lengths, indices, slices,
padding, case conversion, and iteration. `String` does not decode Unicode
characters.

```x2c
String line = "  name = x2c  ";
String trimmed = line.strip();
List halves = trimmed.partition(" = ");
printf("[%s] -> %s\n", trimmed, halves.repr());
printf("upper=%s find=%d startswith=%d\n",
       trimmed.upper(), trimmed.find("="), trimmed.startswith("name"));
```

```text
[name = x2c] -> ("name" " = " "x2c")
upper=NAME = X2C find=5 startswith=1
```

By default `strip`, `lstrip`, and `rstrip` remove whitespace. You can also
pass the literal `NULL` to select whitespace, or supply a `String` of
characters to remove. Take care with an empty `String`. Even when its value
is `NULL`, an argument of type `String` selects no characters, so the input
stays unchanged.

`partition` returns a three-element `List` containing the text before the
separator, the separator itself, and the text after it. Both `split` and
`split_lines` return lists of strings. Use `split_lines()` to remove line
endings or `split_lines(1)` to keep them.

The optional last argument in `split(sep, limit)` and `replace(old,
replacement, limit)` limits the number of changes. Omit it or supply a
negative value to process every occurrence.

`startswith` and `endswith` accept any number of alternatives. They return
true if any alternative matches and false if you supplied none. You can
splice a list of alternatives into the call, as in
`name.endswith(@suffixes)`.

Use `words()`, `lines()`, or `splits(sep)` to pass fields directly to
`foreach`. To join the fields you collected with `split`, call `String.join`
on the separator.

```x2c
List parts = "a:b:c".split(":");
printf("%s -> %s\n", parts.repr(), "-".join(parts));
```

```text
("a" "b" "c") -> a-b-c
```

Numeric parsing reports success separately from the result:

```x2c
long value;
if ("42".try_long(value)) printf("parsed %ld\n", value);
if (!"abc".try_long(value)) printf("rejected abc\n");
if (!"4x".try_long(value)) printf("rejected 4x\n");
```

```text
parsed 42
rejected abc
rejected 4x
```

`try_long` and `String.try_double` require the whole string, apart from
surrounding whitespace, to be the number, so `4x` is rejected instead of read
as 4. [`String.try_long`](../library/modules/string.md#String.try_long) and
[`String.try_double`](../library/modules/string.md#String.try_double) list
the signs, radix prefixes, and floating forms each one accepts.

Concatenation with `+` produces a canonical `String`. Comparing a `String`
with a C string literal using `==` or `!=` promotes the literal to `String`
and compares their contents:

```x2c
String built = "hello" + ", world";
printf("%s  %d\n", built, built == "hello, world");
```

```text
hello, world  1
```

The literal may appear on either side and may be parenthesized. A `char *`
variable or another C pointer expression keeps native pointer comparison;
convert it to `String` explicitly when you want content comparison. The
identity operators `===` and `!==` also keep pointer comparison and do not
promote literals.

### Building text

Canonical `String`s are immutable, so repeated `+` in a loop allocates and
interns at every step. There are two better tools.

[`String.malloc`](../library/modules/string.md#String.malloc) creates a
transient mutable buffer in the active canonical-value pool. It becomes a
canonical `String` only when `String.intern_free` finalizes it. Bracket
assignment on a `String` is rejected, because writing through a canonical
`String` would corrupt every equal `String` that shares its storage. Bind the
buffer to a `char *` to write it with native indexing, write the terminating
NUL yourself, then finalize it with `String.intern_free`:

```x2c
String buf = String.malloc(6);
char *bytes = buf;
for (int i = 0; i < 5; i++) bytes[i] = 'a' + i;
bytes[5] = '\0';
String canonical = buf.intern_free();
printf("%s %d\n", canonical, canonical == "abcde");
```

```text
abcde 1
```

Write bytes that way only into such a buffer. To change one byte of a
canonical `String`, use the copy-producing
[`String.withindex`](../library/modules/string.md#String.withindex).

For anything longer, use `Buffer`. It grows, it tracks indentation, and a
`String` destination calls `Buffer.str` for the finished canonical `String`.
`Buffer.new()` defaults to zero padding; `Buffer.new(4)` makes `pad()` write
four spaces.

```x2c
Buffer out = Buffer.new();
foreach (int item in [1, 2, 3]) {
  out.write("item ");
  out.printf("%d", item);
  out.newline();
}
String report = out;
out.free();
printf("%s", report);
```

```text
item 1
item 2
item 3
```

`String.free` releases a transient buffer early and does nothing to a
canonical process-lifetime `String`. See [Scopes and Lifetime](memory.md) for
what owns what.

## Working with Arrays

An `Array` is a growable contiguous sequence of `Var`. Use it for indexed
mutation, a stack, a queue, or scratch storage. `Array.len` is O(1) and
returns a `size_t`.

```x2c
Array stack = [];
stack.push(1);
stack.push(2);
stack.push(3);
Var top = stack.take_last();
stack[0] = 100;
printf("%s top=%s len=%zu\n", stack.repr(), top.repr(), stack.len());
```

```text
[ 100, 2 ] top=3 len=2
```

The positional operations are `push`, `take_last`, `shift`, `unshift`,
`insert`, `remove`, and `splice`; searching is `index`, `find`,
`contains`, and `count`; and there are `map`, `map2`, `foldl`, `sort`,
`reverse`, `concat`, `copy`, and `join`. `index`, `contains`, and `count`
compare with `==`, so two numbers compare as their native values do in C:
`[1, 1.0, 1L].count(1)` is 3.

Use `index(value)` to find the first equal element's zero-based position. It
returns `-1` if there is no match. Use `find(predicate)` to get the first
matching element as a `Var`. Test the result with `is void` because zero,
false, and NULL can all be matches.

Both `Array` and `List` support these operations. Searching leaves the
collection unchanged and borrows the matched value. Typed arrays use native
equality for `index` and box the result of `find` as their iterators do.

`Iter` also provides `find`. Predicates use ordinary `Var` truth. A null
predicate raises `<bad-arg>` on the first element. On an empty input, `find`
returns `void` without calling the predicate.

```x2c
Array array = [10, 20, 30];
List list = %(10 20 30);
Func over_ten = %!(int value) => value > 10;
printf("%d %d index=%d\n", array.find(over_ten).int(),
       list.find(over_ten).int(), array.index(20));
```

```text
20 20 index=1
```

Use `sort_by` to order by a computed key, or `sort_with` for a comparator.
Both preserve the input order of ties. Arrays change in place and return the
same object; Lists return a sorted copy. `sort()` uses `Var.compare` and does
not promise stable ties.

```x2c
Array rows = [];
rows.push(%(2 "first"));
rows.push(%(1 "low"));
rows.push(%(2 "second"));
rows.sort_by(%!(List row) => row.car());
// (1 "low"), (2 "first"), (2 "second")
List descending = %(3 1 2).sort_with(
  %!(int left, int right) => right - left);
```

[`Array.sort_by`](../library/modules/array.md#Array.sort_by) and
[`Array.sort_with`](../library/modules/array.md#Array.sort_with) give the
callback order, the comparator contract, and what a failing callback leaves.

`Array.map`, `Array.map2`, and `Array.foldl` accept the same `Func` values
as the `List` operations and pass elements by value. `String.filter` and
`String.map` do the same for bytes. Each byte is boxed from `char`,
predicates use `Var` truthiness, and `String.map` converts the result to
`int` before rejecting NUL and storing the byte.

The shared `Block` protocol also supplies `pop`, `truncate`, and `free`.
`pop` discards the final element and returns nothing; use `take_last` when
the removed value is needed. `truncate` shortens the `Array` without changing
its identity, and `free` releases its storage before the owning scope ends.

```x2c
Array items = ["a", "c"];
items.insert(1, "b");
items.unshift("start");
Var gone = items.remove(0);
printf("%s removed=%s\n", items.repr(), gone.repr());
printf("index of b is %d, joined %s\n", items.index("b"), items.join("-"));
```

```text
[ "a", "b", "c" ] removed="start"
index of b is 1, joined a-b-c
```

`Array` also carries binary min-heap helpers, which turn it into a priority
queue without a second data structure:

```x2c
Array heap = [];
heap.heap_push(30);
heap.heap_push(10);
heap.heap_push(20);
printf("smallest first: %s\n", heap.heap_pop().repr());
```

```text
smallest first: 10
```

`Array.push` rejects `void`, and so does the counted construction used by
non-empty Array literals. Raw `Null` is `Array` data. An out-of-range read
returns `void`. `Array` has no status-bearing read. A write that cannot be
performed raises `<bad-arg>`: `setindex` or `insert` at an out-of-range
index, or `setindex`, `push`, `unshift`, or `insert` on a null `Array`.

### Generate a packed array

Choose an element type `T` that requires at most pointer alignment.
On each target, `_Alignof(T) <= _Alignof(Block)` must hold. A record can
be larger than a pointer and still meet this requirement.

```x2c
typedef struct Coordinate { int x, y; } Coordinate;
$array.of(Coordinates, Coordinate);
~int main(void) {
auto Coordinates points = Coordinates.new();
points.push((Coordinate){ 3, 4 });
points.at(0)->x = 8;
printf("%d %d\n", points.data()[0].x, points[0].y);
~return 0;
~}
```

```text
8 4
```

`data()` returns the native element pointer. `at(i)` returns the address
of an element. Both views borrow storage. A resize can invalidate them.
Use a valid nonnegative index for `at(i)` and bracket indexing. `try_get`
checks the index and accepts negative positions.

A generated array uses its existing Block representation. It consumes no
family tag by default and can still convert to a boxed Block. Request
`box: 1` for a family tag and converters, or `tag: <name>` to select
the tag. Boxing requires a conversion to Var for the element type.

When you export a boxed array, the runtime also exports nested `Array`,
`Map`, `List`, `String`, `Var` and exportable record elements into the
destination context. A raw pointer still refers to the original storage.

### Generate a native map or set

As with packed arrays, choose key and value types that require at most
pointer alignment. For each type `T`, check that
`_Alignof(T) <= _Alignof(Block)` on each target.

```x2c
$map.of(Scores, String, unsigned);
$set.of(Names, String);
~int main(void) {
auto Scores scores = Scores.new();
auto Names names = Names.new();
names.insert("Ada");
scores["Ada"] += 3u;
printf("%u %d\n", scores["Ada"], "Ada" in names);
~return 0;
~}
```

```text
3 1
```

A set stores each key once. `insert(key)` and `del(key)` report whether
membership changed. `a.unite(b)` adds the members of `b` to `a`.
`a.intersect(b)` and `a.difference(b)` return new sets.
`a.is_subset(b)` checks whether every key in `a` also appears in `b`.
Native record keys supply `hash` and `equal` methods. If you
[derive these methods](deriving-records.md#record-keys), request both in
one `$derive` call.

For generated maps and sets, the default comparison matches `float` and
`double` keys if they compare equal numerically or have the same `Var`
representation. Positive and negative zero name the same key. A `Var`
preserves the bits of a `float`, so distinct `float` NaN payloads can name
different keys. Boxing a `double` maps all NaNs to one representation.
Inserting a second `double` NaN therefore updates the same map entry.
Array elements and map values still use ordinary floating-point equality.

New map and set families support the same `box: 1` and `tag:` options
as generated arrays. Two statically typed containers compare by content.
Boxed containers from these new families compare and hash by identity, so
a boxed handle remains a valid Map key when its contents change.

With `$set.of(Names, String, box: 1);`, assigning a `Var` to `Names` uses
`.names_payload()`. A different tag gives you NULL, which indicates an
absent set. The explicit reader `.names()` raises `<no-convert>` for a
different tag. An empty `Names.new()` tests false but has storage and
accepts new members.

### Packed typed Arrays

`typed-array.x` declares seven `Array`s whose elements use a concrete field
rather than `Var`: `ArrayChar`, `ArrayShort`, `ArrayInt`, `ArrayLong`,
`ArrayFloat`, and `ArrayDbl` hold native scalars, and `ArrayString` holds
canonical `String` pointers. Each stores its elements packed, at the width
of the C type, and carries the same positional, slicing, searching, and
`Block` operations that `Array` does. An Array literal builds one when that is
the declared type, so `ArrayInt counts = [1, 2, 3];` packs the literal; an
element that is not a number raises `<no-convert>`.

For a packed array, `numbers[i]` compiles to the same indexed load or store
as a C pointer to the element type. The compiler inserts no null or bounds
check and does not count negative indices from the end. An index outside the
array has undefined behavior.

```x2c
#include "typed-array.x"

int main(void) {
  ArrayDbl samples = ArrayDbl.new();
  for (int i = 0; i < 4; i++) samples.push(i * 0.5);
  samples[3] = samples[3] * 2.0;

  double total = 0.0;
  for (int i = 0, n = (int) samples.len(); i < n; i++) total += samples[i];
  printf("len=%zu total=%.2f\n", samples.len(), total);
  return 0;
}
```

```text
len=4 total=4.50
```

Bound the loop with `len`, as above. When the index may be out of range,
`try_get` is the checked read. It returns zero and leaves its output
untouched instead of reading past the end, and it normalizes a negative index
against the length the way `Array` does.

```x2c
#include "typed-array.x"

int main(void) {
  ArrayInt values = ArrayInt.new();
  values.push(10);
  values.push(20);

  int found = -1;
  int present = values.try_get(1, found);
  printf("%d %d\n", present, found);
  present = values.try_get(5, found);
  printf("%d %d\n", present, found);
  present = values.try_get(-1, found);
  printf("%d %d\n", present, found);
  return 0;
}
```

```text
1 20
0 20
1 20
```

The other members keep their checks. `push`, `insert`, `remove`,
`take_last`, `shift`, and the slicing operations raise on a bad argument or
an empty receiver, and the slice bounds normalize negatives. Only the bracket
is raw. A typed `Array` boxes into a `Var` and iterates, so
`foreach (Var item in numbers)` and dynamic indexing through a `Var` receiver
both work. The dynamic bracket reaches the same raw member.

Packed `Array`s cross a `Context` or `Thread` boundary like other values;
[Contexts and Threads](contexts-and-threads.md#use-a-context-for-bounded-work)
gives the export rules.

With native operands, `values[i] += 1`, `values[i] <<= 2`, and
`values[i]++` compute as C does for the element type and compile to the one
instruction the operator names. The element promotes, overflow wraps, a
narrow element truncates a result too wide for it, and a signed right shift
keeps the sign. Three failures are kept, since they turn a hardware trap
into something you can catch: integer `/= 0` and `%= 0` raise `<div-zero>`,
a shift count outside the promoted width (`int`, or `long` for `ArrayLong`)
raises `<bad-shift>`, and `%` or a bitwise operator on a float element
raises `<bad-types>`. Each raises before storing, so a failed update leaves
the element as it was.

With a `Var` right operand, a numeric element follows the same rules as a
scalar of its type. For example, if `values` is an `ArrayInt` and `factor`
is a `Var` holding `1.5`, `values[i] *= factor` changes `12` to `18`. The
conversion to `int` applies to the product.

In 0.17.0, keep the array in a variable of its declared type for this
update. If a `Var` named `v` holds the array, `v[i] *= factor` converts
`1.5` to `1` before multiplying and leaves `12` unchanged.

An `ArrayChar` *store* loop has an extra cost: it cannot keep the element base
in a register, because a byte store may alias any object, including that base.
Wider element types and reads are unaffected. For a loop that is nothing but
byte stores, bind `array.bytes` to a `char *` and write through that.

## Working with Maps

A `Map` is a mutable grouped hash table from `Var` keys to `Var` values.
Keys and values are both `Var`, so a `Map` can be heterogeneous.

```x2c
Map counts = {};
List words = %("to" "be" "or" "not" "to" "be");
foreach (String w in words)
  counts[w] += 1;
printf("%s\n", counts.repr());
```

```text
{ "to": 2, "be": 2, "or": 1, "not": 1 }
```

Numeric `+=` treats an absent destination as zero, inserts the right-hand
side, and returns the stored value, so `counts[key] += 1` counts in one call.
The first value takes the right-hand side's numeric tag, and later updates
keep that stored tag.

Only numeric `+=` initializes. A missing or `void` right-hand side, a
nonnumeric right-hand side, and every other compound operator require an
existing destination. Inserting the first value is a structural `Map` change
and may invalidate an outstanding traversal.

`getdefault` reads with a fallback and inserts nothing. `setdefault` inserts
the fallback and returns it. `contains` reports presence whatever the stored
value is, and `key in map` is the operator spelling of that same test, as it
is for a `List`, an `Array`, and a `String`. `copy` and `merge` combine
`Map`s.

Nested literals work, and `Symbol`s make readable keys for fixed schemas:

```x2c
Map config = {
  name: "x2c",
  targets: ["c"],
  limits: {depth: 8}
};
printf("%s\n", config.repr());
printf("targets is an Array: %d\n", config[<targets>] is Array);
```

```text
{ <name>: "x2c", <targets>: [ "c" ], <limits>: { <depth>: 8 } }
targets is an Array: 1
```

### Map lookup, deletion, and traversal

`Map.get` and bracket reads return `void` for a missing key. The `try_`
operations report presence separately from the value and leave the output
pointer untouched on failure.

```x2c
Map ages = {"ada": 36, "grace": 45};
ages["alan"] = 41;

Var found;
if (ages.try_get("ada", found))
  printf("ada is %s\n", found.repr());
if (!ages.try_get("nobody", found))
  printf("nobody is absent\n");

printf("bracket read of a missing key: %s\n", ages["nobody"].repr());

Var removed;
if (ages.try_del("alan", removed))
  printf("removed alan=%s remaining=%u\n", removed.repr(), ages.len());
```

```text
ada is 36
nobody is absent
bracket read of a missing key: void
removed alan=41 remaining=2
```

To traverse a `Map`, initialize a cursor to zero and pass it to
`Map.try_next`. The function reports success separately from the key and
value it writes. This lets you distinguish an entry with a raw `Null` key
from the end of the traversal.

```x2c
Map ages = {"ada": 36, "grace": 45};
unsigned cursor = 0;
Var key, value;
while (ages.try_next(cursor, key, value))
  printf("%s -> %s\n", key, value.repr());
```

```text
ada -> 36
grace -> 45
```

The entries appear in hash-table order. That order can change when the hash
changes. Sort the entries before printing when the order matters.

`Map.get`, `Map.del`, and the bracket forms are wrappers over
these calls. `Map.set` and bracket writes are fail-fast and reject a `void`
key or value.

Inserting or deleting invalidates outstanding cursors and iterators.
Finish traversing, or collect what you need first, before changing the table's
structure. Missing values and exhaustion are reported differently across the
library; check each operation's documented result before assuming `void`
means absent.

### Iterating a Map

A `foreach` over a `Map` yields each value. Two binders yield the key and
the value. With native loop types, the loop does not allocate:

```x2c
Map ages = {"ada": 36, "grace": 45};
foreach ((String key, int value) in ages)
  printf("%s -> %d\n", key, value);
```

```text
ada -> 36
grace -> 45
```

[Iteration](iteration.md#what-you-can-iterate) covers the `Map` iterators
and traversal order.

### Packed typed Maps

`typed-map.x` declares four `Map`s whose keys and values use concrete fields
rather than `Var`. `MapIntInt` and `MapLongDouble` store native numeric
scalars; `MapStringString` stores canonical `String` pointers, and
`MapStringInt` stores a canonical `String` key against a native `int`. Each
carries the same lookup, defaulting, update, deletion, traversal, `copy`, and
`merge` operations that `Map` does. A Map literal builds one when that is the
declared type, converting every key and value to the field type; an entry that
cannot be converted raises `<no-convert>`.

Typed Maps use the grouped hash storage that the
[`Map` design notes](../library/modules/map.md#design-notes) describe. The
representation does not change lookup, ownership, or traversal contracts.

```x2c
#include "typed-map.x"

int main(void) {
  MapIntInt counts = {1: 2, 3: 4};
  counts.updateindex(1, <+>, 10);
  counts.set(5, 25);

  MapStringString label = {"name": "x"};
  label.updateindex("name", <+>, "2c");

  int out = 0;
  printf("one=%d present=%d\n", counts.get(1), counts.try_get(5, out));

  unsigned cursor = 0;
  int key, value, total = 0;
  while (counts.try_next(cursor, key, value)) total += value;
  printf("entries=%u total=%d\n", counts.len(), total);
  printf("label=%s\n", label.get("name"));
  return 0;
}
```

```text
one=12 present=1
entries=3 total=41
label=x2c
```

These types adopt `protocol Var`, so their `getindex`, `setindex`,
`updateindex`, and `postfixindex` members also provide bracket reads, writes,
compound updates, and numeric postfix updates. Numeric values use native
arithmetic with native operands. For a `Var` operand or receiver, numeric
maps follow the [packed array rules](#packed-typed-arrays), including the
limitation on updates through a `Var` receiver. For `MapStringString`,
`<+>` concatenates, and both postfix operators raise `<bad-op>`.
In all four families `<+>` initializes an absent key from the
right-hand side, and every other update requires an existing one. If a
numeric `+=` cannot convert the initial value, the key stays absent.

Packed `Map`s cross a `Context` or `Thread` boundary under the same
[export rules](contexts-and-threads.md#use-a-context-for-bounded-work).

The element type has no `void`, so absence is reported another way. `get`,
`getindex`, `del`, `postfixindex`, and the updates that require a destination
raise `<bad-arg>` on a missing key where `Map` would return `void`. Use
`try_get`, `try_del`, and `try_next` for status, or `getdefault` for a
fallback.

## Indexing and slicing

Native C arrays and pointers keep C indexing. `Array`, `List`, `String`, and
`Map` also define `value[...]`.

A typedef alias such as `typedef List Row;` keeps its base type's bracket
reads.

```x2c
Array digits = [0, 1, 2, 3, 4, 5];
List letters = %(a b c d);
String text = "sphinx";

printf("%s %s %s\n",
       digits[0].repr(), digits[-1].repr(), letters[1]);
printf("%c %c\n", text[0], text[-1]);
printf("out of range: %s\n", digits[99].repr());
```

```text
0 5 b
s x
out of range: void
```

For `Array`, `List`, and `String`, a negative index counts from the end. An
out-of-range `Array` or `List` read returns `void`, as does a bracket lookup
of a missing `Map` key.

A successful `String` read returns one byte as an `int` between 0 and 255.
This leaves `-1` for an out-of-range read on every platform, even where a
plain `char` is signed.

The packed numeric `Array`s are the exception on both counts. Their bracket is
raw native indexing, with no bounds test and no negative-index rule. See
[Packed typed Arrays](#packed-typed-arrays).

Writing is where the immutable/mutable split shows up in the syntax:

- `array[i] = value` and `map[key] = value` are supported. Unlike a read,
  `array[i] = value` with `i` out of range raises `<bad-arg>`, as
  `array[i] += value` does.
- `list[i] = value` is rejected by the compiler.
- `string[i] = ch` is rejected, because a canonical `String` is immutable.
  Use the copy-producing `String.withindex`, or bind a transient
  `String.malloc` buffer to a `char *` and write through that pointer.

<!-- ignore: `List` has no indexed assignment; this is a compile error -->
```x2c,ignore
List letters = %(a b c);
// xform: type List does not support bracket assignment
letters[0] = "z";
```

Slicing is `value[start:stop:step]`, available on `Array`, `List`, and
`String`. Any of the three parts may be omitted. One shared runtime call
normalizes negative bounds and negative steps, so the rules are identical
across the three types. A zero step raises `<bad-arg>`, including on an empty
collection.

A slice returns the same type as its receiver. Slicing an `Array` gives a
new `Array`, a `List` gives a new `List`, and a `String` gives a new `String`.
The result is a fresh value, and slices do not alias.

```x2c
Array digits = [0, 1, 2, 3, 4, 5];
Array first_three = digits[:3];
Array every_other = digits[::2];
Array backwards = digits[::-1];

List letters = %(a b c d);
List middle = letters[1:3];

String text = "sphinx";
String tail = text[2:];

printf("%s %s %s\n",
       first_three.repr(), every_other.repr(), backwards.repr());
printf("%s %s\n", middle.repr(), tail.repr());
```

```text
[ 0, 1, 2 ] [ 0, 2, 4 ] [ 5, 4, 3, 2, 1, 0 ]
(b c) "hinx"
```

`Array.setslice` and `Array.remslice` read `start` and `end` the same way, so
`array.setslice(start, end, values)` replaces exactly the elements
`array[start:end]` selects and `array.remslice(start, end)` removes them.
`Array.splice` is the other shape: it normalizes one position and counts
forward from it. A reversed pair of region bounds is swapped.

```x2c
Array digits = [0, 1, 2, 3, 4];
Array region = digits[1:-1];
digits.setslice(1, -1, [9]);

printf("%s %s\n", region.repr(), digits.repr());
```

```text
[ 1, 2, 3, 4 ] [ 0, 9 ]
```

The [reference](../reference/language.md#indexing-and-slicing) gives the
full indexing and slicing rules, including the `int` index domain.

## Choosing between them

Choose by what the data is.

- `List`: symbolic and structural data, such as ASTs, patterns,
  s-expressions, association lists, and anything you match over or want
  canonical identity for. Also the return type when a function produces a
  persistent value.
- `Array`: indexed mutation, stacks, queues, priority queues, sorting,
  and scratch accumulation. Also the fast path when you need O(1) length and
  random access.
- `Map`: keyed lookup, counting, interning tables, and configuration
  keyed by `Symbol` or `String`.
- `String`: canonical text you compare, key on, or return.
- `Buffer`: building text before you have a finished `String`.
- `Symbol`: short immediate names, tags, and closed sets of status
  values.

Some guidelines:

- To build a sequence in a loop, accumulate into an `Array`, then call
  `Array.list()` if the caller wants a `List`. `List.map` and `List.sort`
  do the same internally.
- To look something up by name, use a `Map` keyed by `String`, `Symbol`, or
  `Atom`. Scan a `List` with `assoc` only when the `List` is the data.
- To compare two sequences cheaply, use `List`: equality is a pointer
  compare. `Array` equality walks the elements.
- To change an element in place, use an `Array`.
- To pass a sequence to code that must not change it, use a `List` or a
  `String`. No copy is needed.
- For a `Map` key, use a `String`, `Symbol`, `Atom`, number, or `List`.
  `Array` and `Map` hash by identity.
- When every element is the same C scalar and the loop is hot, use a typed
  family, preferably a packed `Array`, which has a raw bracket. Measure
  speed when it matters.

This program splits a `String` into words, counts them with a `Map`, and
ranks the counts in an `Array` of `List` pairs.

```x2c
String text = "the quick the lazy the end";

Map counts = {};
foreach (String word in text.words())
  counts[word] += 1;

Array ranked = [];
foreach ((String word, int count) in counts)
  ranked.push($(count, word));
ranked.sort();
ranked.reverse();

foreach (List entry in ranked) {
  Var (count, word) = entry;
  printf("%s %s\n", count, word);
}
```

## Where to go next

- [Pattern Matching](match.md) takes `List`s apart.
- [Iteration](iteration.md) covers `foreach` and lazy pipelines.
- The [language reference](../reference/language.md) has the percent
  literal, indexing, and slicing rules.
