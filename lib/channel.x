/*  channel.x -- Var transport and explicit storage handoff

    Copyright (c) 2026 Gary William Flake.

    Each queue has its own mutex. To publish a stop request while a Channel
    operation is registered, the stop operation takes that mutex. This orders
    the stop request with message commitment. Allocation,
    `Error` dispatch, and payload destruction happen outside the lock.
*/

#pragma once

#include "common.x"
#include "buffer.x"
#include "cleanup.x"
#include "context.x"
#include "dispatch.x"
#include "pool/pool.x"
#include "thread.x"
#include "iter.x"
#include "protocols.x"
#include "rewrite.x"

#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/** A synchronized stream of non-void Var values with explicit payload
    lifetimes. Ordinary sends copy the bits and leave ownership unchanged. A
    `send_owned` call transfers a detached storage subtree that the sender owns
    exclusively. Closing the Channel stops further sends. Receivers can still
    drain accepted messages. Wait for all users and waiters to finish before
    destroying the Channel's storage scope.
*/
typedef struct Channel *Channel;

/** One send or receive alternative. A winning receive stores its value
    and sets closed when the queue has drained. */
typedef struct ChannelCase {
  Symbol op;
  Channel channel;
  Var value;
  int closed;
} ChannelCase;

static typedef struct SelectState {
  X2CChannelMonitor monitor;
  int winner, notified;
} SelectState;

static typedef struct ChannelMessage {
  Var value;
  struct ChannelMessage *next;
  int owned;
} *ChannelMessage;

/* Queue mutex owns membership, commitment, stop publication, and sleep.
   A parked task has its own stop token; the native owner serves only the
   currently running operation and is unregistered across suspension. */
static typedef struct ChannelWait {
  Var value;
  Thread owner;
  void *task;
  struct ChannelWait *previous, *next;
  int committed, owned, linked, index, reserved, owned_offer;
  SelectState *select;
  struct ChannelWait *observer_next;
} *ChannelWait;

static typedef struct ChannelWaits {
  ChannelWait first, last;
} ChannelWaits;

static typedef struct ContainerParents {
  Scope first, first_parent, second, second_parent;
} ContainerParents;

static typedef struct OwnedTransfer {
  Scope payload, previous;
  ContainerParents parents;
  Var value;
  int container, exporter, moved;
} OwnedTransfer;

static typedef struct SelectCase {
  struct ChannelWait wait;
  ChannelMessage message;
  ChannelWait peer;
} SelectCase;

static threaded unsigned select_offset;

static struct Channel {
  Scope lifetime;
  Symbol type;
  size_t capacity, count, reserved;
  ChannelMessage first, last;
  ChannelWaits senders, receivers;
  ChannelWait observers;
  X2CChannelMonitor monitor;
  int initialized, closed;
};

macro Expression $channel.new.empty() => Channel.new();
macro Expression $channel.new.one(Expr $value) => Channel.new($value);

$cleanup.by(Channel, free);
$region.effect(Channel.cleanup, %(free));

protocol Var(Channel);

protocol Iter(Channel);

// native resources and construction

/** Creates a Channel constrained to an exact Var tag, with capacity zero
    for rendezvous, a nonnegative integer for bounded buffering, or
    `<unbounded>`. The `<var>` tag permits every non-void Var without
    conversion. Short forms are new(), new(capacity), and new(tag); omitted
    capacity means rendezvous. Queuing does not intern or export message
    contents.
    Raises: `<bad-arg>` for an unknown tag or invalid capacity, `<alloc-fail>`
    for storage, or `<io-fail>` for native mutex or condition initialization.
*/
Channel Channel.new(Var type, Var capacity) {
  if (capacity is void) {
    if (type == <unbounded> || type is not <symbol>) {
      capacity = type;
      type = <var>;
    }
    else capacity = 0;
  }
  if (type is not <symbol> ||
      (type != <var> && !Var.known_tag(type)))
    raise %(bad-arg (operation "Channel.new") (reason "unknown element tag"));
  size_t limit = _capacity(capacity);
  Scope lifetime = Scope.child();
  int ready = 0;
  defer if (!ready) lifetime.destroy();
  Channel channel = Scope.malloc_finalized_in(
    &lifetime, sizeof(struct Channel), _drop);
  memset(channel, 0, sizeof(struct Channel));
  channel.lifetime = lifetime;
  channel.type = type;
  channel.capacity = limit;
  int error = pthread_mutex_init(&channel.monitor.mutex, NULL);
  if (error) x2c_io_fail("pthread_mutex_init", error);
  channel.initialized = 1;
  error = pthread_cond_init(&channel.monitor.condition, NULL);
  if (error) x2c_io_fail("pthread_cond_init", error);
  channel.initialized = 2;
  ready = 1;
  return channel;
}

