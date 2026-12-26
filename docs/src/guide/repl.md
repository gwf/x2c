# Library Playground

Start `x2c repl` to try a C or x2c library one call at a time. You can load
a file, list its functions, create an object, and use that same object in
later calls. In a source checkout, run `make commands` first and use `./x2c`
in place of `x2c`.

The playground compiles each executable submission with the usual x2c
compiler. Your code and the library run in one native worker process.
Pointers, structs, aliases, and C callbacks work as they would in a compiled
program. If the worker exits or crashes, the terminal stays open.

```sh
x2c repl
x2c repl --help
x2c repl points.c
x2c repl -I include build/libpoints.a include/points.h
x2c repl --manifest-path x2c.toml --target core
```

For a C library, you need only a header and the matching native library. You
can skip package generation and `meta` annotations. Use the same options as
`x2c build` for includes, defines, compiler and linker settings, package
directories, and explicit manifests. Prepare optional packages first. The
playground does not install missing dependencies.

## Create, call, and inspect

For example, save this C source as `points.c`:

```c
#include <stdlib.h>

typedef struct Point { int x; int y; } Point;

Point *point_new(int x, int y) {
  Point *p = malloc(sizeof(*p));
  if (!p) return NULL;
  p->x = x;
  p->y = y;
  return p;
}
void point_move(Point *p, int dx) { p->x += dx; }
void point_free(Point *p) { free(p); }
```

Start the playground, then enter these submissions:

```text
:load "points.c"
:symbols point
:info point_move
:source point_move
Point *p = point_new(1, 2);
point_move(p, 5);
:inspect *p
p->x;
point_free(p);
p = NULL;
```

`p` designates the same allocation on each line. Inspection shows a `Point`
with `x` equal to `6` and `y` equal to `2`. A function can also return a
struct by value, accept the address of a prompt variable, fill an
out-parameter, or call a named prompt function through a C function pointer.

When you load a C source file, you can also use its file-scope `static`
functions and objects at the prompt. They retain their native linkage and
storage. Calls from the prompt and the program share the same objects,
including static variables inside functions.

Static declarations in dependency headers stay private. If you load only a
header or binary library, you see its usual public interface.

Two loaded source files can have conflicting file-static names. If they do,
the load fails, the terminal shows both paths, and your current session
stays intact. Load those files in separate sessions.

For a complete program, run the N-body demo from the checkout root:

```sh
x2c repl < commands/repl/examples/nbody.repl
```

The input script loads the unchanged C benchmark, discovers its functions,
shows a function definition, and inspects the `bodies` array before and after
calls. The walkthrough in `commands/repl/examples/README.md` also shows how to
enter each command interactively.

A C library often exposes an opaque handle. Inspect the pointer's declared
type and use `:members` to find related operations. Use the library's query
functions to examine its state; an incomplete type does not reveal private
fields.

The final expression in a submission displays its result. Declarations and
statements report `defined NAME` or `ok`. Semicolons are required. Incomplete
input continues at `... ` until it forms a complete submission. Submit one
persistent declaration or function definition at a time. Executable input
can contain several statements.

## Try an installed C library

If your host provides SQLite headers and its native library, create a small
header that selects the API and start a session:

```sh
printf '#include <sqlite3.h>\n' > sqlite-api.h
x2c repl -l sqlite3 sqlite-api.h
```

The SQLite declarations come from the included header. Use `--all` to browse
those dependency declarations, then call the ordinary C API:

```text
:symbols --all sqlite3_open
:info sqlite3_prepare_v2
sqlite3 *db = NULL;
sqlite3_open(":memory:", &db);
sqlite3_stmt *query = NULL;
sqlite3_prepare_v2(db, "SELECT 6*7", -1, &query, NULL);
sqlite3_step(query) == SQLITE_ROW;
:inspect sqlite3_column_int(query, 0)
sqlite3_finalize(query);
sqlite3_close(db);
```

The inspected column is `int 42`. The database and statement are ordinary
opaque C handles. They stay alive until the library's explicit release calls.

## Discover the API

| Command | Result |
| --- | --- |
| `:help [COMMAND]` | Show commands or one command's arguments. |
| `:symbols [PREFIX]` | List prompt and selected library declarations with signatures and origins. |
| `:symbols --all [PREFIX]` | Include visible runtime and dependency names. |
| `:symbols --kind KIND --file "PATH" [PREFIX]` | Filter by kind, source file, or both. |
| `:info NAME_OR_EXPRESSION` | Show a declaration or an expression's type without evaluating it. |
| `:members TYPE_OR_EXPRESSION` | Show fields, methods, and related C functions. |
| `:source NAME` | Show the captured source definition or available header declaration. |
| `:files` | Show loaded roots and native build settings. |

For example, `:info point_move` includes parameter names and their types.
`:members Point` lists its fields and related C functions. Use the ordinary
C spelling `point_move(...)` to call that function.

Use `Type.method` to inspect an x2c method. Press Tab for completions that
fit the current position, such as fields and methods of a typed receiver.
Press Tab again to see the choices in groups. Tab also completes arguments
to colon commands, including file paths.

`:source` shows the code the compiler used for the running program. After
you edit a file, reload it successfully to see your changes. If only a
native library's header is available, you see the declaration and a notice
that the definition is unavailable. The playground does not decompile
binaries.

## Inspect objects

```text
:inspect *p
:inspect --depth 5 --limit 200 *p
:info p->x
```

`:inspect` evaluates its expression once. The default view displays at most
100 entries and descends three levels. Truncation is marked. Select a field
or element directly, or increase the explicit limits to see more.

