# Channels

A `Channel` passes `Var` values between threads or tasks. `send` puts a value
in. `receive` or `foreach` takes values out until the channel is closed and
drained.

Use `send` to lend a value. You still own its storage and must keep it alive
until the receivers finish with it. Use `send_owned` to transfer a
container's storage to the receiver. In either case, coordinate access to
mutable data and account for aliases and nested values with independent
lifetimes.

## Try a transfer or wait on several channels

`try_send(value)` and `try_send_owned(value)` return one on acceptance and
zero if the send would block. A failed ownership transfer leaves the value
with the sender. Sending to a closed channel raises `<bad-state>`.

`try_receive(out)` returns `<data>` and writes the accepted value, including
null. It returns `<empty>` and leaves `out` untouched when the channel has
no data yet. After close and drain it returns `<closed>` and sets `out` to
`void`.

To wait on several channels, build an array of cases with
`Channel.recv_case`, `Channel.send_case`, or `Channel.send_owned_case`. Pass
the array to `Channel.select(cases, count, timeout_ms)`. A successful call
returns the index of the selected case. The starting index rotates when
several cases are ready.

For a receive, read the value and closed flag from the selected case.
Sending to a closed channel raises `<bad-state>`. Each owned payload may
appear in one owned case. Distinct owned alternatives may use the same
storage. The sender reserves a ready case before moving its payload.

Use zero milliseconds to poll, a positive duration for a monotonic timeout
or a negative value to wait indefinitely. A timeout returns -1. Both native
threads and cooperative tasks can select on the same channels.

## Send, close, and drain

`send` blocks until the channel accepts a message. `receive` blocks until a
message is available, or returns `void` after normal closure and draining.
Iteration receives until that exhaustion. Null and nil are ordinary data.

The sender explicitly closes a stream when no more messages will arrive. With
several senders, a coordinator closes after all senders finish. Closing is
idempotent, rejects new sends, wakes waiters, and preserves accepted messages
for draining. It does not acknowledge that consumers finished using a payload.

```x2c
int main(void) {
  Channel numbers = auto Channel.new(<i32>, 2);
  int total = 0;

  Thread.run([
    %!(void) => {
      for (int i = 1; i <= 4; ++i) numbers.send(i);
      numbers.close();
    },
    %!(void) using &total => {
      foreach (int value in numbers) total += value;
    }
  ]);

  printf("%d\n", total);
  return 0;
}
```

```text
10
```

## Choose capacity and message constraint

| Constructor | Behavior |
| --- | --- |
| `Channel.new()` | Any non-void `Var`, rendezvous. |
| `Channel.new(4)` | Any non-void `Var`, at most four buffered messages. |
| `Channel.new(<map>)` | Exact `Map` tag, rendezvous. |
| `Channel.new(<i32>, 4)` | Exact signed 32-bit integer tag, four buffered messages. |
| `Channel.new(<var>, <unbounded>)` | Any non-void `Var`, no configured buffer bound. |
| `Channel.new(<unbounded>)` | The same unrestricted unbounded channel. |

Rendezvous capacity is zero: send and receive commit together when matched.
Positive integer capacity bounds accepted queued messages. Unbounded channels
can fail allocation. Capacity does not bound storage retained by messages
or canonical pools.

A constraint is an exact `Var` tag, not a conversion request. For example,
`<i32>` accepts an int; a long has a different tag. `<var>` removes the
constraint. A correctly tagged null handle is accepted by its constraint.
`void` is always rejected because it denotes exhausted reception. Unknown tags
and invalid capacities raise `<bad-arg>`; mismatched messages raise
`<bad-types>`.

Buffered messages keep FIFO queue order. No fairness order is promised among
competing senders or receivers. Successful send means acceptance, not completed
processing.

## Borrow or hand off storage

Ordinary `send(value)` copies `Var` representation bits. The sender keeps
ownership, and the application keeps storage alive for every borrower. For
example, the application can send the same parent-owned `Map` to several
readers without transferring it and prevent writes until those readers
finish. Send acceptance is not evidence that any borrower has finished
using the object.

Use `send_owned` when a worker produces storage that must survive worker exit.
Built-in `Map`, `Array`, `Block`, `Bytes`, and `Buffer` values start with
records and buffers in their current allocation owner and no owned-content
scope. The send creates a transport `Scope` only for that handoff and moves
the record, buffers, and any owned contents into it:

<!-- ignore: illustrative worker fragment with caller-supplied Channel and Map -->
```x2c,ignore
auto Map p = word_count(filename);
results.send_owned(p);
p = NULL;
```

Values whose descriptor registers `export_context` (including all seven
packed `Array` families in `typed-array.x`, all four packed `Map` families in
`typed-map.x`, and custom `class` types that implement `export_context`) also
transfer automatically through a fresh transport `Scope`. On the shared process
pool, `ArrayString`, `MapStringString`, and `MapStringInt` move in O(1); from
an isolated `Context` or nested pool, private canonical strings are
recanonicalized into the process root pool during the send.

