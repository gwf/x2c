# The Region Model

Suppose you allocate a buffer with `xmalloc` inside an `auto` block.
What happens if you return a pointer to the buffer? Leaving the block
frees the buffer before the caller can use it. The compiler checks for
cases like this when it translates your program.

## The invariant

A value allocated in a region must not be reachable after that region
ends.

An `auto` block is one kind of region. A pair of calls to `Scope.open`
and `Scope.close` is another. The compiler checks for regions before
lowering the code, while it can still see the opening call alongside
the `defer` that closes the region.

The checker also tracks scopes selected with `auto (&slot)` and pools
opened with `Pool.open`. A local with a deferred release forms a region,
as does the storage a local `Scope` owns until you call `Scope.destroy`.
The function's own locals and parameters form a region that ends when
the function returns.

The checker looks for four ways a reference can outlive its region.

- The function returns the reference.
- The program saves it in storage declared outside the region, such as
  an outer local, a static variable, or an object a parameter points to.
- The program saves it in an object that belongs to an outer or sibling
  region.
- The program stores it through a pointer whose target the compiler
  cannot identify. This includes a store through a pointer you pass to
  another function.

For a handle with a release contract, the position of `auto` determines
which value gets released.

- `auto T h = acquire();` releases whatever `h` holds at block exit.
- `T h = auto acquire();` saves the original handle for release at block
  exit. Clearing `h` leaves that release in effect.

With the first form, you can save the handle in another local and clear
`h`. In straight-line code at the same block depth, the checker then
permits you to return the saved handle if the allocating scope remains
alive and no other cleanup owns the handle.

A branch complicates the check. Suppose one arm replaces `h`, which you
declared outside the branch. The checker treats both the old and the new
handle as possible targets of the cleanup. If one arm clears `h`, the
other can still leave the old handle in place. In strict mode the compiler
can reject a return of the old handle even if both arms clear or replace
it, or if the only arm that kept it has already returned.

A forward `goto` can skip the assignment that clears `h`. Even on the path
that executes the assignment, strict mode can reject a return immediately
after it. Once the checker has reached all the outstanding target labels,
it recognizes a subsequent straight-line assignment that clears `h`.

## Exemptions

A pool owns each canonical `String` and `List`, so closing a `Scope` leaves
them intact. Inside a `Pool.open` region, the checker tracks values created
in that pool just as it tracks scope allocations. This includes results of
`String.new` and `String.malloc` and `List` cells returned by a helper.

Both `cons(a, rest)` and `%($a)` retain their arguments in the cell's pool.
An argument from that pool stays there. If an argument comes from a
shorter-lived region, the checker reports the store.

When you change the owner of storage with `move_to`, `Scope.move`, or
`Context.export`, the allocation survives the end of its original region.
The same principle applies when you promote a value to an ancestor pool with
`String.promote`, `List.promote`, or `Atom.promote`.

For an `Array`, `Map`, `Block`, or `Buffer`, use `move_to` to move the whole
container. `Scope.move` moves only the allocation you give it. The buffers
stay behind, so the checker still associates the container with its original
region. This includes packed arrays such as `ArrayInt` and families you
declare with `$array.of`. If `output` points to the caller's `Scope`, move
the packed array and its storage with `values.block().move_to(output)`.
Keep any borrowed elements alive separately.

To return mutable storage, you normally move it into a caller's slot. The
checker stops tracking the value there. If you move the value into a local
`Scope` in the same function, the checker tracks it with that scope. After
`Scope.destroy`, the checker reports a return or store of the value. In
strict mode and in the optional audit, it also reports a plain read.

A typed conversion copies. Assigning a `Block`, `Buffer`, or `Array` into a
`String` or `List` declaration produces a new canonical value with its own
owner, so the target does not inherit the region. The pass classifies the
assignment by the declared type through the compiler's `Var` tag for that
type, as the converter does. A `String *` or `List *` points at storage and
gets no exemption.

Every region a function opens ends before the function's own storage. The
address of a local can therefore be stored into another local, or into an
object of a region the function opens, without a warning.

A closure that captures a local with `using &name` shares a cell in the
`Scope` active where you declared the local. Moving the `Func` with
`Scope.move` leaves that cell in its original scope. The checker reports a
return that would let the closure outlive the cell. A scalar captured by
value moves with the closure. A reference parameter already aliases the
caller's object. Keep that object alive for every call.