Structs display named fields, arrays display their extents and indexed
contents, and ordinary x2c value types keep their readable representations.
Prompt objects, loaded globals, and returned records use the same display
policy.

Pointers display their type, nullness, and address. Inspection never follows
a raw pointer automatically. Write `:inspect *p` or `:inspect p[2]` when you
want that native read. A raw `char *` is a pointer too; use an explicit
`String.new(p)` or a library length/query operation to inspect text.

Unions display their type and member choices. Select a member explicitly to
read it; the playground does not guess which member is active. Automatic
traversal skips volatile fields and labels them. Explicit expressions preserve
ordinary volatile semantics. Bitfields use native field access.

`:info`, `:members`, and `:source` do not run the inspected expression.
`:inspect` can have the expression's ordinary effects. A bad native pointer
read can terminate the worker, just as a bad library call can.

## Load and repeat

| Command | Result |
| --- | --- |
| `:load "PATH" ...` | Add source/header roots and build a candidate program. |
| `:reload` | Rebuild the current roots from current source files. |
| `:reset` | Start fresh from the last successful program and its declaration snapshot. |
| `:save "PATH"` | Save successful source submissions, load/reset boundaries, and launch settings. |
| `:replay "PATH"` | Start fresh and explicitly rerun a saved transcript, stopping at the first failure. |
| `:quit` | Run session cleanup and leave the playground. |

Every successful load or reload clears **all prompt and library state**,
even if you add just one file or reload a file you haven't changed. The
terminal reports the reset.

If the new program fails to build, link, or initialize, you keep your
current session. Press Ctrl-C while the playground prepares the new program
to cancel the load and keep working.

`:reset` uses the exact retained program and declarations. Editing a source
or header does not change that snapshot. An explicitly linked shared library
that changed on disk requires `:reload` before a new worker can use it.

Prompt variables can be assigned new values. Duplicate prompt definitions
are rejected. To change a function or type, reset or reload and rerun the
needed submissions. No native object, saved callback, or apparent address
survives a session replacement.

A saved `.repl` file contains source instructions and the original base
directory for paths. It contains no saved heap objects. You decide when to
replay it. The terminal never replays calls automatically after a load,
crash, or interruption.

Replay uses the current source dependencies and repeats the instructions'
side effects. A failed submission may already have changed an object or
written a file. A script of successful submissions alone cannot reproduce
those changes.

## Lifetimes and cleanup

The top-level prompt is one session scope. Persistent variables and direct
top-level `defer` registrations live until orderly quit, reset, or successful
replacement. Cleanup runs in reverse registration order. Function calls and
explicit blocks keep their ordinary automatic lifetimes.

Managed declarations and managed initializers differ as they do in a program:

- `auto T x = ...` cleans `x`'s current value at scope exit.
- `T x = auto acquire()` saves and cleans the acquired value despite a later
  reassignment of `x`.
- `defer release(x)` reads `x` when cleanup runs.

Raw C pointers do not acquire a destructor from their names or types. Release
library allocations with the library's documented operation. Escaping a
pointer to an expired automatic object is an ordinary C lifetime error.
A forced stop or native crash cannot guarantee cleanup or undo external
effects.

## Editing and failures

Arrow keys, Home, End, Backspace, Delete, and history recall work at an
interactive prompt. Bracketed paste and recalled multiline source remain one
editable entry. History keeps the latest 100 nonempty entries and suppresses
adjacent duplicates. Interactive history persists under
`$XDG_STATE_HOME/x2c/repl-history`, or
`$HOME/.local/state/x2c/repl-history` when that variable is unset.

Ctrl-C while editing clears the current edit and pending incomplete source.
Ctrl-D exits from an empty edit. `:cancel` discards incomplete input.

During native execution, Ctrl-C terminates the worker and its active job
process group. The terminal announces lost state and starts a fresh worker
from the last successful program. Native exit, assertion failure, and crashes
follow the same recovery rule. There is no short default timeout for ordinary
library calls. A hanging cleanup can also be stopped explicitly.

Native standard output and standard error keep their usual streams.
Interactive native standard input uses the terminal while a call runs. With
piped or line-oriented playground input (for example `TERM=dumb`), native
standard input gets EOF; it cannot consume later source submissions.

Syntax, type, and link errors publish no new definitions. A failed
initializer publishes none of its declaration's new names. Mutations already
made to older objects and external effects remain. An ordinary caught x2c
Error can return control to the running worker.

With piped input, any command or submission error makes the final exit status
1, while later input continues. Interactive recovered errors do not change a
normal exit status. Incomplete input at EOF exits with status 1.

## Execution details

`:ast NAME` shows a prompt function's typed AST. `:lowered NAME` explains
that submissions execute natively. `--dump` prints typed submission syntax
and the retained directory containing native headers, source, and module;
`--stats` and `--verbose-stats` print worker allocation statistics at exit.
`:stats [verbose]` reports those statistics during a session.

The worker needs the matching x2c compiler, runtime, and configured host C
toolchain. It compiles new executable submissions to native code and reuses
cached artifacts for identical code. Earlier submissions and their
initializers are not rerun to compile the next expression. Native modules may
stay loaded until the worker exits. Resetting the session lets it reclaim
those modules.

Put includes, package imports, and your own macro, meta function, and
protocol definitions in the source files or headers you load. You cannot add
these definitions incrementally or change the configuration with a directive
at the prompt. The compiler and the host C dialect determine which native
libraries and calling conventions you can use.

## Where to go next

- [Indentation Syntax](indentation.md) writes x2c blocks by indentation.
