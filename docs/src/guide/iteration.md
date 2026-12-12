# Iteration

For most loops, write `foreach (T name in collection)`. To process one
element at a time through several operations, chain them with `Iter`. You
can collect the results, compute an aggregate, or use `foreach` to loop over
them.

If you consume the chain immediately, the compiler supplies space on the
caller's stack for each stage. If you need the iterator again in another
expression, declare that storage yourself. See the [storage
convention](#the-storage-convention).

[The language reference](../reference/language.md) states the `foreach` rules,
and the [standard library overview](../library/overview.md) links to every
iterator operation.

## Foreach

The loop header declares the loop variable and gives the collection:

```x2c
List values = %(10 20 30);
int total = 0;
foreach (int value in values)
  total += value;
printf("total = %d\n", total);
```

`break` and `continue` behave as they do in a C loop.

A single-binder loop over a `List`, `Array`, or `String` compiles to that
type's `try_next` cursor: a caller-owned index or cell pointer and one call
per element, with no `Iter` in between. Over an `Array` or a `String` it costs
what hand-written indexing costs, and over a `List` it is faster than a
hand-rolled `cdr` walk, which pays a `car` and a `cdr` call per cell. Prefer
`foreach` and let the lowering choose the step.

### What you can iterate

`List`, `Array`, `Map`, and `String` each provide an iterator adapter in their
own module, so all four work directly:

```x2c
Array scores = [3, 4, 5];
foreach (int score in scores)
  printf("score = %d\n", score);

Map ages = {"ada": 36, "alan": 41};
foreach ((String name, int age) in ages)
  printf("%s is %d\n", name, age);

String word = "hi";
foreach (int ch in word)
  printf("char = %c\n", ch);

foreach (char ch in word)
  printf("char = %c\n", ch);
```

Parenthesize declarations to give each loop binding its own type, as in
`foreach ((String name, int age) in ages)`. The shared-type form
`foreach (Var (name, age) in ages)` gives both bindings one type. Native cursors assign
each output directly to its declared type; iterator outputs use the ordinary
`Var` conversions. For example, `foreach ((Substr word, int count) in counts)`
can traverse a `MapSubInt` without boxing keys or allocating an iterator;
[lazy String fields](#lazy-string-fields) introduces both types.

With one loop variable, `foreach` over a `Map` gives you the values. With
two, you get the keys and values. The loop allocates nothing when you use
native types for both variables. Two variables also work with a `Var`
holding a plain `Map`. A `Var` holding a typed map does not support two loop
variables. To get both keys and values, iterate over the typed map itself.

To get an iterator, choose what you want to visit.

- `map.iter(&storage)` yields the values.
- `map.keys(&storage)` yields the keys. For `MapLongDouble` it boxes
  each `long` key in the active scope.
- `map.enumerate(&storage)` allocates a `(key value)` `List` on each pull.

The families in `lib/typed-map.x`, including `MapIntInt`, provide the same
three iterators. Traversal follows the table's internal slot order, so avoid
depending on the sequence. Inserting or deleting an entry invalidates any
traversal in progress.

The explicit destination keeps ordinary local traversal allocation-free. When
an iterator itself must be stored or returned, `Iter.new()` allocates zeroed
iterator storage in the active `Scope`; that scope, the source, and any
callback must remain live until the last pull.

A `String` yields its bytes as numeric `Var` values. Declare the loop
variable as `int` when the byte is used numerically, or as `char` when it is
passed to a character-oriented C API. Both forms traverse bytes, and neither
decodes Unicode characters.

### Lazy String fields

For word counting without constructing a String for every word, include
`substring.x` and request a `Substr` binding:

```x2c
#include "substring.x"
~int main(void) {
String text = "one two one";
foreach (Substr word in text)
  printf("%s\n", word.str());
~}
```

`Substr` is an alias for `Substring`, an immutable borrowed view with a source
String, byte offset, and byte length. Iteration coalesces C whitespace and
yields no empty words. The cursor and each view allocate nothing; keep the
source String and its owning pool (see
[Scopes and Lifetime](memory.md#bounding-temporary-canonical-lists)) alive
through every use of a view.

`text.substring(offset, length)` constructs a checked view. Negative or
out-of-range spans raise `<bad-arg>`; an empty span at the end is valid.
`len()`, `hash()`, `equal()`, and `compare()` operate on the borrowed bytes.
Equal contents have equal hashes even when their sources or offsets differ.
`.str()` and `.string()` materialize the same canonical String in the active
pool chain. The result follows its actual pool's lifetime; export it before
closing that pool if it must survive.

`substring-map.x` provides `MapSubInt` for native occurrence counts. Its keys
borrow their source Strings until cleanup; explicit `Context` export (see
[Contexts and Threads](contexts-and-threads.md)) preserves those sources.
`MapStringInt.add_substr(view, count)` instead retains String keys: it
compares the view's bytes on lookup and converts only missing keys.
As with other mutable Maps, callers coordinate concurrent access. Neither
operation changes the source String's ownership.

`String` provides three ways to iterate over fields without first building a
`List`:

```x2c
~String text = "one two\nthree:four";
foreach (String word in text.words())
  printf("word=%s\n", word);

foreach (String line in text.lines())
  printf("line=%s\n", line);

foreach (String field in text.splits(":"))
  printf("field=%s\n", field);
```

`words()` coalesces runs of C whitespace, ignores leading and trailing
whitespace, and yields no empty `String`. `splits(sep)` treats every explicit
separator independently, so `" a  b ".splits(" ")` yields empty fields
around and between the words. `lines()` recognizes LF, CR, and CRLF and
strips the endings.

These cursors allocate one scope-owned traversal descriptor. There is no
`List` and no object per field. Each yielded field is a canonical `String`.
After a field has been interned once, finding an equal field of at most 256
bytes needs no heap allocation. Distinct fields remain in the active
canonical-value pool. For a large input, use `Pool.open()` and
`Pool.close()` to reclaim temporary fields, and promote the values
that must survive.

If the collection is a `Var`, the runtime uses its descriptor. A boxed
`List` or `Array` iterates just like the original. If the boxed type has no
iterator adapter, the iterator starts out exhausted and the loop body never
runs.

For a statically typed collection without a matching native cursor, the
compiler requires a visible `Iter` adoption. The type can supply its own or
inherit one from its nearest typedef ancestor. For example, after `typedef
List Ast;`, you can iterate over an `Ast` using the adoption for `List`. You
need no separate `protocol Iter(Ast);`. Without either a cursor or an
adoption, the loop fails to compile.

An `Iter` is itself iterable, so `foreach` can consume a hand-built pipeline.
That combination appears at the end of this chapter.

### What the loop variable's type means

The general `Iter` path yields a `Var`. The declared loop type selects the
conversion applied to each element as it arrives. It does not filter the
elements. `foreach (int value in values)` means "unbox each element with
`Var.int`" on that path. Cursor-backed collections deliver their typed outputs
directly.

The conversions available for a loop variable are the `Var` conversions:
`char`, `short`, `int`, `uint`, `long`, `ulong`, `float`, `double`,
`String`, `Symbol`, `List`, `Array`, and `Map`. Declaring the loop variable
as `Var` applies no conversion. Do that when the element type varies or when
the body dispatches on the tag:

```x2c
~List values = %(1 "two" three);
foreach (Var item in values)
  printf("%s\n", item);
```

If you declare a loop type that has no `Var` conversion, such as one of your
own structs, the loop does not compile. For a typedef name, x2c reports that
it cannot convert `Var` to that type. For a `struct` tag, the C compiler
reports an incompatible assignment to the loop variable. Pick a converting
type, or take a `Var` and convert in the body.

<a id="what-foreach-guarantees"></a>

### How `foreach` selects a cursor

For a statically typed collection other than `Iter`, the declared loop type
can supply a native cursor. Foreach first looks for that type's `try_next`
method. Its first parameter must match the collection type. The output
assigned to the last loop binding must match that binding's type. A single
binding receives the final output; two bindings receive the first two
outputs. Ordinary member lookup follows typedef aliases. The cursor must be
integral or have the collection's own type, as with collection-owned
cursors. A matching cursor needs no `Iter` adoption.

For example, `foreach (Substr word in text)` uses the prototype
`Substring.try_next(String, int &, Substring &)` declared in `substring.x`.
It yields borrowed word views without constructing canonical Strings.

If no element-owned cursor matches, foreach uses the collection's
`try_next` member, then its `Iter` conversion. A `Var`
dispatches through its runtime descriptor, and an `Iter` is used as it
stands. Foreach keeps the traversal state in local variables and converts
each output to the declared loop type, so the loop itself allocates nothing
and needs no cleanup. The collection expression can still allocate, as the
lazy `String` field cursors do. Converting a `long`, `unsigned long`,
`long long`, `unsigned long long`, or `long double` element to a `Var` loop
variable boxes it in the active scope.

## Iterators by hand

An `Iter` points to a small struct holding the object being iterated, one `Var`
of state, a `Func` slot, and a `next` callback that reports success separately
from its result. Advancing it calls `next`, which fills a `Var *out` and
returns 1, or returns 0 to report exhaustion. The callback is cleared at
exhaustion.

You read an iterator two ways:

- `iter.try_next(out)` is the preferred form. It returns success separately
  from the payload, and writes `out` only when it returns nonzero.
- `iter.next()` returns the element directly
  and `void` at exhaustion. It is unambiguous because no iterator may yield
  `void` as an element.

An `Iter` is single-pass. There is no rewind, and the aggregates below
consume their input, so build a fresh iterator for a second traversal.

`range(end)` starts at zero and uses step one. `range(start, end)` uses
step one; a third argument supplies the step. Every form keeps the inclusive
endpoint. Immediate traversals use caller-owned temporary storage:

```x2c
foreach (int value in range(3)) printf("%d ", value);
```

The loop prints `0 1 2 3 `. Supply a fourth argument when the iterator must
use explicit caller-owned storage:

```x2c
struct Iter storage;
Iter counts = range(1, 4, 1, &storage);
Var value;
while (counts.try_next(value))
  printf("%d\n", value.int());
```

That prints 1 through 4. A range is inclusive when the endpoint lies in the
step direction. `range(3, 1, -1, ...)` counts down 3, 2, 1. A step that
would cross the endpoint stops before it, so `range(0, 9, 2, ...)` yields
0, 2, 4, 6, 8. A range pointed the wrong way is empty, and a zero step is
rejected at construction.

You can write a source yourself by initializing storage with your own
callback. `Iter.init` takes the object, the callback, and the initial state,
and the receiver is the storage:

```x2c
~static int _powers_next(Iter iter, Var *out) {
~  long value = iter.state.long();
~  if (value > iter.obj.long()) return 0;
~  *out = (int) value;
~  iter.state = value * 2;
~  return 1;
~}
~
~int main(void) {
struct Iter storage;
Iter powers = Iter.init(&storage, 64, _powers_next, 1);
foreach (int value in powers)
  printf("%d\n", value);
~  return 0;
~}
```

Inside such a callback, write `iter->next` when you need the field.
`iter.next(...)` is receiver syntax and calls the method instead of the
stored callback.

## The storage convention

An `Iter` is a pointer to caller-owned storage. Each source and lazy
operation takes a final `Iter` destination internally, initializes it, and
returns the same pointer. The operation's state is stored in that
`struct Iter`. There is no second state object and nothing to free.

Fluent code omits those destinations when the whole chain is consumed
immediately:

```x2c
static Var double_value(Var value) {
  return value * 2;
}

static int divisible_by_four(Var value) {
  return value % 4 == 0;
}

int main(void) {
  auto {
    Array values = range(1, 8)
      .map(double_value)
      .filter(divisible_by_four);
    foreach (int value in values)
      printf("%d\n", value);
  }
  return 0;
}
```

For each omitted destination, the compiler inserts a separate `struct Iter`
compound literal with automatic storage. Each one lives until the enclosing
block ends. You can also omit these destinations inside a `meta` function.

The chain must end in `try_next`, `next`, `list`, `array`, `foldl`, `any`,
`all`, `find`, `count`, `sum`, `product`, `min`, `max`, `parallel_map`,
`parallel_map_in`, or `foreach`. In the example above, the destination type
supplies the final operation. Assigning to a `List` calls `list`, and
assigning to an `Array` calls `array`.

If you assign the iterator itself to a variable, return it, or pass it as an
argument, declare one `struct Iter` for each stage.

```x2c
~static Var double_value(Var value) { return value * 2; }
~static int divisible_by_four(Var value) { return value % 4 == 0; }
~
~int main(void) {
struct Iter source_storage, map_storage, filter_storage;
Iter source = range(1, 8, 1, &source_storage);
Iter doubled = source.map(double_value, &map_storage);
Iter selected = doubled.filter(divisible_by_four, &filter_storage);

Var first = selected.next();
// selected and all of its sources remain available here.
~  return first is void;
~}
```

Storage must outlive every iterator that refers to it. Never return an `Iter`
built over local storage; take the destination storage as a parameter or
return a collected `List` or `Array`. One `struct Iter` holds one live stage,
so reusing it within a pipeline overwrites the earlier stage.

A lazy callback stage also stores its `Func`. A direct function uses one
file-static binding, and a dynamic function pointer or capturing lambda
belongs to the active `Scope`. That `Scope` must stay alive until the iterator
is finished. To return a lazy iterator, its source storage, destination
storage, and any dynamic or captured callback must outlive the returned
value.

The iterators themselves need no cleanup. In the first example, leaving the
`auto` block releases the collected `Array`. If you collect a `List`
instead, a pool owns its cells. In either collection, the elements can have
lifetimes of their own. See [scopes and lifetime](memory.md).

## Pipeline operations

These operations are lazy. The signatures show the fluent form; add a final
`&storage` when retaining a result. There is no `take_while`, `flat_map`, or
lazy sort. For eager transformations over a `List`, see
[collections](collections.md).

The callback operations accept `Func`, so direct functions, function-pointer
values, and capturing lambdas use the same method names. Every source
element and accumulator is passed as a value. A callback with a reference
parameter is rejected when it is first invoked, and it never receives an
alias into source storage. An empty source does not invoke or arity-check
its callback.

A null callback raises `<bad-arg>` only when the operation tries to call it.
By then the iterator has already advanced.

- Building a lazy `map`, `filter`, `scan`, or `map2` consumes nothing.
  The first pull consumes one element, or one from each side for `map2`.
- A seeded `foldl`, `find`, `any`, or `all` consumes one element.
- A seedless `foldl` consumes the first element as its seed and the
  second as the argument to its first call.

The iterator does not restore those elements after an error, even if the
callback itself raised it. Empty inputs and seedless folds over a single
element require no call. On an empty input, `find`, `any`, and `all` return
`void`, 0, and 1 respectively.

- `range(end)`, `range(start, end)`, or `range(start, end, step)`:
  each `int` in the inclusive range.
- `iter.filter(pred)`: elements accepted by `Var` truthiness.
- `iter.map(fn)`: `fn(element)`.
- `iter.head(count)`: at most `count` leading elements.
- `iter.enumerate(start)`: `(index element)` `List`s.
- `iter.unique()`: the first occurrence of each element.
- `iter.chain(other)`: all of `iter`, then all of `other`.
- `iter.zip(other)`: `(left right)` `List`s until either side ends.
- `iter.zip_with(other, fn)`: `fn(left, right)` pairwise.
- `iter.map2(other, fn)`: the same pairwise mapping with `fn` required.
- `iter.scan(seed, fn)`: each new accumulator.
- `iter.accumulate(initial)`: a running numeric sum with `Var` promotion.
- `iter.unzip(&shared, &storage)`: two independent column iterators. This
  operation always keeps both arguments explicit.
- `Iter.repeat(value, count)`: `value`, `count` times.

Some operations need a little explanation:

- `filter` keeps its predicate in the destination `Iter`, like the callbacks
  used by the other lazy operations.
- `scan` applies its callback to the accumulator and each element and yields
  every new accumulator, never the seed. Its callback must not return
  `void`.
- `accumulate` is the numeric case. It adds through `Var.binary`, keeps the
  promoted result tag, and yields each running total. Use `scan` for
  anything else.
- `map2` is `zip_with` with the callback required. A `zip_with` given no
  callback yields pairs.
- `unzip` requires two-element `List`s and rejects other shapes. It yields two
  column iterators that can be consumed independently, buffering only the
  lag between them.
- `head` and `repeat` treat a negative count as zero.

Nothing runs until you ask for an element. Each stage then requests an
element from its source. Taking two elements from a `map` over a range calls
the mapping function twice. The first pipeline in
[the storage convention](#the-storage-convention) starts when the implicit
collection requests its first element.

## Collecting and folding

Constructing an iterator does not consume it. Collectors and aggregates do:

```x2c
~static int over_two(Var value) { return value > 2; }
~
~int main(void) {
List numbers = range(1, 4);
Array boxed = range(1, 4);
printf("%s and %s\n", numbers.str(), boxed.str());

printf("sum = %d\n", range(1, 10).sum().int());
printf("first over two = %s\n",
       range(1, 10).find(over_two));
~  return 0;
~}
```

`iter.list()` and `iter.array()` build a fresh `List` or `Array` under the
active scope, and a `List` or `Array` destination calls them for you, as
above. The aggregates are `count`, `sum`, `product`, `min`, `max`,
`foldl`, `any`, `all`, and `find`. `sum` and `product` use `Var` arithmetic
promotion. `min` and `max` use total `Var` ordering and keep the first of
equal values. `min`, `max`, and `find` return `void` when there is nothing to
return, and `foldl` given a `void` seed uses the first element as its seed.

`find(predicate)` has the same element-or-`void` result as Array and List
search. It consumes through the first match and leaves the following elements
available. An unsuccessful search exhausts the iterator. A null predicate
raises `<bad-arg>` after the first element is pulled, and an empty iterator
returns `void` without a call. Zero, false, and NULL are valid matched
elements, so use `is void` to test absence.

## Handing a pipeline to foreach

An `Iter` is iterable, so `foreach` can consume a fluent pipeline directly.
The compiler supplies stack storage for every stage, including both sides of
a `zip` or `map2`, before the loop starts pulling.

```x2c
~static int is_even(Var value) { return value % 2 == 0; }
~
~int main(void) {
foreach (int value in range(1, 10).filter(is_even))
  printf("%d\n", value);
~  return 0;
~}
```

Nested `foreach` loops receive separate storage for each chain. Use the
explicit form when the same iterator must be paused and resumed outside one
loop.

<a id="choosing-between-the-two"></a>

## Choosing between `foreach` and `Iter`

Use `foreach` when the collection has an adapter, the element conversion you
want exists, and the loop body is the interesting part. It is shorter and it
cannot leak an iterator.

Drive an `Iter` by hand when:

- you are composing streaming stages, especially over a `range`;
- you need to interleave or compare two sources with `zip`, `zip_with`, or
  `chain`;
- exhaustion status matters to the surrounding code, so you want `try_next`
  instead of a loop that ends silently;
- you are writing a new source with `Iter.init`;
- the traversal has to be paused, handed to another function, or resumed.
  The loop form cannot express that.

## Where to go next

- [Scopes and Lifetime](memory.md) explains who frees each allocation.
