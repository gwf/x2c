# Notes lookup load

After preparing SQLite and building x2c, run from the repository root:

```sh
python3 examples/apps/notes/bench/run.py
```

The runner builds Notes, starts a fresh database, creates one note through
POST, and drives GET /api/notes/1 over persistent loopback connections.
Each request performs a prepared SQLite lookup and encodes the returned
note as JSON. Notes logs every request and flushes its stderr sink every 64
records, on error, and at shutdown. The default is 64 clients,
10 seconds per sample, and five samples. The HTTP worker count matches the
client count because each persistent connection occupies a worker.

`load.x` records each complete request's latency using a monotonic clock.
Requests/s uses actual elapsed time, including connection startup and worker
completion. The report gives median throughput and median per-sample p50/p99
microseconds. It does not pool percentiles from different samples.

Results are written to results/current.json and results/current.md, including
raw samples, source hashes, date, host, and SQLite version. Build products and
server logs remain in the named temporary directory for diagnosis. There is
no performance threshold or gate.

For a smoke run:

```sh
python3 examples/apps/notes/bench/run.py \
  --connections 2 --seconds 1 --runs 1 --output /tmp/notes-load
```

## Comparing another implementation

A Go or JavaScript version must implement the same API and perform the same
database work before a throughput comparison is meaningful. Use the same
native SQLite version and build options, schema, SQL, dataset, journal and
synchronous settings, connection count, logging, and request workload.
Notes uses one connection protected by a mutex and SQLite's default durable
journal settings. Set the other implementation's connection count explicitly.
A different SQLite engine or different durability settings changes the work
being compared.

This lookup workload measures a complete read route. Add separately reported
create/update/delete workloads when comparing durable writes. A fixed JSON
response does not perform the same operation. No cross-language performance
claim is made by this load tool.

## x2c versus Go

The [Go server](go/README.md) implements the same Notes operations with
`net/http`, `database/sql`, and the same native SQLite library. Build it as
that README describes, then run from the repository root:

```sh
python3 examples/apps/notes/bench/compare.py --go-binary /tmp/notes-go \
  --go-tool go --output examples/apps/notes/bench/results/go
```

The comparison builds the x2c application, SQLite adapter, and common load
client with `-O2`. Go uses its ordinary optimized build, with Cgo's default
`-O2 -g` preserved. The pinned native SQLite library is already built with
`-O2`. The comparison does not change the application architecture or its
ordinary build defaults.

Both executables first pass the same external Notes tests. Preflight compares
normalized lookup, list, stats, and update results from copies of one fixture.
Recorded runs use 1,000 notes, one database connection, DELETE journaling,
FULL synchronization, and access logging in both servers. SQL statements are
prepared per operation. There is no response or statement cache. The logging
formatters differ. Notes batches stderr writes and the Go server writes each
record directly. Both costs remain in the comparison.

The default matrix is lookup and update at one and 64 persistent clients.
Each server sample starts from an identical database copy, warms up for one
second, and runs for five seconds. Five pairs alternate execution order; the
first server is counterbalanced across cases. The update client uses a unique
fixed-width title on every request, so updates change database contents.
Request formatting is outside the round-trip timer but inside the throughput
interval. Geometric sample recording occurs between requests.

JSON records every sample, source/binary/native-library hashes, toolchain
versions, order, and host load. CPU and peak RSS cover the server's full
lifetime, including startup, warmup, and shutdown. Client CPU covers its full
process lifetime, including sorting samples; it is a saturation diagnostic,
not timed-request CPU. Latency values are closed-loop round trips measured by
the common client on the same host.

These are matched ASCII lookup/update workloads. The ordinary Go and x2c
libraries differ for Unicode regular expressions, escaped NUL, duplicate query
parameters, and path redirects, as documented with the Go implementation.
A shared-host application comparison does not isolate intrinsic language speed.

The `results/` directory is ignored, so reports stay local. No benchmark is
added to a gate.

