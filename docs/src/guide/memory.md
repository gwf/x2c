# Scopes and Lifetime

If you build a table of word counts, you may allocate a little memory for
each distinct word. When you finish with the table, you can free all that
memory at once. In x2c you do this by grouping the allocations in a *scope*.

As in C, you decide when to free the memory. x2c uses neither garbage
collection nor reference counting.

## Where each value is stored

A `Var` takes eight bytes, including a tag that identifies the type of
value it holds. Most values fit in those eight bytes. Storing a small
integer, a `double`, a pointer, a `Symbol`, `Null`, or `void` in a `Var`
requires no allocation.

Five scalar types need more room than the tag leaves available. They are
`long`, `unsigned long`, `long long`, `unsigned long long`, and `long double`.
For these types, the runtime allocates an immutable *box* in the active
scope, puts the value in the box, and stores its address in the `Var`.

```x2c
Var small = 42;
long huge = 1L << 60;
Var boxed = huge;
printf("%ld %ld\n", small.integer(), boxed.integer());
```

Both `small` and `boxed` take eight bytes. A copy of `small` contains 42.
A copy of `boxed` points to the same box as the original. Once you close
the scope that owns the box, you can no longer use either pointer.
See [Values and Var](values.md) for details of the encoding.

Nonempty `String` values and `List` cells made with `cons` live in an
*interning pool*. Within a pool, equal values share a single pointer.
By default, the pool lasts until the process exits. You can close a scope
and keep using a string you created while that scope was open. You never
free the string yourself.

A list can outlive its elements. For example, if you put an `Array` in a
list and close the scope that owns the array, the list cell survives
but the array does not. You can also give the
cells and strings themselves a shorter lifetime with the `Pool` operations
described below.

A scope owns the storage for mutable objects such as `Block`, `Array`,
`Map`, and `Buffer`. It also owns the boxes for wide scalars and the
memory you allocate with `Scope.malloc`, `Scope.calloc`, or `Scope.memdup`.

## A scope is a group of allocations

The standard prelude defines `xmalloc`, `xcalloc`, `xrealloc`, `xfree`, and
`xmemdup` as aliases for the corresponding `Scope` methods. For example,
`xrealloc` is another name for `Scope.realloc`. Each alias has the same
signature, error behavior, and compile-time availability as the method.

```x2c
char *word = xmemdup("first", 6);
word = xrealloc(word, 32);
strcpy(word, "second");
puts(word);
xfree(word);
```

The active scope owns the copy of `"first"`. Opening a nested region or
pushing another scope changes where new allocations go. Resizing `word`
with `xrealloc` preserves its original owner, even if the block moves.

Here we free `word` as soon as we finish with it. If we omit `xfree`, the
runtime frees the block when its scope ends. The default root scope ends
at thread or process shutdown.

`xmalloc(0)` and zero-sized `xcalloc` requests return distinct managed
pointers. `xmemdup(NULL, size)` and `xmemdup(ptr, 0)` return NULL.
`xrealloc(NULL, size)` allocates, even when `size` is zero.
`xrealloc(ptr, 0)` frees a nonnull pointer and returns NULL. `xfree(NULL)`
does nothing. Size overflow and allocation failure follow the corresponding
`Scope` operation's errors.

Use the allocator that owns the memory. For example, `getline` allocates
its buffer with the C library, so call `free` on that buffer. Passing it
to `xfree` or `xrealloc` has undefined behavior. The same applies if you
pass scope-managed memory to C's `free` or `realloc`.

To release temporary storage before the surrounding work finishes, open
a new scope. The stretch of code between `Scope.open` and `Scope.close`
is an allocation *region*.

```x2c
Scope.open();
char *line = xmalloc(32);
snprintf(line, 32, "%d bytes", 32);
puts(line);
Scope.close();
```

Here `Scope.close` frees the buffer and restores the previous scope.
Regions can nest. Pair each `Scope.open` with exactly one `Scope.close`,
even if you allocate nothing in between.