/** Returns the Channel's own storage scope. Owned queued payloads stay
    detached; ordinary messages remain borrowed. This scope is not a shared
    adoption destination for concurrent senders.
    Raises: `<bad-arg>` for NULL.
*/
Scope Channel.scope(Channel channel) {
  if (!channel) raise %(bad-arg (operation "Channel.scope"));
  return channel.lifetime;
}

// communication

/** Sends the bits of a non-void value without transferring ownership of any
    storage it references. The call waits for queue space or a rendezvous
    match. The Channel commits the send under synchronization when it accepts
    the value. A later stop cannot retract the send.
    Raises: `<bad-arg>` for NULL, `<void-op>` for void, `<bad-types>` for a tag
    mismatch, `<bad-state>` for closure or cooperative stop, or `<alloc-fail>`
    for native buffered queue storage. Failure dispatch holds no queue lock.
*/
void Channel.send(Channel c, Var value) => _send(c, value, 0);

/** Hands off an exclusively owned payload. Built-in `Map`, `Array`, `Block`,
    `Bytes`, and `Buffer` records, buffers, and existing owned contents move
    into a transport `Scope` created for this send. Values whose descriptor
    registers `export_context` (including typed arrays, typed maps, and custom
    classes) export into a fresh transport `Scope` and recanonicalize private
    pool values into the process root. Other custom roots require a preexisting
    exclusive inactive subtree containing their full physical storage. The
    detached scope is recovered through the root's allocation header while
    queued. Failed sends restore original ownership before raising. Acceptance
    transfers access and cleanup responsibility. This cannot disarm initializer
    `auto` or `defer`; clear managed locals after acceptance. A subtree must
    not be handed off twice. Canonical Strings/Lists and independent referenced
    objects are not implicitly adopted for built-in container moves.
    Raises: the send causes, export causes for registered exporters, or
    `<bad-arg>` for a null/nonpointer payload.
*/
void Channel.send_owned(Channel c, Var value) => _send(c, value, 1);

/** Closes the `Channel` and destroys its storage scope. Every user and
    waiter must already have finished. Cleanup destroys undelivered owned
    payload subtrees outside the queue mutex and leaves borrowed payload
    storage alone. NULL does nothing. Destroying the owner runs the same
    finalizer to release native queue nodes and resources.
*/
void Channel.free(Channel channel) {
  if (channel) { channel.closed = 1; channel.lifetime.destroy(); }
}

/** Ends sends and wakes waiters; accepted messages remain available to drain.
    Repeated close is harmless, and NULL does nothing. Closing does not stop
    Thread users, free payloads, or acknowledge completion of a borrow.
*/
void Channel.close(Channel channel) {
  if (!channel) return;
  _lock(&channel.monitor.mutex);
  channel.closed = 1;
  _notify(channel);
  _unlock(&channel.monitor.mutex);
}

// boxing and iteration

/** Boxes the borrowed Channel handle without changing its lifetime. */
Var Channel.var(Channel channel) => Var.new(<channel>, channel);

/** Reads a Channel handle with its exact tag. Ownership is unchanged.
    Raises: `<bad-types>` for another tag.
*/
Channel Var.channel(Var value) {
  if (value is not <channel>) raise %(bad-types (operation "Var.channel"));
  return value.pointer();
}

/** Initializes a borrowed iterator that waits for each message. Iteration ends
    when the Channel closes and all accepted messages have been read. A
    cooperative stop raises an error. The Channel must outlive traversal.
*/
Iter Channel.iter(Channel c, Iter dest) => dest.init(c, _next, void);

/** Receives one accepted Var. Ordinary payloads stay borrowed. Owned built-in
    container storage and values with a registered `export_context` move into
    the receiver's private active `Scope`, releasing the empty transport
    `Scope`. Prepared custom subtrees join that private owner. Receiver failure
    cleanup reclaims received storage normally. Returns `void` only after close
    and draining; null remains ordinary data. A committed delivery succeeds
    despite a later stop request.
    Raises: `<bad-arg>` for NULL, `<alloc-fail>` preparing receiver storage,
    export causes for registered exporters, or `<bad-state>` for cooperative
    stop.
*/
Var Channel.receive(Channel channel) {
  if (!channel) raise %(bad-arg (operation "Channel.receive"));
  Scope *destination = Scope.top();
  if (!*destination) *destination = Scope.new();
  Var value = void;
  ChannelMessage message = NULL;
  int owned = 0;
  int status = channel.capacity ? _buffer_receive(channel, message)
                                : _rendezvous(channel, 0, value, owned);
  if (message) { value = message.value; owned = message.owned; }
  if (message) free(message);
  if (status < 0) x2c_thread_cancel();
  return owned ? _adopt(value, destination) : value;
}

