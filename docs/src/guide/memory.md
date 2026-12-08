# Scopes and Lifetime

x2c has no garbage collector and no reference counting. As in C, you
decide when each allocation is freed. x2c storage is of three kinds:

- Small values stored inside a `Var` allocate nothing.
- Canonical `String` and `List` values belong to an interning pool. By
  default they last until the process exits.
- Mutable storage belongs to a *scope*. A scope frees its allocations
  together.

A *region* is a stretch of code whose allocations end together, such as an
`auto` block; [The Region Model](regions.md) lists every form. The [system
macros](system-macros.md) provide `auto` for an open region, `auto (pointer)`
for a temporary destination, and initializer `auto` for an explicitly owned
local. Classes can also supply early `free` operations. The [standard library
overview](../library/overview.md) links to the detailed API reference.

## Where each value is stored

A `Var` is eight bytes. Integers that fit, doubles, pointers, `Symbol`s,
`Null`, and `void` are stored in those bytes and allocate nothing. The wide
scalars do not fit alongside a tag: `long`, `unsigned long`, `long long`,
`unsigned long long`, and `long double`. Those go in an immutable box
allocated in the active scope, and the `Var` holds its address:

```x2c
Var small = 42;
long huge = 1L << 60;
Var boxed = huge;
printf("%ld %ld\n", small.integer(), boxed.integer());
```

Both `Var`s are eight bytes; only the second one allocated. A boxed `Var`
is valid while the scope that allocated the box is alive. See
[Values and Var](values.md) for the encoding itself.

A non-empty `String` and every `List` cell built by `cons` are interned:
equal content becomes one canonical pointer. An interning pool holds these
values. By default they stay valid for the rest of the process.
You do not free them, and you do not keep a scope alive to hold them. A
canonical `List` does not extend the lifetime of a mutable object stored
inside it. The
`Pool` calls described below give temporary `String` and `List` structure a
shorter lifetime.

All other storage is mutable and belongs to a scope: `Block`, `Array`,
`Map`, `Buffer`, wide `Var` boxes, and anything you request with
`Scope.malloc`, `Scope.calloc`, or `Scope.memdup`.

## A scope is a group of allocations

The public C-style names `xmalloc`, `xcalloc`, `xrealloc`, `xfree`, and
`xmemdup` alias `Scope.malloc`, `Scope.calloc`, `Scope.realloc`, `Scope.free`,
and `Scope.memdup`. They have the same signatures, error behavior, and
compile-time availability. They are available through the standard prelude:

```x2c
char *word = xmemdup("first", 6);
word = xrealloc(word, 32);
strcpy(word, "second");
puts(word);
xfree(word);
```

New allocations belong to the active scope. A nested open region
or pushed scope becomes the destination for new allocations. Resizing an
existing block preserves its owner. Allocations left in a scope are reclaimed
when that scope ends; the default root ends at thread or process shutdown.

`xmalloc(0)` and zero-sized `xcalloc` requests return distinct managed
pointers. `xmemdup(NULL, size)` and `xmemdup(ptr, 0)` return NULL.
`xrealloc(NULL, size)` allocates, even when `size` is zero.
`xrealloc(ptr, 0)` frees a nonnull pointer and returns NULL. `xfree(NULL)`
does nothing. Size overflow and allocation failure follow the corresponding
`Scope` operation's errors.

Keep native allocations with their native allocator. For example, a buffer
allocated by `getline` must use native `free`. Passing that buffer to `xfree`
or `xrealloc`, or passing managed memory to native `free` or `realloc`, is
undefined behavior.

A *scope slot* is a variable of type `Scope`. New allocations go to the
scope held by the active slot. Each thread starts with one active slot;
`Scope.push`, described below, selects another. `Scope.open` stores a new
scope in the active slot, linked to the scope the slot held, and so opens a
region;
`Scope.close` frees everything allocated inside it and restores the earlier
scope. Between them, the allocation calls go into the open region:

```x2c
Scope.open();
char *line = xmalloc(32);
snprintf(line, 32, "%d bytes", 32);
puts(line);
Scope.close();
```

Open regions nest. Each `Scope.open` must be paired with exactly one
`Scope.close`. Use a nested region to free temporaries before the
surrounding work finishes.

The runtime checks each close against the active slot. An empty open
region closes normally. An extra close, or a close from a different
pushed slot, raises `<bad-state>` and leaves the open region intact.
A matching `catch` can handle the error. Without one, the default policy
aborts the program.

These calls return managed memory. `Scope.realloc` resizes it and may return
a different pointer. `Scope.free` frees it before the close. Most storage
does not need `Scope.free`, because the close frees the whole region. Pass a
function to `Scope.malloc_finalized` to run it when the allocator reclaims
the storage. See [attaching a finalizer](#attaching-a-finalizer).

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

When several operations should allocate in the same scope without passing a
slot to every call, `Scope.push` makes a slot active and `Scope.pop`
restores the previous one. `Scope.pop` with no push outstanding raises
`<bad-state>`. `Scope.destroy` raises the same cause for the current active
root or a scope named by a slot still on the pushed stack. The scope is left
intact. Uncaught, `<bad-state>` aborts the program.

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

A pool bracket frees only canonical values. A `Context` frees more: one
open `Context` owns a `Scope`, `Error` state, `Match` state,
and, when it is opened isolated, a canonical-value pool of its own.
`Context.open_isolated` calls `Pool.open_named` to get that pool, and
`Context.close` closes it. Use `Pool.open` when only canonical `String` and
`List` structure must be freed. Use a `Context` when the `Scope`, the
`Error` state, and the `Match` state must also end with it. See
[Contexts and Threads](contexts-and-threads.md).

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

A container is more than one allocation. An `Array`, `Map`, `Block`, or
`Buffer` is a record that holds separate buffers, so `Scope.move` moves only
the record and leaves the buffers in the region. Move a container with its
`move_to` method. It moves the record, the buffers, and any owned contents
together, and the handle does not change:

```x2c
Scope keep = Scope.new_named("results");
Array values;
auto {
  values = [1, 2, 3];
  values.move_to(&keep);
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

The finalizer runs exactly once with the record's pointer: on `Scope.free`,
on a `Scope.realloc` to size zero, when the owning scope is closed or
destroyed, or when shutdown destroys its owning root scope. A detached
`Scope` that is still live at shutdown is reported as a leak, and its
finalizers do not run. The finalizer follows the record through `Scope.move`,
and `Scope.realloc` keeps it and passes the resized pointer.
Records are reclaimed most recent first, so a finalizer can still read older
records in the same scope.

A finalizer has three rules. The record is already unlinked when its
finalizer runs, so the finalizer must not free or move the record itself.
It must not raise. It may allocate into other scopes, and into the scope
being destroyed only for scratch that the same destruction reclaims.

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

The example reads `values` after the last push. Growth reallocates and
moves the `bytes` pointer, so a copy taken before an append can be stale
afterwards. The `Block` handle stays valid across growth, so pass the handle
around. If you work
through the raw `Bytes` pointer, use the forms that return the pointer,
`Bytes.append` and `Bytes.reserve`, or recover the handle with `Bytes.block`.
`Block.append` and `Block.reserve` raise `<bad-arg>` on a bad argument and
leave the storage unchanged. Capacity and allocation failures raise
`<size-limit>` and `<alloc-fail>`. None of these errors returns to the
call. `Array` is a `Block` whose element width is
`sizeof(Var)`; see [Strings, Lists, Arrays, and Maps](collections.md).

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