A *scope slot* is a variable of type `Scope`. Each thread starts with
one active slot. New allocations go to the scope in that slot.
`Scope.open` puts a new scope in the slot and links it to the previous
one. `Scope.close` follows that link to restore the previous scope. You
can select a different slot with `Scope.push`, as described below.

You must close a region with the same slot active as when you opened it.
If you close it from another slot or call `Scope.close` once too often,
the runtime raises `<bad-state>` and leaves any open region intact.
You can handle the error with a matching `catch`. Otherwise the default
policy aborts the program.

An `auto` block opens a region and closes it on exit. With `auto (pointer)`
you can temporarily direct allocations to an existing slot. The [system
macros](system-macros.md) chapter explains both forms and how to use
`auto` in a declaration or initializer. [The Region Model](regions.md)
lists the regions the compiler checks.

You can resize a block with `Scope.realloc`, which may return a different
pointer, or release it early with `Scope.free`. Some classes also provide
a `free` method. To run a function when the allocator reclaims a block,
pass it to `Scope.malloc_finalized`. See [attaching a
finalizer](#attaching-a-finalizer) and the [standard library
overview](../library/overview.md) for the API reference.

For storage that must outlive the current region, hold a scope in a variable
of type `Scope` and allocate into it directly. `Scope.malloc_in`,
`Scope.calloc_in`, and `Scope.memdup_in` take the slot's address. They do
not make the slot active, so other allocations still go to the active
scope.
`Scope.destroy` ends such a scope:

```x2c
Scope work = Scope.new_named("request");
char *copy = Scope.memdup_in(&work, "payload", 8);
puts(copy);
Scope.destroy(work);
```

`Scope.new_named` copies a diagnostic name, available through `Scope.name`.
Name every long-lived scope. Allocation accounting is off by default.
To collect statistics and report live scopes at exit, start the program with
`X2C_SCOPE_ACCOUNTING=1`. The runtime reads the setting once at initialization;
changing the environment afterward does not change the selected mode.
`Scope.accounting_enabled()` reports that mode.

With accounting enabled and without the `Scope.destroy` line above, the
program prints this on standard error before it ends:

```text
Scope leak detected:
	live_scopes: 1
	live_allocations: 1
	scope "request": 1 allocations
	live_backing_allocations: 2
```

The last line counts the allocator's own bookkeeping, such as the record
holding that name. `Scope.stats` reports the same counters on demand, so
you can check that a routine leaves no allocations behind. With accounting
disabled, every `Scope.stats` field is zero and automatic leak reports are
disabled. Allocation ownership, cleanup, finalizers, and diagnostic scope names
work in either mode. The compiler enables accounting for its `repl` and `lsp`
commands, which use these counters for statistics and retained-memory limits.

To direct several allocations to one scope without passing its slot to each
call, use `Scope.push`. When you finish, call `Scope.pop` to restore the
previous slot.

Calling `Scope.pop` without a matching push raises `<bad-state>`. So does
trying to destroy the active root or a scope whose slot is still on the
stack of pushed slots. In that case `Scope.destroy` leaves the scope intact.
An uncaught `<bad-state>` aborts the program.

The caller must keep a scope alive while open regions or other users
borrow it. Do not destroy a scope while a region opened on top of it is
still open; the runtime does not detect that mistake.