static Var _adopt(Var value, Scope *destination) {
  Scope transport = Scope.owner(_owned_allocation(value));
  if (_container(value)) {
    _move_container(value, destination);
    transport.destroy();
  }
  else if (Var.has_export_context(value)) {
    defer transport.destroy();
    value = Context.export_into(
      transport, NULL, destination, Pool.current(), value);
  }
  else transport.transfer(*destination);
  return value;
}

/** Constructs a receive alternative for Channel.select. */
ChannelCase Channel.recv_case(Channel c) =>
  (ChannelCase) { .op = <receive>, .channel = c, .value = void };

/** Constructs a borrowed send alternative for Channel.select. */
ChannelCase Channel.send_case(Channel c, Var value) =>
  (ChannelCase) { .op = <send>, .channel = c, .value = value };

/** Constructs an ownership-transfer alternative for Channel.select. */
ChannelCase Channel.send_owned_case(Channel c, Var value) =>
  (ChannelCase) { .op = <send-owned>, .channel = c, .value = value };

/** Attempts a send immediately. Returns zero when the queue would block. */
int Channel.try_send(Channel c, Var value) {
  ChannelCase arm = Channel.send_case(c, value);
  return _select(&arm, 1, 0, "Channel.try_send") == 0;
}

/** Tries to send an owned payload without waiting. A zero result preserves the
    sender's ownership.
*/
int Channel.try_send_owned(Channel c, Var value) {
  ChannelCase arm = Channel.send_owned_case(c, value);
  return _select(&arm, 1, 0, "Channel.try_send_owned") == 0;
}

/** Tries to receive a message without waiting. On `<data>`, `out` holds the
    received value. An empty open queue returns `<empty>` and leaves `out`
    unchanged. A closed and drained queue returns `<closed>` and sets `out` to
    `void`.
*/
Symbol Channel.try_receive(Channel c, Var &out) {
  ChannelCase arm = Channel.recv_case(c);
  if (_select(&arm, 1, 0, "Channel.try_receive") < 0) return <empty>;
  out = arm.value;
  return arm.closed ? <closed> : <data>;
}

/** Commits one ready case and returns its index. Zero timeout polls,
    a positive timeout waits that many milliseconds on the monotonic clock,
    and a negative timeout waits indefinitely. Timeout returns -1. */
int Channel.select(ChannelCase *cases, int count, long long timeout_ms) =>
  _select(cases, count, timeout_ms, "Channel.select");

$region.effect(Channel.new, %(alloc));
$region.effect(Channel.free, %(free));
$region.effect(Channel.close, %(summary 0 ()));
$region.effect(Channel.var, %(wrap));
$region.effect(Var.channel, %(wrap));
$region.effect(Channel.iter, %(summary 0 ((0 (param 1)) (1 return))));
$region.effect(Channel.scope, %(summary 0 ((0 return))));
$region.effect(Channel.send, %(summary 0 ((1 (param 0)))));
$region.effect(Channel.try_send, %(summary 0 ((1 (param 0)))));
$region.effect(Channel.receive, %(summary 3 (((element 0) return))));
$region.effect(Channel.try_receive, %(summary 0 (((element 0) (raw 1)))));

static int _select(
  ChannelCase *cases, int count, long long timeout_ms, String operation) {
  if (!cases || count <= 0) raise %(bad-arg (operation "Channel.select"));
  struct SelectCase single = {0};
  SelectCase *arms = count == 1 ? &single : calloc(count, sizeof(SelectCase));
  if (!arms) raise %(alloc-fail (operation "Channel.select"));
  defer if (count != 1) free(arms);
  Channel one = NULL;
  Channel *locks = count == 1 ? &one : calloc(count, sizeof(Channel));
  if (!locks) raise %(alloc-fail (operation "Channel.select"));
  defer if (count != 1) free(locks);
  int distinct = _select_validate(cases, count, locks, operation);
  int winner = -1;
  defer for (int i = 0; i < count; i++) free(arms[i].message);
  Scope *destination = Scope.top();
  for (int i = 0; i < count; i++) {
    ChannelCase *arm = &cases[i];
    ChannelWait wait = &arms[i].wait;
    wait.value = arm.value;
    if (arm.op == <receive>) {
      if (!*destination) *destination = Scope.new();
      continue;
    }
    wait.owned = arm.op == <send-owned>;
    if (arm.channel.capacity)
      arms[i].message = _message(wait.value, wait.owned);
  }
  winner = _select_wait(cases, arms, count, locks, distinct, timeout_ms);
  if (winner >= 0 && cases[winner].closed && cases[winner].op != <receive>) {
    winner = -1;
    raise %(bad-state (operation $operation) (closed 1));
  }
  if (winner >= 0 && cases[winner].op == <receive>) {
    ChannelWait w = &arms[winner].wait;
    cases[winner].value = w.owned ? _adopt(w.value, destination) : w.value;
  }
  return winner;
}