A store into a place that an earlier `defer` in the same block writes
back, as `with` does, is undone before the block ends and is not reported.
A store made before that `defer`, or after a `defer` that runs on only one
branch, is reported, because a `return` between them leaves the place
holding the value.

A destination that converts its value by copying does not keep it: a `List`
parameter given an `Array`, or a `Var` given a C string, which it boxes as a
fresh `String`. A copy into a container is fresh storage of the active
region, and the pass tracks it. An `Array` given a `List` or an `Iter` makes
such a copy, and so does a conversion either way between a typed `Array` or
`Map` family and its boxed family. A local C array passed on, returned, or
stored counts as the address of its first element.

A number holds no address. A value of integer, floating-point, or enum
type, or a destination of such a type, carries nothing the pass tracks.
An address cast to `intptr_t` and then returned does not report, and a
pointer cast back from that number is not followed. The exception is a
`Var` given a `long`, `unsigned long`, `long long`, `unsigned long long`, or
`long double`. The `Var` boxes the number, and the pass tracks the box as
fresh storage of the active region.

## Warnings about correct code

Each initializer `auto` local forms its own region. The checker does not
compare the order in which those regions end. It therefore warns when you
store one `auto` local in another object, even if that object is released
first:

```x2c
Array inner = auto [];
Array outer = auto [];
outer.push(inner);
```

Cleanup runs in reverse order, so `outer` is released before `inner` and the
program is correct. The checker still reports that `inner` can outlive its
region. The same warning appears when `outer` is declared in a nested block,
when you free `outer` yourself, and when a handle with a `$region.effect`
contract keeps another `auto` handle.

If you declare `outer` first, the warning is accurate: `outer` still holds
`inner` after `inner` is released.

When both objects can share a lifetime, allocate them in one region:

```x2c
auto {
  Array inner = [];
  Array outer = [];
  outer.push(inner);
}
```

Otherwise, check that the object that keeps the handle is released first.
Ordinary translation continues after the warning. `--strict-regions` and
`meta` functions reject the store, so there you must use one region.

## What the warnings do not cover

Suppose you store an address from the current function's frame through a raw
pointer. If the destination is unknown or belongs to a parameter's object,
ordinary translation issues no warning for that store. The code may register
a temporary borrow and undo it during cleanup. The checker does not prove
that cleanup occurs. You must still meet the C lifetime contract.

The compiler continues to check returned addresses, static stores, known
retaining operations such as `Array.push`, and regions that have already
ended. The experimental `x2c graph certify` command reports the possible
escape. In a meta function it remains an error.

The check covers lexical regions and the storage it tracks. It does not
cover:

- storage from plain `malloc` or a C library;
- pointer arithmetic and casts through raw C types;
- values reached through a field of a stack `struct`, which the pass treats
  as one storage, so an address kept in a field of a struct that is copied
  out is not followed;
- callbacks and function pointers, including entry points a Lisp binding
  calls;
- calls into functions defined in other units that do not declare a
  `$region.effect` contract; such a call is assumed to keep none of its
  arguments and to return no tracked storage;
- other aliases of storage that `Scope.free` or `Scope.realloc` ended; the
  pass ends only the local passed to the call, and it reports a free only
  of storage it can see is not from a Scope allocator: a literal, the
  function's own storage, or a pooled value;
- `Context` regions, which are not modeled;
- deferred cleanup calls whose targets have no declared release contract;
- a release inside a branch, which leaves the region open for the
  statements after that branch.

Even with `--strict-regions`, the checker can miss a store through an
output parameter. Suppose a helper allocates an `Array` inside the caller's
`auto` block and assigns it to an outer local through `Array *out`. The
`Array` expires when the block ends. Allocate it in a scope that covers
every use.