To close a region on every exit from a block, write it as `auto` or put
the close in a `defer`. [Errors and
Cleanup](exceptions.md#finally-and-defer) gives the exit rules.

## Bounding temporary canonical Lists

`Pool.open` and `Pool.close` give canonical values a shorter lifetime.
Bracket work with them when it builds many `List` cells and uses none of
them afterwards. `String` and `List` share one canonical pool, so the
bracket bounds both:

```x2c
~
~static Var build_left(int input) {
~  return input - 1;
~}
~
~static Var build_right(int input) {
~  return input + 1;
~}
~
~static int temporary_score(List values) {
~  return values.len();
~}
~
static int evaluate(int input) {
  Pool.open();
  defer Pool.close();

  List temporary = $(input, build_left(input), build_right(input));
  return temporary_score(temporary);
}
```

Every `cons` inside the bracket remains canonical. `Pool.close`
reclaims cells created in the innermost pool and discards their identities.
Calls nest, and every successful `Pool.open` requires one matching
`Pool.close`. Use `defer` when an error or early return can cross the
boundary. `Pool.open_named` gives the bracket a name that appears in `Scope`
diagnostics, and `Pool.current` returns the active pool.

If a `List` must outlive the bracket, call `List.promote` before
`Pool.close`. Promotion is
pointer-stable and recursively preserves nested `List`s, interned `String`
cars, and long `Atom` payloads:

```x2c
~
~static List build_result(void) {
~  return %(result);
~}
~
~static List promoted_result(void) {
Pool.open();
List result = build_result();
result.promote();
Pool.close();
return result;
~}
```

An unpromoted `List` dangles after `Pool.close`. Small amounts of data,
and values needed for the rest of the process, can stay in the default
pool.

### Allocate short-lived objects together

Use `Scope.open_arena()` with `defer Scope.close();` for many small
allocations that die together. Small allocations without finalizers share
slabs. Oversized and finalized allocations use the ordinary allocation list.
Use `Scope.new_arena()` or `Scope.new_arena_named("batch")` for a detached
arena. Destroy it when its work is done.

Choose an ordinary Scope when individual allocations must move to another
owner. Cross-scope `Scope.move` on a slab allocation raises `<bad-state>`.
To hand off a whole inactive arena, use `Scope.transfer(arena, destination)`.
Its allocations and child scopes keep their addresses. Use a Pool for
canonical values such as Strings and Lists.

```x2c
~int main(void) {
Scope.open_arena();
defer Scope.close();
int *counts = xcalloc(4, sizeof *counts);
counts[2]++;
printf("%d\n", counts[2]);
~return 0;
~}
```

```text
1
```

### Pools and Contexts

Use `Pool.open` when you only need to reclaim canonical `String` and `List`
values. Use a `Context` when you also need to reclaim a `Scope` and discard
the associated `Error` and `Match` state.

Only an isolated context has a canonical pool of its own.
`Context.open_isolated` creates that pool with `Pool.open_named`, and
`Context.close` closes it. See [Contexts and
Threads](contexts-and-threads.md).

## Moving a value out of a scope

When a region computes one result that must outlive it, move the result to
a scope that outlives the region. `Scope.move` relinks a single allocation
onto another scope without copying it. The pointer does not change:

```x2c
Scope keep = Scope.new_named("results");
Scope.open();
char *text = xmemdup("survivor", 9);
Scope.move(text, &keep);
Scope.close();
puts(text);
Scope.destroy(keep);
```

To move an `Array`, `Map`, `Block`, or `Buffer`, call its `move_to` method.
The record, buffers, and any owned contents all move together. You can keep
using the same handle.

Calling `Scope.move` on the handle would move only the record. When you
closed the original scope, you would lose the buffers.

Move the array before assigning it to a variable outside the `auto` block.
The outer variable then refers to storage that belongs to `keep`.

```x2c
Scope keep = Scope.new_named("results");
Array values;
auto {
  Array local = [1, 2, 3];
  local.move_to(&keep);
  values = local;
}
printf("%s\n", values.repr());
Scope.destroy(keep);
```

```text
[ 1, 2, 3 ]
```

[Explicit Storage Ownership](storage-ownership.md) describes `move_to` and
owned contents.

A `String` or a `List` needs no move, because canonical values
outlive the scope that was active when they were built.

## Attaching a finalizer

A record that holds a resource outside the allocator, such as a handle
from a C library, can release it when the record is reclaimed.
`Scope.malloc_finalized` takes the function to run:

```x2c
~#include <stdio.h>
~typedef struct feed_parser feed_parser;
~static feed_parser *feed_open(void) { return (feed_parser *) 1; }
~static void feed_close(feed_parser *parser) { (void) parser; }
typedef struct Feed { feed_parser *native; } *Feed;

static void _feed_drop(void *ptr) {
  Feed feed = ptr;
  if (feed.native) feed_close(feed.native);
  feed.native = NULL;
}

Feed Feed.open(void) {
  Feed feed = Scope.malloc_finalized(sizeof(struct Feed), _feed_drop);
  feed.native = feed_open();
  return feed;
}
~int main(void) {
~  Scope.open();
~  Feed feed = Feed.open();
~  Scope.close();
~  return 0;
~}
```

The allocator calls the finalizer exactly once with the record's pointer
when you free the record with `Scope.free`, resize it to zero with
`Scope.realloc`, or close or destroy the owning scope. This includes
destruction of the root scope at shutdown. A detached `Scope` left alive at
shutdown appears in the leak report, and its finalizers do not run.

`Scope.move` keeps the finalizer with the record. After a resize, the
finalizer receives the resized pointer. A scope that closes destroys its child
scopes first and then reclaims its own records, newest first. A finalizer can
therefore still read older records allocated directly in the same scope. It
cannot read storage in a child scope. A `Map` with 65,536 or more buckets keeps
its hashes in a child scope, so do not use a large `Map` from a finalizer.

Observe three rules inside a finalizer.

- Do not free or move the record itself. The allocator has already
  unlinked it.
- Do not raise an error.
- Allocate in another scope unless you need scratch space that the scope
  being destroyed will reclaim during the same operation.

A wrapper can also release the native handle early. If its own `free`
method clears the native field, the finalizer has nothing left to do.

## `Block` and `Buffer`

`Block` is the fixed-width storage primitive. A `Block` owns a contiguous run
of elements of one width, chosen at construction, and tracks their length and
capacity. Its backing store comes from the active scope, so a
`Block` created inside an open region is freed when that region ends,
even if you never call `Block.free`.

```x2c
Block ids = Block.new(sizeof(int));
for (int i = 0; i < 4; i++) ids.push(&i);
int *values = ids.bytes;
printf("%zu of %zu, last %d\n", ids.len(), ids.capacity(), values[3]);
ids.free();
```

Read the `bytes` pointer after the last push, as in the example. When the
block grows, the buffer can move and an earlier copy of the pointer can
become stale. The `Block` handle stays valid. If you use a raw `Bytes`
pointer, keep the pointer returned by `Bytes.append` or `Bytes.reserve`, or
recover the handle with `Bytes.block`.

For an invalid argument, `Block.append` and `Block.reserve` raise
`<bad-arg>` and leave the storage unchanged. Capacity failures raise
`<size-limit>` and allocation failures raise `<alloc-fail>`. None returns to
the failed call.

An `Array` is a `Block` with element width `sizeof(Var)`. See [Strings,
Lists, Arrays, and Maps](collections.md).

`Buffer` is a text builder built on `Block`. It rejects an embedded NUL,
because it builds canonical `String`s, and it tracks the byte position and
leading indentation of the current line for `push`, `pop`, `indent`, and
`newline_indent`. Use `Block` for checked storage of some element type, and
`Buffer` for assembling text.

```x2c
String text;
auto {
  Buffer out = auto Buffer.new();
  out.write("case ").printf("%d", 7).write(":").newline_indent();
  text = out;
}
puts(text);
```

The `String` destination calls `Buffer.str` to intern the accumulated text.
`text` belongs to the canonical pool and stays valid after cleanup frees the
builder's storage. This pattern keeps the mutable builder inside the region
and the canonical result available outside it.

## Choosing when to free storage

Free storage when the work that needs it is finished: a request has ended, a
file has been parsed, or temporary values have been combined into one result.
Do not wrap a scope around canonical values that already outlive it. That
scope frees nothing and adds a close you can forget.

A scope does not prevent dangling pointers:

```x2c
static char *leaked_label(void) {
  Scope.open();
  char *label = xmemdup("temporary", 10);
  Scope.close();
  return label;
}
```

`Scope.close` freed that storage. The returned pointer is dangling, and
every later use of it is undefined behavior. A use can read stale bytes,
corrupt the allocator, or seem to work for a while.
`Scope`s make lifetimes explicit and cheap to end. They do not check at
runtime that a value has stopped being used. The same applies to a boxed wide
`Var`: if you keep the `Var`, you must keep the scope that allocated the box.

The compiler warns about this example because the escape is visible in the
source: `label` is allocated between an open and its close and read after
it.

To avoid dangling pointers:

- Return a canonical value (a `String`, a `List`, or a `Symbol`) when a
  result must cross a scope boundary.
- Use a container's `move_to` method, or `Scope.move` for a single
  allocation, when mutable storage must outlive its region.
- When unsure, let the caller create the scope and pass the slot down. The
  lifetime is then chosen where the caller can see it.

## Lifetime warnings

Every allocation in this chapter belongs to a region: a part of the program
that owns storage and ends at a known point. Regions are `auto` blocks,
`Scope.open` and `Scope.close` pairs, `auto (&slot)` pushes, initializer `auto`
locals, `Scope` locals that `Scope.destroy` ends, `Pool.open` brackets, and
the function's own locals and parameters.

The rule is: a value allocated inside a region must not be reachable after
that region ends. A container's `move_to`, `Scope.move` of a single
allocation, `Context.export`, `List.promote`, and returning a canonical value
all follow the rule, because each gives the storage an owner that outlives
the region.

Ordinary translation warns when code breaks the rule. The warning includes the
value's name and the way it leaves, and a note gives the line that opened
the region. A value leaves when it is:

- returned;
- assigned to a local declared outside the region;
- stored through a parameter, through an unknown pointer, or into a static;
- stored into an object that belongs to another region;
- held by a List cell, as in `cons(a, rest)` or `%($a)`, or captured by a
  closure that leaves;
- handed to a function that stores it in one of those places, as shown by
  a local body or a published `$region.effect` contract.

The address of a local or parameter is reported the same way when it
outlives the function. [The Region Model](regions.md) gives the limits of
that check.

Two more warnings come from the same check.
`after-free` reports a local read after a call freed it, such as
`Scope.free`, `Array.free`, or `cleanup`. `bad-free` reports `Scope.free` or
`Scope.realloc` given a literal, a local's address, or other storage no
`Scope` allocator returned. Findings are errors in a `meta` function or
under `--strict-regions`. See [The Region Model](regions.md).

The check can also warn about correct code that stores one `auto` local in
another. See [Warnings about correct
code](regions.md#warnings-about-correct-code).

Code that follows the patterns in this chapter compiles without warnings:

<div class="reading-wide">

```x2c
~typedef struct Entry { int id; } *Entry;
~int main(void) { Scope keep = NULL; Scope.push(&keep); Entry e = adopt(&keep);
~  Scope.pop(); Scope.destroy(keep); return e != NULL && !label().len(); }
static Entry adopt(Scope *keep) {
  auto {
    Entry entry = xcalloc(1, sizeof(struct Entry));
    Scope.move(entry, keep);
    return entry;
  }
  return NULL;
}

static String label(void) {
  auto {
    Buffer out = Buffer.new();
    out.write("ready");
    return out;
  }
  return NULL;
}
```

</div>

`Scope.move` moves the storage into a scope the caller owns. The `String`
return destination calls `Buffer.str`, which produces a canonical `String`
that its pool owns.

A warning does not stop translation. When a warning describes a lifetime
you arranged another way, you may keep the code. The warnings cover one
lexical pattern. [The Region Model](regions.md) lists what they do not
cover, the exemptions, and how the check works. To observe a dangling read
at run time, link the program against `libx2c.a` and compile with
`cc -fsanitize=address,undefined`.

## Ordinary C storage

x2c is a superset of C, and it does not change automatic or static storage.
Locals, arrays, and `struct` values live on the stack and end at the
closing brace; `static` and file-scope objects last for the program.
`Scope`s govern only what you explicitly allocate through them.

Many library types store their state in memory the caller provides, so a
loop can iterate without calling the allocator:

```x2c
~List items = %(1 2 3);
struct Iter storage;
Iter walk = items.iter(&storage);
Var value;
while (walk.try_next(value)) printf("%ld\n", value.integer());
```

`storage` is an automatic variable. Nothing here needs freeing or a scope;
see [Iteration](iteration.md) for the protocol.

## Where to go next

- [Contexts and Threads](contexts-and-threads.md) gives work and threads their
  own scopes.
- [The Region Model](regions.md) covers the lifetime check.