static int _select_validate(
  ChannelCase *cases, int count, Channel *locks, String operation) {
  int distinct = 0;
  for (int i = 0; i < count; i++) {
    ChannelCase *arm = &cases[i];
    if (!arm.channel) raise %(bad-arg (operation $operation));
    if (arm.op == <send> || arm.op == <send-owned>)
      _validate_send(
        arm.channel, arm.value, arm.op == <send-owned>, operation);
    else if (arm.op != <receive>) raise %(bad-arg (operation "Channel.select"));
    if (arm.op == <send-owned>) {
      for (int j = 0; j < i; j++)
        if (cases[j].op == <send-owned> &&
            _owned_allocation(cases[j].value) == _owned_allocation(arm.value))
          raise %(bad-arg (operation $operation)
                          (reason "duplicate owned payload"));
    }
    int pos = 0;
    uintptr_t address = (uintptr_t) arm.channel;
    while (pos < distinct && (uintptr_t) locks[pos] < address) pos++;
    if (pos == distinct || locks[pos] != arm.channel) {
      memmove(
        &locks[pos + 1], &locks[pos], (distinct - pos) * sizeof(Channel));
      locks[pos] = arm.channel;
      distinct++;
    }
  }
  return distinct;
}

/* Prepare outside every queue lock. As in _select_attempt, zero means
   closed, one accepted and two unavailable (the reserved receiver stopped). */
static int _publish_reserved(ChannelCase *arm, SelectCase *storage) {
  Channel c = arm.channel;
  OwnedTransfer transfer = {0};
  int status = 0;
  defer if (status != 1) {
    _undo_transfer(&transfer);
    _lock(&c.monitor.mutex);
    if (c.capacity) c.reserved--;
    else {
      ChannelWait peer = storage.peer;
      peer.reserved = 0;
      if (status != 2) _append_wait(c.receivers, peer);
      if (peer.select)
        __atomic_store_n(&peer.select.winner, -1, __ATOMIC_RELEASE);
    }
    _notify(c);
    _unlock(&c.monitor.mutex);
  }
  _prepare_transfer(&transfer, arm.value);
  Thread owner = NULL;
  void *task = NULL;
  if (!_begin(c, owner, task)) x2c_thread_cancel();
  if (!c.closed) {
    if (c.capacity) {
      c.reserved--;
      storage.message.value = transfer.value;
      _put(c, storage.message);
      storage.message = NULL;
      status = 1;
    }
    else {
      ChannelWait peer = storage.peer;
      /* The index is already claimed. Order commitment with stop under
         the receiver's monitor, then release it before _notify. */
      pthread_mutex_t *mutex = peer.select ? &peer.select.monitor.mutex : NULL;
      _lock(mutex);
      if (_stopped(peer.owner, peer.task)) status = 2;
      else {
        peer.value = transfer.value;
        peer.owned = 1;
        peer.committed = 1;
        peer.reserved = 0;
        status = 1;
      }
      _unlock(mutex);
      if (status == 1) _notify(c);
    }
  }
  _finish(c, owner);
  return status;
}

static int _select_wait(
  ChannelCase *cases, SelectCase *arms, int count,
  Channel *locks, int distinct, long long timeout) {
  long long deadline = timeout ? x2c_wait_deadline(timeout) : 0;
  SelectState state = { .winner = -1 };
  if (timeout) {
    _native_check(pthread_mutex_init(&state.monitor.mutex, NULL));
    _native_check(x2c_wait_cond_init(&state.monitor.condition));
  }
  defer if (timeout) {
    _native_check(pthread_cond_destroy(&state.monitor.condition));
    _native_check(pthread_mutex_destroy(&state.monitor.mutex));
  }
  int start = count == 1 ? 0 : select_offset++ % (unsigned) count;
  int linked = 0;
  void *task = x2c_task_current();
  for (;;) {
    for (int n = 0; n < distinct; n++) _lock(&locks[n].monitor.mutex);
    Thread owner = NULL;
    int entered = x2c_thread_channel_enter(&locks[0].monitor, owner);
    int winner = -1, closed = 0, expired = 0;
    if (linked) winner = __atomic_load_n(&state.winner, __ATOMIC_ACQUIRE);
    int reserved = winner >= 0 && arms[winner].wait.reserved;
    if (reserved) state.notified = 0;
    else if (linked) {
      _select_unlink(cases, arms, count);
      linked = 0;
    }
    int stopped = !entered || _stopped(owner, task);
    if (winner < 0 && !stopped) {
      int i = start;
      for (int n = 0; n < count; n++) {
        int status = _select_attempt(&cases[i], &arms[i]);
        if (status != 2) { winner = i; closed = !status; break; }
        if (++i == count) i = 0;
      }
    }
    if (winner < 0 && !stopped) {
      expired = deadline >= 0 && (!timeout || x2c_wait_now() >= deadline);
      if (!expired) {
        state.notified = 0;
        _select_link(cases, arms, count, &state, owner, task);
        linked = 1;
      }
    }
    int released = !entered ||
      x2c_thread_channel_leave(owner, &locks[0].monitor);
    for (int n = distinct; n-- > 0;) _unlock(&locks[n].monitor.mutex);
    if (!released) { x2c_thread_wait_lock(); x2c_thread_wait_unlock(); }
    if (reserved) {
      _select_sleep(&state, task, -1, 1);
      continue;
    }
    if (winner >= 0) {
      if (!closed && cases[winner].op == <send-owned>) {
        int status = _publish_reserved(&cases[winner], &arms[winner]);
        if (status == 2) {
          if (timeout > 0 && x2c_wait_now() >= deadline) return -1;
          continue;
        }
        closed = !status;
      }
      cases[winner].closed = closed;
      return winner;
    }
    if (stopped) x2c_thread_cancel();
    if (expired) return -1;
    _select_sleep(&state, task, deadline, 0);
  }
}

