# Errors and Cleanup

x2c adds structured errors to C. `raise` records an `Error`, a filtered
`catch` selects it by cause, and `finally` and `defer` run cleanup when a
block exits early. The [system macros](system-macros.md) attach the same
`defer` cleanup to managed locals and to region `auto`, `with`, and `$lock`
bodies. The [language reference](../reference/language.md#errors-and-cleanup)
gives the full statement rules.

## One error protocol

The code that first detects a failure raises one structured `Error`:

<!-- ignore: standalone raise-site illustration; requested is supplied by its owner -->
```x2c,ignore
raise %(size-limit (operation "Block.reserve") (capacity $requested));
```

The first item is a compact `Symbol` naming the cause. The remaining items are
`(key value)` detail pairs. `Error` also records the source location. A handler
branches on the cause. Put the reporting mechanism and the module that found
the failure in the details.

Choose the most specific of the 31 [shared
causes](../reference/language.md#shared-causes). For example, use
`<bad-arity>` for an argument count, `<bad-types>` for unsupported dynamic
operand types, `<not-found>` for a missing external resource, and
`<invariant>` for an impossible internal state.

You can add any detail keys without changing the cause. The values must be
immutable. You can supply `Null`, numbers, enum values, `Symbol`s, `Atom`s,
`String`s, and `List`s of these. See the
[reference](../reference/language.md#raise) for the full rule.

Raising a shared cause never returns control to the failed call. The runtime
runs the intervening cleanup and transfers control to a matching filtered
`catch`. Without a handler, the program aborts by default.

If a constructor's preconditions hold and it returns, you have an
initialized object. A failed open, read, write, or format operation raises
an error instead of returning null, `void`, or a fallback value.

Return values still carry ordinary results. Clean EOF, a missing `Map` key,
iterator exhaustion, and numeric text that does not parse are not `Error`s.
APIs such as `File.readline_into`, `Map.try_get`, `Iter.try_next`, and
`String.try_long` keep those expected outcomes separate from their value
output.

## Catching by cause

`try` requires a following `catch`, `finally`, or both. A bare `catch:`
handles every cause. Filtered `catch` arms select the newest `Error` by
matching `%(cause *details)`:

<!-- ignore: illustrative `Block` and reporting callbacks are omitted -->
```x2c,ignore
try {
  block.reserve(requested);
}
catch %(size-limit * (capacity ?count) *): {
  printf("could not reserve %ld elements\n", count);
}
catch %(bad-arg *detail):
  report_bad_argument(detail);
catch:
  report_unknown_error();
```

Filters use the patterns and binder rules of `match`. A `?name` binder
declares a `Var`, and a `*name` binder declares a `List`. The runtime tries
the arms in source order. If you include a default arm, `catch:`, put it
last.

The runtime evaluates the filters once each time you enter the `try`. It
prepares the program for a literal pattern just once for the life of the
process, as it does for a literal in `match`. If the pattern interpolates a
runtime value with `$`, the runtime prepares that arm's program on every
entry.

An automatic local or parameter you assigned directly keeps its value when a
`raise` transfers control to a `catch`. Your source needs no
optimization-specific qualifiers for that.

When no arm matches, the `Error` continues outward. Selecting an arm consumes
the errors accumulated since that `catch` was registered. Older errors remain
available to the enclosing handlers.

The selected `catch` is removed before its body runs. A handler can therefore
translate a lower-level cause without catching its replacement:

<!-- ignore: illustrative parser and source bindings are omitted -->
```x2c,ignore
try parse_config(source);
catch %(malformed *cause):
  raise %(bad-state (operation "load-config") (cause $cause));
```

The matched details are borrowed from the selected `Error` and remain valid
through that `catch` arm. If they must survive the arm, copy them first with
`Error.snapshot`. If translation is unnecessary, omit an arm and let the
original cause continue outward.

A wildcard cause binder handles any cause while retaining access to its
details. Snapshot the details inside the arm when they must survive it:

```x2c
Symbol code = 0;
List detail = nil;
try raise %(bad-arg (operation "load"));
catch %(?caught *fields): {
  code = caught;
  detail = Error.snapshot(fields);
}
printf("%s %s\n", code.str(), detail.repr());
```

```text
bad-arg ((operation "load"))
```

A pattern in the cause position selects several causes in one arm, and
`raise` accepts the bound cause as `$code`. This arm raises the selected
cause again, adding an index and the original error as its `cause` detail.
Every other cause continues outward:

```x2c
try raise %(conv-range (value 300));
catch %((!or ?code bad-enc conv-range) *cause): {
  List lower = cons(code, cause);
  try raise %($code (index 0) (cause $lower));
  catch %(?outer *detail): printf("%s %s\n", outer, detail.repr());
}
```

```text
conv-range ((index 0) (cause (conv-range (value 300))))
```

Put a wildcard arm after any specific filters that should handle a cause
first.
Like any matching arm, it consumes the selected errors and does not catch an
error raised by its own body.

## Handlers and policy

A filtered `catch` transfers control out of the raising call. Programs that
embed x2c may also install observing handlers with `Error.push`. An observing
handler runs inside the raising call, receives the errors accumulated since
its registration, and returns:

- `<handled>` to consume those errors and stop;
- `<declined>` to leave the errors accumulated and continue outward;
- `<fatal>` to terminate without allocating.

`<unwind>` is reserved for compiler-generated filtered catches.

An observing handler cannot consume a non-returning cause with `<handled>`.
If it tries, `Error` terminates the process. Use a filtered `catch` to recover
outside the failed call.

The handler borrows its `Error`s for the duration of the callback. `Error.pop`
closes the handler and reclaims everything accumulated since its registration,
including declined or collected `Error`s. Use
`Error.snapshot(value)` to retain a value beyond a callback; it copies into the
caller's ordinary `Scope` and canonical `List` and `String` pools.
`Error.since(mark)` also returns a snapshot in the caller's scope and pools.

If every handler declines, the cause's policy selects the result:

| Policy | Result |
| --- | --- |
| `<abort>` | render if possible, then terminate without further allocation |
| `<log>` | render once, consume the newest `Error`, and continue |
| `<collect>` | retain the `Error` without rendering and continue |
| `<ignore>` | consume the newest `Error` without rendering and continue |

Every shared cause defaults to `<abort>` and cannot be reconfigured. A process
may set policy for unknown and user-defined causes only. The code that raises
chooses the cause; the embedding caller chooses the policy.

`Error.policy_set` accepts only the four dispositions in the table. Passing
another disposition raises `<bad-arg>` and leaves the previous policy
unchanged. It also rejects `<log>`, `<collect>`, or `<ignore>` for every
non-returning cause, leaving those policies at `<abort>`. Unknown `Error`
causes remain legal and default to `<abort>`.

The default `Logger` registers an observing `Error` handler. When an
uncaught `Error` has the `<abort>` policy, the handler reports it on one
line on standard error. The process then aborts:

<div class="reading-wide">

```text
x2c: uncaught <bad-state> in main (config.x:12): operation load-config, path x.toml
```

</div>

The line includes the cause, the function and line that raised the error,
and the detail pairs. For an error in the runtime library, the line omits
the library's source location. The `operation` detail identifies the call.

With the `<log>` policy, the handler writes a structured `<err-report>`
event. Set `X2C_DEBUG` in the environment to see uncaught errors in that
format too, with the full details and location. If you install your own
global `Logger` or add a sink to the default one, you receive the full event
under either policy.

After reporting the error, the handler declines it. The runtime then
transfers control or consumes the accumulated errors as required.

## `finally` and `defer`

Both forms run cleanup when control leaves their region: on normal exit, on
`return`, `break`, `continue`, or an outward `goto`, and when an `Error`
transfers through the region to a selected `catch`. They do not run when an
uncaught `Error` aborts the program, or when native code calls `exit` or
`longjmp`. The two forms differ in what they attach to.

`finally` attaches to one `try` and runs after its body or selected handler:

```x2c
static String first_line(String path) {
  File input = File.open(path, "r");
  String line = NULL;
  try {
    line = input.readline();
  }
  finally {
    input.close();
  }
  return line;
}
```

The `defer` statement attaches to the enclosing block. Multiple `defer`
statements in a block run last-in, first-out:

```x2c
static String first_line(String path) {
  File input = File.open(path, "r");
  defer input.close();
  String line = input.readline();
  return line;
}
```

Because `File` implements `Cleanup`, the first two statements can also be
written as `auto input = File.open(path, "r");`. Use `defer` for a block
exit that needs a different action, and `finally` for cleanup that belongs
to an existing `try` statement.

Use either form to release resources. Recovery belongs in a `catch`. Keep
expected absence, exhaustion, and parse outcomes in return values, and let
`Error`s propagate.

A `finally` body cannot define a label. Its statements run on every path
that leaves the region, so the generated C repeats them, and a label among
them would be defined more than once. x2c reports an error at the label. A
`goto` that leaves the region is allowed, as is one inside the `try` body.

A `return`, `break`, or `continue` that leaves a `finally` or `defer` body
leaves its frame first. When that body is running for a propagating
`Error`, the transfer discards the `Error`, as a handler that returns does.

### Raising during cleanup

If cleanup can fail, handle that failure inside the cleanup code. A `raise`
in a `finally` or `defer` body transfers control to the enclosing handler.
Execution never resumes in the cleanup that raised the error. Each cleanup
runs at most once on an exit path.

If an `Error` was already propagating, the new one replaces it. The runtime
discards the pending error and its details. Only the replacement reaches a
`catch`. If no enclosing handler matches, the program terminates.

### Return expressions run before cleanup

A `return` expression is evaluated and saved before cleanup runs. Cleanup then
executes, and the saved value is returned:

```x2c
static String first_line(String path) {
  auto input = File.open(path, "r");
  return input.readline();
}
```

Here `readline` runs while the `File` is open, then the `File` closes, then the
saved `String` is returned. Cleanup cannot change which value the return
expression already produced.

`break` and `continue` run cleanup only up to their target loop or `switch`.
Cleanup registered outside that boundary remains active until a later normal
exit, `return`, or `Error` transfer reaches it.

`goto` follows the same cleanup ancestry rule. A jump within the same cleanup
region runs nothing. An outward jump runs every cleanup region it exits. A
jump into a protected region, or sideways into a sibling protected region,
is a compile-time error because that region's cleanup was never registered on
the source path.

## Cleanup and scopes

`Error` transfer does not release a `Scope` automatically. Use `auto` if
an `Error` could transfer control past the release. `auto` runs the deferred
release on that path too:

```x2c
static void render(String text, int width) {
  auto {
    char *line = xmalloc(width + 1);
    if (!text) {
      raise %(bad-arg (operation "render"));
    }
    line[0] = 0;
  }
}
```

The same rule applies to pushed scope slots, `File`s, and every other resource
with paired teardown. See [Scopes and Lifetime](memory.md) for ownership
details.

## Calling fallible APIs

Distinguish an API's return value from the `Error`s it raises:

- If an operation raises, either provide a matching `catch` or let the `Error`
  continue outward. A handled resumable failure returns the documented
  sentinel; a non-returning cause transfers and never returns to that call.
- If an operation reports expected absence or exhaustion, inspect that result;
  a `try` does not convert it into an `Error`.
- Keep these outcomes distinct when adding a fallback.

For example, raw `File` readers separate data from clean EOF in their result,
while a host read failure raises `<io-fail>` and transfers:

```x2c
Block line = Block.new(1);
auto input = File.open("/etc/hosts", "r");
try {
  if (input.readline_into(line) == <eof>)
    printf("empty file\n");
}
catch %(io-fail *):
  printf("read failed\n");
```

The generated API reference states each callable's result, `Error`, and
ownership rules.

## Process shutdown

Shutdown hooks run in reverse registration order. `Error` initializes before
`Logger` installs its hook, so later subsystems may still raise during
shutdown. `Logger` then reports any collected root errors once and closes its
handler. Finally, `Error` destroys its empty handler chain, stack, policy,
pools, and `Scope`. A `raise` after that point terminates without allocating.
The raw `Scope` leak report runs after all shutdown hooks.

## Where to go next

- [Protocols](protocols.md) lets several types share methods and operators.
