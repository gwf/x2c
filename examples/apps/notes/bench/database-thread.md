# Notes with a dedicated database thread

`threaded-notes.x` runs the same Notes API with one thread that opens, uses,
and closes the SQLite connection. HTTP handlers send database requests to a
bounded Channel and wait on a separate reply Channel for each request. The
ordinary `notes.x` application keeps its Mutex design.

This executable is a benchmark alternative. It uses native HTTP workers and shares the schema,
prepared SQL, native SQLite package, browser assets, validation, response
logging, and durable-write completion as the ordinary application. It does
not add an application database Mutex or serialize response JSON in the
database thread.

## Build and check

After building x2c and preparing the SQLite package, run from the repository
root:

```sh
make -C packages/sqlite build
./builds/0/x2c build -O2 -o /tmp/threaded-notes \
  --package-dir packages \
  examples/apps/notes/bench/threaded-notes.x \
  examples/apps/notes/bench/notes-database.x
python3 examples/apps/notes/tests/test_notes.py /tmp/threaded-notes
python3 examples/apps/notes/bench/test-threaded.py /tmp/threaded-notes
```

The first check exercises the shared API, CLI, concurrent creation,
persistence across restart, and incompatible-store behavior. The second uses
SQLite triggers to cause one statement failure and to keep writes outstanding
while SIGTERM stops the server. It verifies error replies, subsequent
recovery, and completion of accepted writes during shutdown. These checks are
separate from timed measurements.

For interactive use, start `/tmp/threaded-notes` from the repository root.
The default address is <http://127.0.0.1:8080/> and the database is `notes.db`.
The same `--host`, `--port`, `--workers`, `--store`, and `--public` options
select other values.

## Request lifetime

The HTTP handler creates a buffered reply Channel with capacity one. It
keeps the request record, arguments, and canonical Pool alive while it waits.

The database thread keeps its SQLite connection in its own Scope. For each
request it allocates a detached Scope for the reply and its rows. Strings
use the handler's Pool. If SQL raises an Error, `Error.snapshot_in` copies
its detail into those same owners. The database thread restores its Pool
before calling `Channel.send_owned`.

Receiving the reply attaches its Scope to the handler. The handler can then
read the rows or raise the saved Error. If the database thread cannot deliver
the reply, it closes the Channel and the handler reports a closed reply.
The same exchange opens the database and creates its schema before startup.

Normal shutdown closes the HTTP server and joins its handlers first. It then
closes the database request Channel, joins the database thread, and frees the
Channel. The private synchronous borrow therefore ends before its owners are
released; shutdown does not use `Thread.stop` on a waiting handler.

Per-request Channel construction, output Scopes, and queue handoffs add work.
Benchmark this executable against an equally optimized ordinary Notes build
and the same SQLite archives, fixtures, clients, logging, and workload before
drawing a throughput conclusion.