static int _select_attempt(ChannelCase *arm, SelectCase *storage) {
  Channel channel = arm.channel;
  ChannelWait wait = &storage.wait;
  int sending = arm.op != <receive>;
  if (arm.op == <send-owned>) {
    if (channel.closed) return 0;
    if (channel.capacity) {
      if (_full(channel)) return 2;
      channel.reserved++;
    }
    else {
      ChannelWait peer = _take_peer(&channel.receivers);
      if (!peer) return 2;
      peer.reserved = 1;
      storage.peer = peer;
    }
    return 1;
  }
  if (!channel.capacity) {
    int status = _attempt(channel, sending, wait.value, wait.owned);
    if (!status && !sending) wait.value = void;
    return status;
  }
  if (sending) {
    if (channel.closed) return 0;
    if (_full(channel)) return 2;
    _put(channel, storage.message);
    storage.message = NULL;
  }
  else {
    if (!channel.count) { wait.value = void; return channel.closed ? 0 : 2; }
    storage.message = _get(channel);
    wait.value = storage.message.value;
    wait.owned = storage.message.owned;
  }
  return 1;
}

static void _select_link(
  ChannelCase *cases, SelectCase *arms, int count,
  SelectState *state, Thread owner, void *task) {
  for (int i = 0; i < count; i++) {
    Channel c = cases[i].channel;
    ChannelWait w = &arms[i].wait;
    w.owner = task ? NULL : owner;
    w.task = task;
    w.index = i;
    w.select = state;
    w.owned_offer = cases[i].op == <send-owned>;
    w.observer_next = c.observers;
    c.observers = w;
    if (c.capacity) continue;
    if (cases[i].op == <receive>) {
      _append_wait(c.receivers, w);
      _offer_receiver(c, state);
    }
    else if (!w.owned_offer) _append_wait(c.senders, w);
  }
}

static void _select_unlink(ChannelCase *cases, SelectCase *arms, int count) {
  for (int i = 0; i < count; i++) {
    Channel c = cases[i].channel;
    ChannelWait w = &arms[i].wait;
    ChannelWait *at = &c.observers;
    while (*at != w) at = &(*at).observer_next;
    *at = w.observer_next;
    if (!w.linked) continue;
    if (cases[i].op == <receive>) _remove_wait(c.receivers, w);
    else _remove_wait(c.senders, w);
  }
}

static void _select_sleep(
  SelectState *state, void *task, long long deadline, int reserved) {
  Thread owner = NULL;
  X2CChannelMonitor *monitor = &state.monitor;
  _lock(&monitor.mutex);
  int entered = x2c_thread_channel_enter(monitor, owner);
  if (!state.notified && (reserved || (entered && !_stopped(owner, task)))) {
    if (task) x2c_task_channel_sleep_until(monitor, &owner, deadline);
    else _native_check(x2c_wait_until(monitor, deadline));
  }
  int released = !entered || x2c_thread_channel_leave(owner, monitor);
  _unlock(&monitor.mutex);
  if (!released) { x2c_thread_wait_lock(); x2c_thread_wait_unlock(); }
}