The [2026-10-28 report](https://github.com/gwf/x2c/blob/9d196566fe704b9fbcc99c5d16db9d8cac2681cb/examples/apps/notes/bench/reports/2026-10-28/interpretation.md)
contains the measured comparison and its limits. Go led all five 64-client
lookup pairs; x2c led all five single-client lookup pairs and used lower peak
RSS in every pair. Durable-write results were too variable to rank. That
report's directory retains the full matrix, paired ratios, build/configuration
verification, and raw samples; no slow samples were removed.

## Database thread comparison

[threaded-notes.x](threaded-notes.x) is a comparison server. One
thread opens, uses, and closes SQLite. HTTP workers send a request on one
shared channel and wait on the reply channel carried by that request. The
HTTP workers construct note Maps and encode responses after receiving the
copied rows. The ordinary [Notes server](../notes.x) remains the mutex baseline.
Both x2c servers batch 64 access-log records per write.

Build both against the same optimized runtime and SQLite adapter:

```sh
prefix="$(python3 packages/tools/deps.py path packages/sqlite/dependency.json prefix)"
make -C packages/sqlite build \
  "PACKAGE_C_FLAGS=-O2 --c-include-dir src --c-include-dir $prefix/include"
builds/0/x2c build -O2 --package-dir packages \
  --c-include-dir packages/sqlite/src --c-include-dir "$prefix/include" \
  -o /tmp/notes examples/apps/notes/notes.x
builds/0/x2c build -O2 --package-dir packages \
  --c-include-dir packages/sqlite/src --c-include-dir "$prefix/include" \
  -o /tmp/threaded-notes examples/apps/notes/bench/threaded-notes.x \
  examples/apps/notes/bench/notes-database.x
builds/0/x2c build -O2 -o /tmp/notes-load examples/apps/notes/bench/load.x
```

Build Go as described above, then compare the three servers:

```sh
python3 examples/apps/notes/bench/compare-architectures.py \
  --mutex /tmp/notes --database-thread /tmp/threaded-notes \
  --go /tmp/notes-go --load /tmp/notes-load \
  --output /tmp/notes-architecture-results
```

The runner checks all three APIs and normalized fixture responses before
measuring lookup throughput. It unsets `X2C_SCOPE_ACCOUNTING` for the run so
both x2c servers use the default disabled mode. Defaults are 1,000 rows,
64 clients, one-second warmup, five-second samples, and five rounds with
varying order. `--fixture` can reuse a prepared database; `--rows` must match
its note count. Every server receives an independent database copy. The JSON
report retains every sample, order, latency, lifetime CPU/RSS, host load,
binary/source hashes, and the temporary directory containing logs.

The [2026-10-28 architecture comparison](https://github.com/gwf/x2c/blob/9d196566fe704b9fbcc99c5d16db9d8cac2681cb/examples/apps/notes/bench/reports/2026-10-28-architectures/interpretation.md)
records the default-off accounting results. The database-thread variant has
lower throughput and lower p99 latency than the mutex variant in all five
rounds; the report includes CPU, memory, raw samples, and limitations.

## In-process Thread.run / Task.run comparison

This optional probe runs real Notes lookup SQL, SQLite row conversion, tag parsing, and JSON encoding. One native
database thread receives requests through Channels. The same client functions
run through either `Thread.run` or `Task.run` in one optimized binary.
HTTP parsing, sockets, and response writes are outside this workload.

```sh
builds/0/x2c build -O2 --package-dir packages \
  --c-include-dir packages/sqlite/src --c-include-dir "$prefix/include" \
  --build-dir /tmp/notes-inprocess-build -o /tmp/notes-inprocess \
  -L"$prefix/lib" \
  examples/apps/notes/bench/inprocess-notes.x \
  examples/apps/notes/bench/notes-database.x
python3 examples/apps/notes/bench/compare-inprocess.py \
  --binary /tmp/notes-inprocess --sqlite-prefix "$prefix" \
  --output /tmp/notes-inprocess-results.json
```

Prepare the SQLite adapter as above first. The runner creates a fixed
1,000-note fixture through the shared database worker. Each sample receives
an independent copy. Defaults are 1, 8, and 64 clients, one-second warmup,
five-second measurements, and five rounds with alternating mode order.
The runner unsets Scope accounting and stack-size overrides. Both modes use
info-level access logging to separate regular stderr files. The JSON report
retains every sample, source and binary hashes, host load, and log locations.

Each client reuses one batch-owned request record and buffered reply Channel.
The database worker transfers the reply Scope to the client with `send_owned`.
Each client releases its request Pool after using the reply. The batch retains
pending request Pools until the database thread drains the queue and joins.
Both modes check every encoded response against the initial lookup. Failure
preflight checks a database error while other clients can have pending work.

CPU/request measures process CPU during the timed batch, including both
client and database threads. Throughput includes batch launch, join, and
request cleanup. Per-request latency includes Scope/Pool creation, queue
wait, SQLite, conversion, JSON, logging, and cleanup. Latency recording itself
is outside the per-request clock but inside batch CPU and wall time.
Reported percentiles are medians of sample percentiles. Peak RSS is the
process lifetime high-water mark, including warmup and latency storage.
Task usable stack reservation is configured capacity, not resident memory;
guard pages are additional. This probe does not measure native thread stack
reservation and does not establish end-to-end HTTP performance.

The [2026-10-31 in-process report](https://github.com/gwf/x2c/blob/9d196566fe704b9fbcc99c5d16db9d8cac2681cb/examples/apps/notes/bench/reports/2026-10-31-inprocess/interpretation.md)
records the local comparison and its correctness and memory limitations.