The checker can also miss uses of borrowed `catch` details after the arm
ends. To keep a copy, call [`Error.snapshot`](exceptions.md#catching-by-cause)
inside the arm.

When you use `Scope.transfer` to attach a scope to a new parent, destroying
the parent also destroys the attached subtree. Even with
`--strict-regions`, the checker can miss a later use of that storage.

The checker can miss the backing storage of a typed Map or Set when you
use `Scope.move` on its handle. Use `values.move_to(output)` to move the
whole collection into the caller's `Scope`. Keep any borrowed elements
alive separately.

If a closure captures several values, the checker can miss a borrowed
value even when it tracks the shared cells. Keep all borrowed captures
alive for every call to the closure.

The checker can also miss a replacement of an `auto` local through a
reference parameter. If you declare `auto T h = acquire();` and a helper
replaces `h` through `T &slot`, cleanup releases the replacement at block
exit. A second local holding that same handle does not extend its lifetime.

The checker visits statements in source order. A backward jump can
carry a new cleanup owner to an earlier return without a diagnostic.
When a `?:` initializer selects between two handles for cleanup, the checker
can miss one of those owners.

Each of these can produce a dangling pointer with no warning. A program
without warnings is not proven memory safe.

## Cross-unit contracts (`$region.effect`)

A function declaration may carry a lifetime contract with `$region.effect`:

```x2c
Array make_items(void);
$region.effect(make_items, %(alloc));

void keep_item(Array dst, Var item);
$region.effect(keep_item, %(summary 0 ((1 (param 0)))));
```

The first argument names a declared function directly (such as `foo`,
`Type.method`, or a template method inside a macro). The second argument is a
literal contract datum:

- `(alloc)`, `(alloc slot)`, `(alloc pool)`, `(alloc final)`, `(alloc moved)`
- `(free)`, `(free scope)`, `(free pool)`, `(close local)`
- `(open scope)`, `(open pool)`, `(open slot)`, `(close scope)`,
  `(close pool)`, `(close slot)`
- `(move)`, `(exit)`
- `(wrap)` for a representation conversion that returns argument 0 with
  the same storage identity. Boxing or unboxing a handle this way makes no
  allocation. Freeing the converted handle ends the original handle too.
  A `(summary 0 ((0 return)))` contract permits a result to alias argument
  0 without promising that identity.
- `(summary OWNER SINKS)` where `OWNER` is a bit mask (`1` for Scope, `2` for
  Pool, `3` for both, `0` for neither) and `SINKS` is a list of `(INDEX TARGET)`
  or `((element INDEX) TARGET)` pairs with `TARGET` one of `return`, `result`,
  `static`, `unknown`, `retained`, `(param INDEX)`, or `(raw INDEX)`.

Non-static contracts are published in the unit's `.xi` interface and exported by
packages imported with `import "pkg"`, so callers in other units check calls
against the declared contract without reading the callee's body. Static
contracts stay private to the defining unit. A contract also certifies a
`meta native` function for use in `meta` bodies.

When a function with a `(summary OWNER SINKS)` contract is defined, the region
pass verifies that its inferred summary stays within the declared contract
(`inferred <= declared`) and reports a `region` diagnostic when the body exceeds
it. For example, a body that stores argument 0 in a static exceeds
`(summary 0 ())`.

The compiler treats allocation, release, open, close, move, exit, and wrapper contracts
as programmer-supplied axioms. It uses these declarations at call sites.
It checks the bodies of visible functions that declare summaries.
Conflicting declarations are parse errors.

## Strict region checking (`--strict-regions`)

Pass `--strict-regions` to `x2c translate`, `x2c build`, `x2c run`, or
`x2c script`, or place `#pragma x2c strict-regions` in a source unit, to
enforce region safety strictly:

- Region violations (`region`, `after-free`, `bad-free`, and contract mismatches) become hard errors that stop translation before writing `.c`,
  `.h`, or `.xi` outputs.
- The two conservative checks normally reserved for `meta` functions and
  `x2c graph certify` are enabled: raw pointer stores of frame addresses into
  unknown or parameter destinations, and plain reads of values whose region has
  ended.
- Calls to unannotated external C functions remain allowed and continue to
  default to an empty summary.

With the command-line flag, a region error in any input preserves all
previous outputs and publishes no files from that invocation. A source
pragma applies to the translation unit that contains it. A failure there
preserves that unit's outputs, and other units can still produce files.

The compiler strips `#pragma x2c strict-regions` from generated C and headers.
Changing `--strict-regions` invalidates cached outputs in `x2c build`.

## Optional lifetime proof

The lifetime proof is experimental. Installed compilers provide it through
`x2c graph certify`.

`x2c graph certify` checks selected entry points and the functions they can
call across the supplied source units. It applies the same region ownership
and parameter-effect rules as the compiler's local pass, then checks whether
every reachable memory effect is covered. A `proved` result establishes the
scoped lifetime invariant for those paths under the native effect assumptions
listed in the report. If a root hands storage to its caller or another owner,
the report lists the remaining release obligation.

The audit distinguishes a proven lifetime violation from an incomplete
proof. An unknown call, pointer cast or arithmetic, indirect storage access,
aggregate copy, or unmodeled scope ending is an obstacle, not a compiler
warning or error. A project may provide explicit native effect contracts to
the audit; they are assumptions of its result and do not change compilation.
The optional command and its contract format are described in the
[source graph reference](https://github.com/gwf/x2c/blob/main/commands/graph/README.md#conditional-lifetime-proof).
The proof concerns scoped ownership and lifetime. It does not establish
general C memory safety or correctness of emitted code.

## How the check works

The compiler summarizes two facts about each function.

- Can the result use storage from a `Scope`, a `Pool`, or both?
- Where can each parameter end up? The function can return it directly,
  retain it in a newly allocated result, store it in another parameter's
  object or a static, or write it through an unknown pointer.

The compiler distinguishes raw stores from operations known to retain
values. This keeps calls through helpers subject to the same diagnostic
rules in ordinary code, audits, and meta functions.

A caller's summary depends on its callees' summaries. The compiler therefore
checks every function in a unit repeatedly until a full pass changes no
summary. It reports the warnings from that final pass.

On each pass the compiler keeps a stack of open regions and records what it
knows about each binding. These facts include its parameter index, the
region it came from, the local whose address a pointer holds, and whether
the storage has already been freed.

An address taken with `&` belongs to the storage it names. The address of a
local, a parameter, or a compound literal belongs to the function's own
storage. An address reached through a pointer, such as `&box->value`, belongs
to whatever that pointer holds, so an address inside a parameter's object
counts as that parameter in the summary. A caller of a function that returns
`&box->value` therefore receives its own borrowed address as the result. An
argument to a reference parameter is the address of the object it names, so
`bind(object)` with `T &` is checked as `bind(&object)` with `T *`.

A `meta` function is walked the same way when it is defined, against the
summaries of the `meta` functions defined before it. A compile-time call
frees its locals when it returns, so a finding in a `meta` body is an error
and the definition is rejected; see
[Meta Functions](meta-functions.md). A native function without a declared
contract takes a summary its signature implies; see
[Native modules](meta-functions.md#native-modules).

Inferred summaries stay inside the unit. A dependent unit collects its includes
before those units are transformed, and parallel workers do not share
transformed units, so inferred summaries are not written to `.xi` interfaces.
For a call into another unit, the pass reads any `$region.effect` contract
published in that unit's `.xi` interface (including the runtime library's own
headers and imported packages), falling back to an empty summary for
unannotated external functions. As a result, a cross-unit function that retains
an argument or allocates tracked storage must declare a `$region.effect`
contract for callers in other units to check it.

<a id="where-the-design-sits"></a>

## Related lifetime checks

The region check is based on the ML Kit and Cyclone. The ML Kit inferred
regions and a region-annotated program from an unannotated one. Cyclone made
regions part of the type system of a C-like language and checked pointer
lifetimes against them. From the ML Kit, x2c takes the idea that regions are
the unit of deallocation; from Cyclone, the idea that a C program can be
checked against them. The regions are the ones the author wrote with
region `auto` and the `Scope.open` and `Scope.close` calls. The check produces diagnostics at translation time. Strict mode and
compile-time code treat findings as errors.

Rust and Swift put ownership and lifetime in the signature. Every call is
checked locally against a declared contract, and a violation is an error.
x2c infers effects inside a unit and can check callers against explicit
lifetime declarations across units. Ordinary translation reports lifetime
warnings, and strict translation rejects a unit with a finding.

Go's escape analysis and Infer use the most similar methods. Go computes
per-function escape facts and uses them to choose between stack and heap
allocation. Infer computes per-procedure summaries and propagates them
across a program to report memory and lifetime defects. x2c's pass applies
Infer's method to Go's kind of fact: it computes summaries per function
within one unit and uses them for warnings.

## Where to go next

- [Lifetime warnings](memory.md#lifetime-warnings) shows the warnings in
  ordinary code.