static void _drop(void *bytes) {
  Channel channel = bytes;
  ChannelMessage message = channel.first;
  channel.first = channel.last = NULL;
  channel.count = 0;
  channel.closed = 1;
  while (message) {
    ChannelMessage next = message.next;
    if (message.owned)
      Scope.owner(_owned_allocation(message.value)).destroy();
    free(message);
    message = next;
  }
  if (channel.initialized == 2)
    _native_check(pthread_cond_destroy(&channel.monitor.condition));
  if (channel.initialized)
    _native_check(pthread_mutex_destroy(&channel.monitor.mutex));
}

static void _native_check(int error) =>
  x2c_native_check(error, "Channel: native synchronization failed");

static size_t _capacity(Var value) {
  if (value == <unbounded>) return SIZE_MAX;
  if (value.is_integer()) {
    long capacity = -1;
    try capacity = value.long();
    catch %(conv-range *): capacity = -1;
    if (capacity >= 0) return (size_t) capacity;
  }
  raise %(bad-arg (operation "Channel.new")
          (reason "negative or non-integer capacity"));
}

static void _send(Channel channel, Var value, int owned) {
  _validate_send(channel, value, owned, "Channel.send");
  ChannelMessage message = NULL;
  int status = 0;
  defer if (message && status != 1) free(message);
  if (channel.capacity) message = _message(value, owned);

  status = owned ? _send_owned(channel, message, value)
                 : channel.capacity ? _buffer_send(channel, message)
                                    : _rendezvous(channel, 1, value, owned);
  if (status < 0) x2c_thread_cancel();
  if (!status) raise %(bad-state (operation "Channel.send") (closed 1));
}

static void _validate_send(
  Channel channel, Var value, int owned, String operation) {
  if (!channel) raise %(bad-arg (operation $operation));
  if (value is void) raise %(void-op (operation $operation));
  if (channel.type != <var> && value.tag() != channel.type)
    raise %(bad-types (operation $operation));
  if (owned && !_owned_allocation(value)) {
    if (operation == "Channel.send") operation = "Channel.send_owned";
    raise %(bad-arg (operation $operation));
  }
}

static int _send_owned(Channel channel, ChannelMessage message, Var value) {
  OwnedTransfer transfer = {0};
  int owned = 1, status = 0;
  defer if (status != 1) _undo_transfer(&transfer);
  _prepare_transfer(&transfer, value);
  value = transfer.value;
  if (message) message.value = value;
  status = channel.capacity ? _buffer_send(channel, message)
                            : _rendezvous(channel, 1, value, owned);
  return status;
}

static void _prepare_transfer(OwnedTransfer *t, Var value) {
  t.value = value;
  t.container = _container(value);
  t.exporter = !t.container && Var.has_export_context(value);
  Scope owner = Scope.owner(_owned_allocation(value));
  if (t.container || t.exporter) t.previous = owner;
  else t.previous = owner.parent();
  if (t.container) {
    t.parents = _container_parents(value);
    t.payload = Scope.new();
    _move_container(value, &t.payload);
  }
  else if (t.exporter) {
    t.payload = Scope.new();
    Pool current = Pool.current(), root = Pool.root();
    t.value = Context.export_into(
      owner, current != root ? current : NULL, &t.payload, root, value);
    t.moved = 1;
  }
  else { owner.transfer(NULL); t.payload = owner; }
}

static void _undo_transfer(OwnedTransfer *t) {
  if (!t.payload) return;
  if (t.container)
    _restore_container(t.value, t.payload, t.previous, t.parents);
  else if (t.exporter)
    _restore_exported(t.value, t.payload, t.previous, t.moved);
  else t.payload.transfer(t.previous);
}

static void _restore_container(
  Var value, Scope payload, Scope previous, ContainerParents parents) {
  _move_container(value, &previous);
  if (parents.first) parents.first.transfer(parents.first_parent);
  if (parents.second) parents.second.transfer(parents.second_parent);
  payload.destroy();
}

static void _restore_exported(
  Var value, Scope payload, Scope previous, int moved) {
  if (!moved) { payload.destroy(); return; }
  try {
    Context.export_into(payload, NULL, &previous, Pool.root(), value);
    payload.destroy();
  }
  catch %(? *): payload.transfer(previous);
}

// queue commitment and private sleeping

static void _lock(pthread_mutex_t *mutex) {
  if (mutex) _native_check(pthread_mutex_lock(mutex));
}

static void _unlock(pthread_mutex_t *mutex) {
  if (mutex) _native_check(pthread_mutex_unlock(mutex));
}

static void _append_wait(ChannelWaits &queue, ChannelWait wait) {
  wait.previous = queue.last;
  wait.next = NULL;
  if (queue.last) queue.last.next = wait;
  else queue.first = wait;
  queue.last = wait;
  wait.linked = 1;
}