When upgrading from 0.16.3, check what your transport scope owns. If it
holds only storage that `send_owned` moves automatically, omit that scope
and send the value directly. An automatic transfer leaves any separate
scope you created open.

For built-in containers, `send_owned` does not follow references in keys
or elements. For example, if you send a `Map` returned by `Json.parse`,
the nested arrays and maps keep their original owners. If the worker
owns them, they can expire when the worker exits.

Keep each owner alive until the receiver finishes using its values, or
[adopt nested containers](storage-ownership.md#adopt-a-container) before
sending. Use `move_to` to move each nested container's complete storage.
Calling `scope()` alone does not move the record or buffers.
For a [worker returning one
result](contexts-and-threads.md#pass-shared-values-to-a-worker), use
`Thread.start_exported` to export the graph before worker cleanup.

The transport scope stays detached while queued. Do not move a payload
into `channel.scope()` yourself. Senders cannot share that destination.

If a send fails before preparation, ownership stays unchanged. If it fails
after preparation, the runtime returns the built-in container's record,
buffers, and owned contents to their original allocation owner. It restores
the original parent of each owned-content scope, even a separate or detached
one. This applies to `Map.scope`, `Block.lifetime`, and both block lifetimes
in `Buffer`. For exported values, the runtime restores the original owner
and destroys the empty transport `Scope` before raising the error.

Once the channel accepts the value, the sender must stop using it and leave
cleanup to the new owner. Never send the same subtree twice. Any other
aliases still exist.

If you declared the local with `auto`, clear it after acceptance (`p =
NULL;`) so block exit skips cleanup. Sending cannot cancel a cleanup you
already registered with initializer `auto` or `defer`.

Receipt moves built-in container storage and registered-exporter graphs into
the receiver's active `Scope` and destroys the empty transport `Scope` before
returning. The receiver may clean up the container directly or move its
complete storage to another owner. If the receiver fails, cleanup of its active
`Scope` reclaims the received storage.

Custom allocations and raw pointers without `export_context` still use a scope
that the caller prepares: a scope that nothing else uses, that is not active,
and that holds all of the value's storage:

<!-- ignore: illustrative fragment with raw Scope allocation and a Channel -->
```x2c,ignore
Scope transport = Scope.new();
int *payload = Scope.malloc_in(&transport, sizeof(int));
*payload = 17;
results.send_owned(payload);
```

Send a live, nonnull pointer to an allocation made by a `Scope` allocator.
The prepared scope must own that allocation. You must establish both the
pointer's origin and the ownership of the graph yourself. Canonical strings
and lists, ordinary scalars, borrowed buffers, and interior pointers do not
qualify.

You own the prepared scope until the channel accepts the value. A failed
send restores the original parent. If the scope started out detached, it
stays detached and you still own it. On acceptance the queue takes
ownership. On receipt the scope becomes a child of the receiver's active
`Scope`.

Moving a `Map` does not extend the lifetime of keys in a private pool.
Shared process-pool `String` values stay borrowable. See [Interned values
outlive workers](contexts-and-threads.md#interned-values-outlive-workers).

`channel.scope()` returns the `Channel`'s own storage scope, which owns its
native mutex and condition. A native thread that waits on a `Channel` blocks.
A [task](contexts-and-threads.md#run-channel-jobs-on-one-native-thread) that
waits is suspended so another task can run.

Finish every user and waiter before freeing a `Channel` or destroying its
owner. Cleanup explicitly destroys undelivered owned subtrees and frees native
queue nodes outside the queue mutex. It never destroys ordinary borrowed
payloads. Initializer `auto` closes and frees the `Channel`; it does not join
its users. `Thread.run` finishes every participant before surrounding `Channel`
cleanup on success or failure. Parent-scope destruction uses the same
native-resource finalizer.

## Failure and cooperative stopping

A `Channel` has no task-failure state. `Thread.run` observes a failed job,
stops all remaining jobs before joining them, and preserves the triggering
error. Blocked `Channel` operations wake on their own Thread's stop request and
unwind after releasing queue locks. They do not report successful exhaustion.

A send commits when the `Channel` accepts its value, and a receive commits
when it takes a value. A committed send or receive succeeds despite a later
stop. A pending stop before commitment prevents that operation and raises the
[Thread stop cause](contexts-and-threads.md#cooperative-stopping). A stopped
rendezvous participant cannot be matched by another operation.

Thread stopping does not close Channels or stop unrelated users. A stop does
not interrupt computation or arbitrary native I/O. Keep a cancelled client's
request bytes alive until the service finishes borrowing them. The owner can
outlive the whole batch if that is the simplest arrangement.

Batch jobs use the shared process canonical pool by default. Interned
`String` values there outlive the jobs and stay until process shutdown, as
[Interned values outlive
workers](contexts-and-threads.md#interned-values-outlive-workers) describes.
Explicit private pools keep their own lifetime obligations. Sending a value
does not intern or copy its contents.

## Where to go next

- [Errors and Cleanup](exceptions.md) covers raised causes and cleanup.
