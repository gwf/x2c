# Values and Var

Most data in an x2c program has an ordinary C type such as `int`, `double`,
`char *`, or a struct you declared.

What type would you give the argument to a function that prints anything?
The same question comes up when you store a value in a map, add an element
to a heterogeneous list, or supply the detail of an `Error`. In C you could
write a tagged union and a `switch` for each operation. In x2c you can use
`Var`.

## A value that carries its own type

A `Var` is a 64-bit value with a payload and a tag that identifies its type.
Assigning a typed value to a `Var` boxes it and records its type in the tag.
To run a sample like this one as a file, see
[Running the samples](../index.md#running-the-samples).

```x2c
Var count = 42;
Var name = "ada";
Var setting = <verbose>;
Var numbers = %(1 2 3);

printf("%s %s %s %s\n",
       count.tag().str(), name.tag().str(),
       setting.tag().str(), numbers.tag().str());
```

```text
i32 string symbol list
```

Use `Var.tag` to find the exact family, as in the example above. If you
already know which tag to test for, write a comparison such as `value is
i32`. If you handle several tags alike, use `Var.kind`. It returns one of
seven categories, `<integer>`, `<floating>`, `<symbol>`, `<object>`,
`<pointer>`, `<reference>`, or `<void>`.

A `Var` has the same size and layout whatever it holds. That's how a single
list can contain a number, a `String`, and a `Symbol`. The `List`, `Array`,
and `Map` types all store `Var` values.

```x2c
~Var count = 42;
~Var name = "ada";
List mixed = %($count $name verbose);

foreach (Var item in mixed)
  printf("%s = %s\n", item.tag().str(), item);
```

```text
i32 = 42
string = ada
symbol = verbose
```

A `Var` is eight bytes, and most families keep their payload inside those
bits with no allocation. Five native families cannot: `long`,
`unsigned long`, `long long`, `unsigned long long`, and `long double`.
Boxing one of those allocates a small immutable box in the active scope, so
the boxed value follows the scope lifetime described in
[scopes and lifetime](memory.md). Those five tags are spelled `<long>`,
`<ulong>`, `<llong>`, `<ullong>`, and `<ldouble>`. Their payload widths follow
the corresponding native C types.

The complete tag set and the mapping from native source types to tags are in
[the language reference](../reference/language.md).

## Getting the value back out

Assigning a `Var` to a typed target unboxes it, and the compiler inserts the
conversion for you.

```x2c
Var boxed = 42;

int native = boxed;
double widened = boxed;
printf("%d %f\n", native, widened);
```

```text
42 42.000000
```

In `int native = boxed;`, the compiler inserts a call to `Var.convert`
before extracting the `int`. An explicit numeric conversion uses the same
operation.

The compiler also unboxes a `Var` argument when it has parsed the function's
prototype. Since x2c does not read system headers, the runtime supplies
declarations for the C99 functions in `<math.h>`. With the usual include,
you can pass a numeric `Var` directly to those functions.

```x2c
#include <math.h>
~int main(void) {
Var ratio = 2.5;
printf("%f\n", sin(ratio));
~return 0;
~}
```

```text
0.598472
```

The scalar-named readers, `Var.int`, `Var.short`, `Var.uchar`, and their
siblings, work the same way. A matching tag reads its payload directly, and
any other numeric tag converts through `Var.convert`, so a reader call and
an assignment agree:

```x2c
Var small = (unsigned char) 44;

int converted = small;
int reader = small.int();
printf("tag=%s converted=%d reader=%d\n",
       small.tag().str(), converted, reader);
```

```text
tag=u8 converted=44 reader=44
```

A nonnumeric source raises the same structured `Error` either way. The raw
payload readers, `Var.integer`, `Var.floating`, and the wide `*_value`
readers, are silent low-level decoders that return zero for a tag they do
not handle.

When you assign a `Var` to a `List`, `Map`, or `Array`, a mismatched tag
gives you NULL. A `Symbol` destination receives zero on a mismatch.

For a custom type that adopts `protocol Var(T)`, the compiler uses its
`_payload` reader for assignment when one is available. Otherwise it uses
the declared reverse converter. The reader determines which tags it accepts.

For a boxed `$ffi.handle` or `$set.of` type, assignment returns NULL on a
tag mismatch. Calling the explicit reader raises `<no-convert>` for the
same mismatch. For example, a boxed handle named `Parser` has the readers
`.parser_payload()` and `.parser()`. An allocated handle can still wrap a
null native pointer. A [derived record](deriving-records.md#boxing-a-record)
has no null value, so both forms raise `<no-convert>` for a mismatched tag.

For a `class` or `typedef` alias, the compiler selects the nearest ancestor
that has a reader. For `struct T` or `union T`, it uses the reader of the
typedef that names the aggregate.

A `String` destination takes a `String` payload unchanged. Both `void` and
`Null` convert to NULL. For any other value the compiler calls `.str()`.

The explicit readers `.list()`, `.map()`, `.array()`, `.block()`, `.buffer()`,
`.bytes()`, `.file()`, `.as_iter()`, and `.string()` extract their payload and
raise `<no-convert>` for any other tag. Their `_payload` forms, such as
`.list_payload()`, read the payload or NULL without raising, as an assignment
does:

```x2c
Var listy = %(1 2 3);
String text = listy;
List same = listy;
printf("text=%s same=%d\n", text, same != NULL);
```

```text
text=( 1 2 3 ) same=1
```

Call `.list()` when a value must be a `List`, so a wrong tag is reported
where it is read. `Var.pointer` is the unchecked read, for a raw native
pointer that has no tag to check.

## Formatting dynamic values

`String` interpolation displays a `Var` with `Var.str`, whether it holds a
number, a `String`, or another dynamic value:

```x2c
Var key = 23, val = 3.14, answer = "hello";
puts(%"output: ($key: $val) = $answer");
```

A numeric segment of an interpolated `String` renders through its nearest
declared `T.str` method when it has one and through `Var.str` otherwise.
The lookup follows the source's typedef chain, and a method on the exact type
wins. A segment already typed `Var` renders through `Var.str` whatever tag it
holds:

```x2c
int count = 2;
Var value = 3.14;

String counted = %"processed $count items";  /* processed 2 items */
String read = %"v = $value";                   /* v = 3.140000 */
```

A printf-family call with a single static format literal can use the format
to request native numeric arguments:

```x2c
Var key = 23, val = 3.14, answer = "hello";
printf("output: (%d: %.2lf) = %s\n", key, val, answer);
```

For numeric conversions, the compiler inserts the checked `Var.convert`
path used by typed assignment and then passes the format's promoted C vararg
type. A `Var` supplied for `%s` uses `Var.str`. This applies to `printf`,
`fprintf`, `sprintf`, `snprintf`, and the `printf` methods on `String`, `File`,
and `Buffer`.

The format must be a direct static literal whenever a variadic argument is a
`Var`. Automatic lowering covers integer, floating, `%c`, `%s`, width, and
precision arguments with the `hh`, `h`, `l`, `ll`, and `L` modifiers. Use an
explicit native conversion for `j`, `z`, `t`, `%p`, `%n`, wide
character/string conversions, positional formats, or a dynamic format. With
a static format, `%s` prints the empty `String` as no text, and a `List`,
`Array`, `Map`, or `Symbol` at `%s` is an error; pass its `.str()` or
`.repr()`. Other native arguments keep C's printf behavior.

## Null and void

`Null` is the all-zero `Var`, which holds the null pointer. Converted to a
`List`, it is the empty `List`, `nil`; a boxed `nil` carries the `List` tag
and is not `Null`. `Null` is ordinary data. You may store it in a `List`,
an `Array`, or a `Map`, and iterating a collection can return it.

`void` is the all-ones `Var`. APIs return it to report that no value is
available: an index out of range, an absent key, or an exhausted iterator.
No collection or iterator holds it. You cannot push it into an `Array`,
store it as a `Map` key or value, or receive it as a successful iterator
payload. In an expression, lowercase `void` is the literal for this
sentinel. In a declaration, cast, `sizeof`, or parameter list, `void` keeps
its C meaning.

You can inspect the sentinel without it becoming data. Two `void` operands
are equal with `==` and identical with `===`, and `!=` and `!==` are their
inverses. A sentinel and any ordinary value are unequal. The same rules
apply to `Var.equal`, `Var.fallback_equal`, `Var.same`, and the four
comparison operations accepted by `Var.binary`. Display and readable output
both spell the sentinel `void`.

Reading past the end of an `Array` or `List`, or looking up a missing key in
a plain `Map`, returns `void`. Check the collection type before relying on
that result. An out-of-range `String` read returns `-1`. A packed typed
`Array` has unchecked indexing. A typed `Map` raises `<bad-arg>` for a
missing key.

```x2c
List items = %(10 20 30);

Var present = items[1];
Var missing = items[7];
printf("present=%d missing=%d\n", present is void, missing is void);
```

```text
present=0 missing=1
```

For a plain `Map`, prefer the lookup that reports whether it found the key
separately from the value it returns.

```x2c
Map settings = {width: 80};

Var height;
if (settings.try_get(<height>, height)) {
  int value = height;
  printf("height is %d\n", value);
} else {
  printf("height is unset\n");
}
```

```text
height is unset
```

`Null` is a value that happens to be zero. `NULL` converts to the same value
when an x2c crossing requires a `Var`. Below, `$(...)` builds a `List` from
expressions; see [evaluated Lists](collections.md#evaluated-lists-and-maps).

```x2c
Var absent = (Var) { .u64 = 0 };
Var also_absent = NULL;
List row = $(absent, 1);

printf("null=%d void=%d truthy=%d len=%d\n",
       absent.is_null(), absent is void, absent.truth(), row.len());
```

```text
null=1 void=0 truthy=0 len=2
```

In a condition, `Null` is false. Testing the truth of `void` raises
`<void-op>`. You can handle that error with a [matching filtered
`catch`](exceptions.md#catching-by-cause). Otherwise the program aborts by
default.

If `maybe_missing` could be `void`, test it with `Var.is_void` before using
it in a condition. You can often avoid the sentinel altogether by calling a
function that returns a separate status. Collections and iterators never
carry `void` as a payload. Check the API description to see whether `void`
means a missing value, an exhausted iterator, or an invalid result.

## Truthiness

When a condition's static type participates in a protocol with `truth`, the
compiler applies that member. Dynamic `Var` uses `Var.truth`; built-in
`String`s, `List`s, `Array`s, `Map`s, and `Buffer`s use their concrete content
rule. This covers `if`, `while`, `do`, classic `for`, `?:`, unary `!`, and each
participating operand of `&&` and `||`. Short-circuit evaluation is untouched.
Each operand is converted only when C would evaluate it, so the right-hand
side of `&&` does not run when the left is false.

```x2c
Var name = "";
Var full = "ada";

if (!name) printf("no name\n");
if (full && full is <string>) printf("name=%s\n", full);
```

```text
no name
name=ada
```

The following values are false in a condition.

- Numeric zero, `Symbol` zero, `Null`, and null pointers.
- The canonical empty `String` and empty `List`.
- Empty `Array`, `Map`, `Block`, `Bytes`, and `Buffer` values.

All other nonzero or nonnull values are true, including NaN and the
infinities. Testing an `Iter` checks the pointer without advancing the
iterator. A nonnull iterator is true even after you exhaust it.

## Arithmetic on Var

If either operand of `+`, `-`, `*`, `/`, `%`, `<<`, `>>`, `&`, `^`, or `|`
is a `Var` and the other is a `Var` or statically numeric, both operands
are boxed as `Var`, the runtime performs the operation, and the result is a
`Var`. You write C syntax; the compiler inserts the boxing.

```x2c
Var count = 10;

Var total = count * 3 + 1;
double scaled = count * 2.5;
printf("total=%s scaled=%f\n", total, scaled);
```

```text
total=31 scaled=25.000000
```

Expressions with no `Var` operand stay native C and make no runtime calls.
Integer operands use integer promotion; arithmetic keeps the promoted type's
low bits, so overflow wraps to that type's width. Floating operands work in
the widest participating floating family with host behavior. Remainder, the
shifts, and the bitwise operators reject a floating operand.

A `Var` variable also takes prefix and postfix `++` and `--`, and unary `-`
negates a `Var`. A prefix form returns the updated value, and a postfix form
returns the original value. Unary `+` and `~` on a `Var` are compile-time
errors.

```x2c
Var x = 5;
x++;
++x;
Var y = -x;
Var z = x--;
printf("x=%s y=%s z=%s\n", x, y, z);
```

```text
x=6 y=-7 z=7
```

A statically nonnumeric peer is a compile-time error:

<!-- ignore: the compiler rejects a statically nonnumeric arithmetic peer -->
```x2c,ignore
Var count = 10;
String label = "items";
Var bad = count * label;   /* xform: dynamic numeric operators require
                              numeric operands */
```

`+` is different, because it also joins text. `count + label` compiles, and
it fails at run time with `<bad-types>` because `count` holds a number. A
`Var` that *happens* to hold a `String` also passes the static check, and an
operator that needs a number fails at run time.

Comparisons have their own rule. A comparison of two numeric `Var`s behaves
as the same comparison between their native values in C, after the usual
arithmetic conversions. `===` and `!==` on numbers require the same type and
the same bits. Other `Var` operands compare through `Var.equal`, `Var.same`,
and `Var.compare`.

```x2c
Var three = 3, wide = 3L, nan = 0.0 / 0.0;
printf("3 == 3L: %d  3 === 3L: %d  -1 < 1u: %d\n",
       three == wide, three === wide, (Var) -1 < 1u);
printf("NaN == NaN: %d  NaN === NaN: %d\n", nan == nan, nan === nan);
```

```text
3 == 3L: 1  3 === 3L: 0  -1 < 1u: 0
NaN == NaN: 0  NaN === NaN: 1
```

`Map` keys and sorting keep the numeric types apart; see
[Collections](collections.md). See
[the language reference](../reference/language.md) for the dispatch.

## Handling dynamic-operation failures

`Var.convert`, `Var.binary`, `Var.truth`, `Var.update`, and `Var.postfix`
raise cause-specific `Error`s. An uncaught one aborts the program, and
compiler-inserted conversions raise the same causes. Install a filtered
`catch` where your code can recover from one of them.

```x2c
Var quotient = void;
try quotient = Var.binary(10, </>, 0);
catch %(div-zero *):
  printf("no quotient: division by zero\n");
```

```text
no quotient: division by zero
```

```x2c
Var narrowed = Var.convert(300, <u8>);
int value = narrowed;
printf("%s holds %d\n", narrowed.tag().str(), value);
```

```text
u8 holds 44
```

Integer-to-integer conversion keeps the destination width's low bits and
does not detour through floating point, so 300 narrowed to `<u8>` is 44.
Float-to-integer conversion truncates toward zero, and raises
`<conv-range>` for NaN, the infinities, and anything not representable.
Other dynamic-operation causes include `<div-zero>`,
`<bad-shift>`, `<no-convert>`, `<bad-op>`, `<bad-types>`, and `<void-op>`;
the full list and their exact meanings are in
[the language reference](../reference/language.md).

## Compound assignment

Numeric compound assignment works when either side involves a `Var`. The
compiler takes the address of the lvalue once, and the runtime loads,
computes, converts to the target's declared family, and stores only after
every step has succeeded. A failed operation or conversion leaves the target
unchanged.

```x2c
Var total = 1;
total += 5;

int native = 7;
Var delta = 10;
native += delta;

int shown = total;
printf("total=%d native=%d\n", shown, native);
```

```text
total=6 native=17
```

Both directions work: a `Var` lvalue with any numeric operand, and a native
scalar lvalue updated by a `Var`. C indexing and member access are fine,
since those are addressable lvalues. Enum and bitfield targets are excluded.

`Array` and `Map` indices support compound assignment too. The compiler uses
the collection's update operation and evaluates the receiver, index, and
right operand once:

```x2c
Array counts = [1, 2, 3];

counts[0] += 1;

Var shown = counts[0];
printf("%s\n", shown);
```

```text
2
```

Numeric `map[key] += value` also initializes a missing key from `value`;
other indexed updates require an existing destination. `List` and `String`
indices cannot be updated. The [language reference](../reference/language.md)
describes the supported operations and conversion rules.

## When to use Var

Use `Var` when your program needs to handle different types at run time.
Common examples include the following.

- A `List` element, a `Map` key or value, or the detail of an `Error`
  can hold values of different types.
- Your code inspects or reports the tag itself.
- A variadic call or a generic callback has no specific target type
  for the value.

Prefer a plain C or runtime type when:

- The static type already specifies the function's argument type.
  `long checksum(String)` tells a reader more than `Var checksum(Var)`, and
  the compiler checks it. A `Var` moves those type errors from translation
  time to run time.
- The code is on a hot path. A dynamic operation calls into the runtime,
  which validates the encoding and decodes both tags. The native operation
  is one machine instruction. Boxing a `long` or a `long double` also
  allocates a box in the active scope.
- A call already takes a `Var` parameter. Pass your `String`, `Symbol`,
  collection, or scalar straight in, and the compiler converts it. A local
  `Var` declared only to pass the value adds a name and hides the type.

Written out, the two cases look like this:

```x2c
/* Var fits here: the tag is the answer. */
String describe(Var value) {
  return value.tag();
}

/* Var would only erase a contract the caller already knows. */
int clamp(int value, int low, int high) {
  return value < low ? low : value > high ? high : value;
}
```

The generated [Var reference](../library/modules/var.md) lists every
callable, including conversion and operators, by API tier.

## Where to go next

- [Symbols and Atoms](symbols.md) covers the `<name>` values used above as
  tags and outcome codes.
- [Strings, Lists, Arrays, and Maps](collections.md) covers the containers
  that store `Var`.
- [Iteration](iteration.md) covers `Iter`, `try_next`, and exhaustion.