static void _remove_wait(ChannelWaits &queue, ChannelWait wait) {
  if (!wait.linked) return;
  if (wait.previous) wait.previous.next = wait.next;
  else queue.first = wait.next;
  if (wait.next) wait.next.previous = wait.previous;
  else queue.last = wait.previous;
  wait.linked = 0;
}

static void _notify(Channel channel) {
  for (ChannelWait w = channel.observers; w; w = w.observer_next)
    _wake_select(w.select);
  _native_check(pthread_cond_broadcast(&channel.monitor.condition));
  if (channel.monitor.tasks) x2c_task_channel_notify(&channel.monitor);
}

static void _wake_select(SelectState *state) {
  _lock(&state.monitor.mutex);
  state.notified = 1;
  _native_check(pthread_cond_signal(&state.monitor.condition));
  if (state.monitor.tasks) x2c_task_channel_notify(&state.monitor);
  _unlock(&state.monitor.mutex);
}

/* A pending selected-owned send has no prepared value. Its sender may
   reserve this receiver and prepare the matching value on its own thread. */
static void _offer_receiver(Channel c, SelectState *self) {
  for (ChannelWait w = c.observers; w; w = w.observer_next)
    if (w.owned_offer && w.select != self) _wake_select(w.select);
}

static int _full(Channel c) => c.count + c.reserved == c.capacity;

static int _stopped(Thread owner, void *task) =>
  x2c_thread_wait_stopped(owner) || x2c_task_stopping(task);

static int _begin(Channel channel, Thread &owner, void *&task) {
  task = x2c_task_current();
  _lock(&channel.monitor.mutex);
  if (!x2c_thread_channel_enter(&channel.monitor, owner)) {
    _unlock(&channel.monitor.mutex);
    return 0;
  }
  if (!x2c_task_stopping(task)) return 1;
  _finish(channel, owner);
  return 0;
}

/* Fresh registration and commitment hold one uninterrupted queue lock.
   Stop must claim and lock that monitor before publishing the caller flag. */
static int _buffer_send(Channel channel, ChannelMessage message) {
  Thread owner = NULL;
  void *task = NULL;
  if (!_begin(channel, owner, task)) return -1;
  while (_full(channel) && !channel.closed) {
    _sleep(channel, owner, task);
    if (_stopped(owner, task)) { _finish(channel, owner); return -1; }
  }
  int status = !channel.closed;
  if (status) _put(channel, message);
  _finish(channel, owner);
  return status;
}

static void _put(Channel channel, ChannelMessage message) {
  if (channel.last) channel.last.next = message;
  else channel.first = message;
  channel.last = message;
  if (!channel.count++) _notify(channel);
}

static int _buffer_receive(Channel channel, ChannelMessage &message) {
  Thread owner = NULL;
  void *task = NULL;
  if (!_begin(channel, owner, task)) return -1;
  while (!channel.count && !channel.closed) {
    _sleep(channel, owner, task);
    if (_stopped(owner, task)) { _finish(channel, owner); return -1; }
  }
  int status = channel.count > 0;
  if (status) message = _get(channel);
  _finish(channel, owner);
  return status;
}

static ChannelMessage _get(Channel channel) {
  ChannelMessage message = channel.first;
  channel.first = message.next;
  if (!channel.first) channel.last = NULL;
  int was_full = _full(channel);
  channel.count--;
  if (was_full) _notify(channel);
  return message;
}

static int _commit_available(
  Channel channel, int sending, ChannelWait peer, Var &value, int &owned) {
  if (peer) {
    if (sending) { peer.value = value; peer.owned = owned; }
    else { value = peer.value; owned = peer.owned; }
    peer.committed = 1;
    _notify(channel);
    return 1;
  }
  return channel.closed ? 0 : 2;
}

/* Stop, notification, and the final predicate check share this mutex. */
static void _sleep(Channel channel, Thread &owner, void *task) {
  if (task) x2c_task_channel_sleep(&channel.monitor, &owner);
  else _native_check(
    pthread_cond_wait(&channel.monitor.condition, &channel.monitor.mutex));
}

/* A selector registers one wait per case. Peers on different queues
   serialize commitment with stop publication under its wake monitor. */
static int _claim(ChannelWait peer) {
  if (!peer.select) return !_stopped(peer.owner, peer.task);
  SelectState *state = peer.select;
  _lock(&state.monitor.mutex);
  int expected = -1;
  int claimed = !_stopped(peer.owner, peer.task) &&
    __atomic_compare_exchange_n(
      &state.winner, &expected, peer.index, 0,
      __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);
  _unlock(&state.monitor.mutex);
  return claimed;
}

static ChannelWait _take_peer(ChannelWaits *queue) {
  while (queue.first) {
    ChannelWait peer = queue.first;
    _remove_wait(*queue, peer);
    if (_claim(peer)) return peer;
  }
  return NULL;
}

static int _attempt(Channel channel, int sending, Var &value, int &owned) {
  ChannelWaits *other = sending ? &channel.receivers : &channel.senders;
  ChannelWait peer = channel.closed ? NULL : _take_peer(other);
  return _commit_available(channel, sending, peer, value, owned);
}

static void _finish(Channel channel, Thread owner) {
  int released = x2c_thread_channel_leave(owner, &channel.monitor);
  _unlock(&channel.monitor.mutex);
  if (!released) {
    x2c_thread_wait_lock();
    x2c_thread_wait_unlock();
  }
}

/* Positive means committed, zero closed, negative stopped. Waiter storage is
   needed only after the freshly registered immediate attempt cannot commit. */
static int _rendezvous(Channel channel, int sending, Var &value, int &owned) {
  Thread owner = NULL;
  void *task = NULL;
  if (!_begin(channel, owner, task)) return -1;
  int status = _attempt(channel, sending, value, owned);
  if (status == 2)
    return _wait_pending(channel, sending, owner, task, value, owned);
  _finish(channel, owner);
  return status;
}

static int _wait_pending(
  Channel channel, int sending, Thread owner, void *task,
  Var &value, int &owned) {
  struct ChannelWait record = {
    .value = value, .owner = task ? NULL : owner,
    .task = task, .owned = owned };
  ChannelWait wait = &record;
  int status = _wait_for_commit(channel, sending, owner, wait, value, owned);
  if (wait.committed) { value = wait.value; owned = wait.owned; }
  if (sending) _remove_wait(channel.senders, wait);
  else _remove_wait(channel.receivers, wait);
  _finish(channel, owner);
  return status;
}

static int _wait_for_commit(
  Channel channel, int sending, Thread &owner, ChannelWait wait,
  Var &value, int &owned) {
  while (1) {
    if (wait.committed) return 1;
    if (wait.reserved) { _sleep(channel, owner, wait.task); continue; }
    if (_stopped(owner, wait.task)) return -1;
    int status = _attempt(channel, sending, value, owned);
    if (status != 2) return status;
    if (!wait.linked) {
      if (sending) _append_wait(channel.senders, wait);
      else {
        _append_wait(channel.receivers, wait);
        _offer_receiver(channel, NULL);
      }
    }
    _sleep(channel, owner, wait.task);
  }
}

/* A sender owns native queue storage until commitment. The queue, then the
   receiver, owns the accepted node independently of Scope lists. */
static ChannelMessage _message(Var value, int owned) {
  ChannelMessage message = malloc(sizeof(struct ChannelMessage));
  if (!message) raise %(alloc-fail (operation "Channel.send"));
  *message = (struct ChannelMessage) { .value = value, .owned = owned };
  return message;
}

static void *_owned_allocation(Var value) =>
  value is <bytes> ? (void *) value.bytes_payload().block() : value.pointer();

/* Container movement is physical: it does not visit keys, elements, or
   referenced objects. Registered exporters move through Context.export_into;
   other custom roots already carry an exclusive subtree. */
static int _container(Var value) =>
  value is <array> || value is <map> ||
  value is <block> || value is <bytes> || value is <buffer>;

static ContainerParents _container_parents(Var value) {
  ContainerParents parents = {0};
  if (value is <map>) {
    Map map = value;
    parents.first = map.scope;
  }
  else if (value is <buffer>) {
    Buffer buf = value.buffer_payload();
    parents.first = buf.content ? buf.content.lifetime : NULL;
    parents.second = buf.indents ? buf.indents.lifetime : NULL;
  }
  else {
    Block block = _owned_allocation(value);
    parents.first = block.lifetime;
  }
  if (parents.first) parents.first_parent = parents.first.parent();
  if (parents.second) parents.second_parent = parents.second.parent();
  return parents;
}

static void _move_container(Var value, Scope *destination) {
  if (value is <map>) {
    Map map = value;
    map.move_to(destination);
  }
  else if (value is <buffer>) {
    Buffer buf = value.buffer_payload();
    buf.move_to(destination);
  }
  else {
    Block block = _owned_allocation(value);
    block.move_to(destination);
  }
}

static int _next(Iter iter, Var *out) {
  Channel channel = iter.obj;
  Var value = channel.receive();
  if (value is void) { iter.next = NULL; return 0; }
  *out = value;
  return 1;
}

$rewrite($channel.new.empty)
meta static Code _new_empty(Code code) {
  if (code ~= $channel.new.empty())
    return $!Channel{ Channel.new(<var>, 0) };
  return code;
}

$rewrite($channel.new.one)
meta static Code _new_one(Code code) {
  if (code ~= $channel.new.one(?value))
    return $!Channel{ Channel.new($value, void) };
  return code;
}
