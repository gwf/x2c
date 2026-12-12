/*  thread.x -- native workers with explicit result lifetimes

    Copyright (c) 2026 Gary William Flake.

    Thread copies input and result bits. Callbacks explicitly preserve any
    output that must outlive their private work storage. Errors are captured
    separately for join; parallel reducers borrow from parked workers.
*/

#pragma once

#include "common.x"

/** Computes a result from borrowed input bytes valid for the duration of the
    call.
    Returning a result copies its bits without exporting or transferring
    storage. Preserve any referenced output before returning because temporary
    storage is then freed.
    Workers start in the shared canonical pool. Explicit private pools retain
    their own lifetime rules. An Error that escapes the callback becomes
    join-fail at join. Resumable policies still resume inside the callback.
*/
typedef Var (*ThreadFn)(const void *input, size_t input_size);

/** Computes a result from a borrowed Var.
    Keep input storage alive throughout its use. Thread.start copies the return
    bits, so any storage you retain must outlive the callback. ParallelMap
    keeps callback storage alive through the reducer. The reducer must
    explicitly transfer anything it retains.
*/
typedef Var (*ThreadValueFn)(Var input);

/** Scope-owned description of a bounded parallel mapping operation.
    Construction starts no workers. The source iterator storage and callback
    are borrowed until a consuming `ParallelMap.foldl` finishes. Use temporary
    iterator chains only when the fold is in the same full expression.
*/
typedef struct ParallelMap *ParallelMap;

/** A heap-owned native worker handle with one consuming join.
    A started `Thread` must be joined, including after its callback finishes,
    and then released with `Thread.free`.
*/
typedef struct Thread *Thread;

#include "context.x"
#include "dispatch.x"
#include "func/func.x"
#include "rewrite.x"
#include "error/error.x"
#include "error_init.x"
#include "exception.x"
#include "list/list.x"
#include "logger.x"
#include "match/match.x"
#include "pool/pool.x"
#include "scope/scope.x"
#include "string/string.x"

#include <errno.h>
#include <limits.h>
#include <time.h>
#include <stddef.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/** Links one borrowed parked task under its Channel monitor mutex.
    The task and record remain live until removal.
*/
typedef struct X2CTaskWait {
  void *task;
  struct X2CTaskWait *next;
} X2CTaskWait;

/** Shared Channel wait bridge. The Channel owns its mutex, native condition,
    and task wait list. A registered Thread borrows it until acknowledgement.
*/
typedef struct X2CChannelMonitor {
  pthread_mutex_t mutex;
  pthread_cond_t condition;
  X2CTaskWait *tasks;
  int wake_fd_plus_one;
} X2CChannelMonitor;

void *x2c_task_current(void);
int x2c_task_stopping(void *task);
void x2c_task_channel_sleep(X2CChannelMonitor *monitor, Thread *owner);
void x2c_task_channel_sleep_until(
  X2CChannelMonitor *monitor, Thread *owner, long long deadline);
void x2c_task_channel_notify(X2CChannelMonitor *monitor);

static typedef struct ParallelRun { Array ready; int stopping; } *ParallelRun;

static struct Thread {
  pthread_t native, ThreadFn function, size_t input_size, Scope error_scope;
  Scope result_scope;
  Pool error_pool;
  Var result;
  Var errors;
  void *policy;
  Symbol state;
  int finished;
  int export_result;
  ParallelRun parallel;
  int assigned;
  int stop_requested;
  X2CChannelMonitor *channel_monitor;
  pthread_cond_t *waiting;
};

static struct ThreadValueInput {
  ThreadValueFn function;
  Var value;
  Pool pool;
};
static struct ParallelMap {
  Iter source;
  ThreadValueFn function;
  int workers;
  Pool pool;
};

/* An identity only: the stopped registration sentinel is never locked. */
static X2CChannelMonitor stopped_channel_monitor;

static threaded Thread running_thread;
static threaded int stop_mask;

static int thread_live_count;
static pthread_mutex_t thread_completion_mutex =
  (pthread_mutex_t) PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t thread_completion_condition =
  (pthread_cond_t) PTHREAD_COND_INITIALIZER;
static pthread_once_t thread_shutdown_once =
  (pthread_once_t) PTHREAD_ONCE_INIT;

/* Library recursion limits, such as the `Regex` repetition depth, are sized
   for a main-thread stack. A macOS pthread defaults to 512 KiB, well under
   what those limits assume, so every worker is given the 8 MiB that Linux
   pthreads and the macOS main thread already provide. */
static const size_t _STACK_BYTES = 8u << 20;

macro Expression $thread.run.jobs(Expr $jobs) => Thread.run($jobs);

// starting

/** Starts one worker and returns its heap-owned handle.
    `input_size` bytes are copied before native start and passed once to the
    callback. Pointees within those bytes remain shared and must outlive the
    worker. Copied storage has `max_align_t` alignment, so over-aligned input
    types are unsupported. A worker runs on an 8 MiB stack on every platform,
    so library recursion limits are reached the same way on a worker as on the
    main thread. The worker also adopts this thread's `Error` policy, so a
    cause set to `<ignore>`, `<log>`, or `<collect>` resumes inside the
    callback as it does here.
    An attempt that reaches `pthread_create` permanently enables canonical-pool
    locking; the first successful start also freezes `Var` descriptor
    registration.
    Raises: `<bad-arg>` for a NULL function or missing nonempty input,
    `<size-limit>` when the handle size or shutdown-hook registry overflows,
    `<alloc-fail>` when the handle or shutdown hook cannot be allocated, or
    `<io-fail>` when `pthread_create` fails. Failure during native once
    initialization or mutex setup aborts the process.
*/
Thread Thread.start_raw(
  ThreadFn function, const void *input, size_t input_size) {
  return _start(function, input, input_size, NULL, 0);
}

/** Starts a worker that exports its result before callback storage is
    reclaimed.
    Input bytes are copied as in `Thread.start_raw`. The worker exports the
    result from the callback's `Context` before cleanup. A subsequent
    `Thread.join` or `Thread.finish_any` transfers it into the joining thread's
    active `Scope`. If export raises `<bad-types>` or allocation fails during
    export, the join raises `<join-fail>`. A `void` result stays `void`.
    Discarding the result at join reclaims the exported storage.
    Raises: the same causes as `Thread.start_raw`.
*/
Thread Thread.start_raw_exported(
  ThreadFn function, const void *input, size_t input_size) {
  return _start(function, input, input_size, NULL, 1);
}

/** Starts one Var-to-Var worker. Input and result bits are copied without
    cloning, exporting, or transferring referenced storage. Input storage and
    callback code stay live through join. Shared mutable data requires caller
    coordination. The callback must explicitly preserve any output it retains
    beyond exit; use separate output owners for concurrently running workers.
    Shared canonical Strings and Lists survive worker exit. Wide boxed values
    still require their backing allocation to survive.
    Thread.start_raw accepts copied byte-buffer input instead.
    Raises: bad-arg for a null callback, or Thread.start_raw causes.
*/
Thread Thread.start(ThreadValueFn function, Var value) {
  return _start_value(function, value, NULL, NULL, 0);
}

/** Starts a Var-to-Var worker that exports its result before cleanup.
    Input borrowing and callback rules follow `Thread.start`. The worker
    exports its result from the callback's `Context`. A subsequent
    `Thread.join` or `Thread.finish_any` transfers it into the joining thread's
    active `Scope`.
    Mutable result graphs, built-in containers, packed containers, wide boxed
    numbers, and custom classes with `export_context` survive worker exit
    automatically. For an unsupported value, the join raises `<join-fail>`.
    Raises: `<bad-arg>` for a null callback, or `Thread.start_raw` causes.
*/
Thread Thread.start_exported(ThreadValueFn function, Var value) {
  return _start_value(function, value, NULL, NULL, 1);
}

// synchronous callable batches

/** Runs zero-argument jobs concurrently and waits for all of them.
    Each successful result, including void, reaches completed on the caller
    when that callback is nonnull. Result bits carry no ownership transfer.
    Each job must explicitly preserve referenced output before returning;
    completed runs after that job's temporary storage has been reclaimed.
    Jobs, captures, and borrowed storage stay live through the call. Separate
    output scopes permit exclusive worker access; a shared allocation scope
    is not made safe by this API. Canonical values use the shared process pool.
    Explicit private pools retain their own lifetime rules.
    The completion callback must not wait on participant progress.

    Startup, job, callback, or coordinator-stop failure requests stop on all
    remaining jobs before joining any. Cleanup preserves the original Error
    and invokes no completion callbacks. Stop is cooperative: native I/O and
    computation that never checks stop can delay completion. Native join
    failure aborts if cleanup cannot establish that borrowed storage is idle.
    Raises: startup, callback, captured-error, stop, or worker join causes.
*/
void Thread.run(Array jobs, Func completed) {
  Array pending = auto [];
  ((Block) pending).reserve(jobs.len());
  defer _batch_stop(pending);
  foreach (Func job in jobs) {
    _batch_check_stop();
    pending.push(_start(_batch_call, &job, sizeof(job), NULL, 0));
  }
  while (pending.len()) {
    Var result = Thread.finish_any(pending);
    _batch_check_stop();
    if (completed) completed.apply_value(result);
  }
  _batch_check_stop();
}

// completion and joining

/** Waits for one worker, joins it, frees its handle, and returns its result.
    A null or empty Array returns `void`. Selection and exclusive ownership
    follow Thread.wait_any. Result ownership is unchanged, as with Thread.join.
    The worker must explicitly preserve output before callback exit.
    A consuming join removes and frees the handle even when worker failure
    or captured-error export raises. Native join failure retains the handle
    in pending for retry. Other entries keep their relative order; a
    retained selected handle moves to the end.
    Raises: the same causes as `Thread.wait_any` and `Thread.join`.
*/
Var Thread.finish_any(Array pending) {
  Thread worker = Thread.wait_any(pending);
  if (!worker) return void;
  /* Removal retains capacity, so restoring ownership cannot allocate. */
  pending.push(worker);
  defer if (__atomic_load_n(&worker.state, __ATOMIC_SEQ_CST) == <joined>) {
    pending.remove(-1);
    worker.free();
  }
  return worker.join();
}

/** Waits for a finished worker, removes its handle from `pending`, and returns
    it.
    A null or empty Array returns NULL. A failed worker counts as finished. If
    several workers have finished, the call selects the first in current Array
    order. The runtime does not record completion order.
    This call leaves the worker unjoined and its result unexported. You must
    still call `Thread.join` and `Thread.free`. The `join` operation reports
    worker errors as usual.

    Supply unique, valid Thread handles. You must own the Array and its handles
    exclusively throughout the wait. Concurrent mutation, joining, and freeing
    are unsupported. You can add an unjoined handle back to the Array and
    select it again. Never supply a freed handle.
    Raises: `<bad-arg>` for a null entry, or `<bad-state>` for a joining or
    joined entry. Native completion synchronization failure aborts.
*/
Thread Thread.wait_any(Array pending) {
  if (!pending.len()) return NULL;
  foreach (Thread thread in pending) {
    if (!thread) raise %(bad-arg (operation "Thread.wait_any"));
    if (__atomic_load_n(&thread.state, __ATOMIC_SEQ_CST) != <running>)
      raise %(bad-state (operation "Thread.wait_any"));
  }
  x2c_thread_wait_lock();
  int selected = _wait_any(pending);
  x2c_thread_wait_unlock();
  if (selected < 0) x2c_thread_cancel();
  return pending.remove(selected);
}

/** Describes mapping `function` over `source` with at most `workers` Threads.
    Nothing runs until `ParallelMap.foldl` consumes the operation. The
    descriptor belongs to the caller's Scope and borrows the source iterator
    storage and callback code. Those must remain live until the fold ends.
    Source values follow `Thread.start` borrowing: their input graphs must
    remain live and read-only while outstanding workers use them. A source
    must not mutate or recycle an outstanding input's storage.
    Raises: `<bad-arg>` for a null `function` or a nonpositive worker count,
    or `<alloc-fail>` for descriptor storage.
*/
ParallelMap Iter.parallel_map(Iter i, ThreadValueFn function, int workers) {
  return _parallel_map(i, NULL, function, workers);
}

/** Maps with a borrowed canonical-value pool active inside each callback.
    The pool and its ancestors must stay live until foldl finishes. The caller
    retains ownership; workers restore their previous pool without releasing
    the borrowed pool. Source traversal and accumulation use the caller's pool.
    Raises: `<bad-arg>` for a null pool or `function` or a nonpositive worker
    count, or `<alloc-fail>` for descriptor storage.
*/
ParallelMap Iter.parallel_map_in(
  Iter i, Pool pool, ThreadValueFn function, int workers) {
  if (!pool) raise %(bad-arg (operation "Iter.parallel_map_in"));
  return _parallel_map(i, pool, function, workers);
}

/** Folds borrowed worker results on the caller in completion order.
    Reuses at most the configured worker count. A worker keeps its callback
    Context alive and waits while the caller consumes its result. The next
    assignment or shutdown releases that Context and its remaining storage.
    No result graph is exported. To retain worker-owned storage, the reducer
    must explicitly move it to its own owner before returning. References,
    including cycles, do not imply ownership. Borrowed input owners stay live
    through the fold; callbacks must not mutate outstanding borrowed inputs.
    Workers use the shared canonical pool. Explicit private pools retain
    their own lifetime rules.

    A void seed takes the first result without calling the reducer. That
    result must survive worker cleanup independently; use an explicit seed
    and transfer in the reducer for worker-owned storage. Empty input or a
    null descriptor returns the seed. Source traversal and accumulation run
    on the caller; each worker holds at most one job or unread result.
    Every exit stops and joins remaining workers. Channel waits cooperate
    with stop; arbitrary computation and native I/O need not. Cleanup keeps
    the primary Error. Native join failure leaving a worker live aborts.
    Raises: source, start, worker, allocation, accumulator, or stop causes,
    including `<void-op>` for a void worker result.
*/
Var ParallelMap.foldl(ParallelMap map, Var seed, Func accumulate) {
  if (!map) return seed;
  ParallelRun run = xcalloc(1, sizeof(struct ParallelRun));
  Array workers = NULL;
  defer _parallel_stop(run, workers);
  workers = [];
  run.ready = [];
  ((Block) workers).reserve(map.workers);
  ((Block) run.ready).reserve(map.workers);
  Var acc = seed, input;
  int seeded = seed is not void;
  while (workers.len() < map.workers && map.source.try_next(input)) {
    _batch_check_stop();
    workers.push(_start_value(map.function, input, run, map.pool, 0));
  }
  int active = workers.len();
  while (active) {
    Thread worker = _parallel_wait(run);
    Var item = _read_result(worker, 0);
    active--;
    if (item is void) raise %(void-op (operation "ParallelMap.foldl"));
    if (seeded) acc = accumulate.apply_values(acc, item);
    else {
      acc = item;
      seeded = 1;
    }
    if (map.source.try_next(input)) {
      _parallel_assign(worker, input);
      active++;
    }
  }
  _batch_check_stop();
  return acc;
}

// cooperative waits

/** Tests the current caller's pending stop atomically. */
int x2c_thread_stopping(void) =>
  x2c_thread_wait_stopped(x2c_thread_wait_owner());

/** Waits on condition with the internal monitor held. Registration and the
    pending-stop check share that monitor with Thread.stop. Returns holding
    the monitor, with the registration removed, including on pending stop.
    Queue callers recheck predicates and stop before committing an operation.
*/
void x2c_thread_wait(pthread_cond_t *condition) {
  Thread owner = x2c_thread_wait_owner();
  if (x2c_thread_wait_stopped(owner)) return;
  if (owner) owner.waiting = condition;
  _completion_check(pthread_cond_wait(condition, &thread_completion_mutex));
  if (owner) owner.waiting = NULL;
}

/** Returns the current caller's borrowed Thread token, or NULL for an
    unmanaged or cleanup-masked caller. Lookup reads only caller-local state.
*/
Thread x2c_thread_wait_owner(void) => stop_mask ? NULL : running_thread;

/** Tests a live borrowed wait token atomically. A null token has no stop
    request. Stop publication and commitment hold the registered queue mutex.
*/
int x2c_thread_wait_stopped(Thread owner) =>
  owner && __atomic_load_n(&owner.stop_requested, __ATOMIC_ACQUIRE);

/** Returns the monotonic nanosecond clock used by Task and Channel waits. */
long long x2c_wait_now(void) {
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return now.tv_sec * 1000000000LL + now.tv_nsec;
}

/** Converts a relative millisecond timeout to a monotonic deadline. */
long long x2c_wait_deadline(long long ms) {
  if (ms < 0) return -1;
  long long now = x2c_wait_now();
  return ms > (LLONG_MAX - now) / 1000000 ? LLONG_MAX : now + ms * 1000000;
}

/** Initializes a condition for monotonic timed waits. */
int x2c_wait_cond_init(pthread_cond_t *condition) {
#ifdef __APPLE__
  return pthread_cond_init(condition, NULL);
#else
  pthread_condattr_t attr;
  int error = pthread_condattr_init(&attr);
  if (error) return error;
  error = pthread_condattr_setclock(&attr, CLOCK_MONOTONIC);
  if (!error) error = pthread_cond_init(condition, &attr);
  pthread_condattr_destroy(&attr);
  return error;
#endif
}

/** Waits with the monitor locked until notification or its deadline. */
int x2c_wait_until(X2CChannelMonitor *monitor, long long deadline) {
  if (deadline < 0)
    return pthread_cond_wait(&monitor.condition, &monitor.mutex);
#ifdef __APPLE__
  deadline -= x2c_wait_now();
  if (deadline <= 0) return 0;
#endif
  struct timespec until = {deadline / 1000000000LL, deadline % 1000000000LL};
#ifdef __APPLE__
  int result = pthread_cond_timedwait_relative_np(
    &monitor.condition, &monitor.mutex, &until);
#else
  int result = pthread_cond_timedwait(
    &monitor.condition, &monitor.mutex, &until);
#endif
  return result == ETIMEDOUT ? 0 : result;
}

/** Registers a Channel monitor for the current caller and returns its borrowed
    Thread token through owner. Returns false if stop already claimed it.
    The caller holds the monitor mutex. Its lifetime extends through successful
    unregister or completion acknowledgement after releasing that mutex.
*/
int x2c_thread_channel_enter(X2CChannelMonitor *monitor, Thread &owner) {
  owner = x2c_thread_wait_owner();
  if (!owner) return 1;
  X2CChannelMonitor *idle = NULL;
  return __atomic_compare_exchange_n(
    &owner.channel_monitor, &idle, monitor, 0,
    __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);
}

/** Removes the caller's registered Channel monitor while its mutex is held.
    Returns false if stop borrowed the monitor; the caller must release its
    mutex and acknowledge completion before allowing the monitor to expire.
*/
int x2c_thread_channel_leave(Thread owner, X2CChannelMonitor *monitor) {
  if (!owner) return 1;
  return __atomic_compare_exchange_n(
    &owner.channel_monitor, &monitor, NULL, 0,
    __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);
}

/** Raises a non-resumable stop outcome after queue locks and wait records
    have been released. Explicit catches may handle this shared cause.
*/
void x2c_thread_cancel(void) {
  raise %(bad-state (operation "Thread.stop") (cancelled 1));
}

/** Wakes a blocking descriptor poll while the scheduler monitor is locked. */
void x2c_task_wake_poll(X2CChannelMonitor *monitor) {
#ifndef __EMSCRIPTEN__
  int fd = monitor.wake_fd_plus_one - 1;
  while (write(fd, "w", 1) < 0 && errno == EINTR) {}
#endif
}

/** Requests cooperative stopping without closing any Channel. The request
    persists and wakes a registered Channel or completion wait. Computation
    and arbitrary native I/O are not interrupted. Repeated requests are safe
    while the handle remains live; stop does not join or free it.
    Raises: `<bad-arg>` for a null handle.
*/
void Thread.stop(Thread t) {
  if (!t) raise %(bad-arg (operation "Thread.stop"));
  x2c_thread_wait_lock();
  X2CChannelMonitor *monitor = __atomic_exchange_n(
    &t.channel_monitor, &stopped_channel_monitor, __ATOMIC_ACQ_REL);
  if (monitor != &stopped_channel_monitor) {
    if (monitor) _completion_check(pthread_mutex_lock(&monitor.mutex));
    __atomic_store_n(&t.stop_requested, 1, __ATOMIC_RELEASE);
    if (monitor) {
      _completion_check(pthread_cond_broadcast(&monitor.condition));
      if (monitor.wake_fd_plus_one) x2c_task_wake_poll(monitor);
      _completion_check(pthread_mutex_unlock(&monitor.mutex));
    }
  }
  if (t.waiting) _completion_check(pthread_cond_broadcast(t.waiting));
  x2c_thread_wait_unlock();
}

/** Locks the completion monitor shared by stop and completion selection.
    Native synchronization failure aborts without entering Error dispatch.
*/
void x2c_thread_wait_lock(void) =>
  _completion_check(pthread_mutex_lock(&thread_completion_mutex));

/** Unlocks the internal completion monitor. */
void x2c_thread_wait_unlock(void) =>
  _completion_check(pthread_mutex_unlock(&thread_completion_mutex));

/** Joins and frees every worker in `pending`, discarding returned results.
    A null or empty Array does nothing. Already-joined handles are freed.
    Successfully consumed handles are removed, including workers whose join
    reported a worker or captured-error export error. Native join failure
    leaves its handle in pending for retry. All other entries are attempted.
    Entries must be unique, valid handles exclusively owned by this caller,
    with no concurrent mutation, joining, or freeing.
    Failures are collected and raised as `<join-fail>` only after cleanup.
    During an existing Error unwind, the original Error continues unchanged:
    consumed workers' failures are dropped, and a native stderr diagnostic
    reports only handles that remain unjoined.
    Raises: `<join-fail>` containing the captured join failures, including
    `<bad-arg>` for a null entry or `<bad-state>` for a joining entry.
    Error snapshot failures use the existing raw Error floor.
*/
void Thread.finish_all(Array pending) {
  int unwinding = x2c_exception_unwinding();
  List failures = NULL;
  for (int i = 0; i < pending.len();) {
    Thread worker = pending[i];
    try {
      if (!worker ||
          __atomic_load_n(&worker.state, __ATOMIC_SEQ_CST) != <joined>)
        _join(worker, 1);
    }
    catch %(?code *detail):
      failures = cons(Error.snapshot($(code, @detail)), failures);
    if (worker &&
        __atomic_load_n(&worker.state, __ATOMIC_SEQ_CST) == <joined>) {
      pending.remove(i);
      worker.free();
    }
    else i++;
  }
  if (!failures) return;
  if (unwinding) {
    if (pending.len())
      fprintf(
        stderr, "Thread.finish_all: cleanup failed; %zu handle(s) remain.\n",
        pending.len());
    return;
  }
  raise %(join-fail (errors $(failures.reverse())));
}

/** Joins a worker and returns its result.
    For `Thread.start` and `Thread.start_raw`, result bits are returned without
    ownership changes and the callback must have preserved referenced output
    before exiting. For `Thread.start_exported` and
    `Thread.start_raw_exported`, exported storage moves into the caller's
    active `Scope`.
    Native join failure leaves the handle joinable. Concurrent or repeated
    joins are rejected. Once native join succeeds, the handle is consumed,
    including when a captured worker Error is raised. Free it after the join
    returns or after catching that Error. Void results remain void.
    Raises: bad-arg for NULL, bad-state for an active or completed join,
    io-fail for native join failure, export causes, or join-fail containing
    the captured worker errors.
*/
Var Thread.join(Thread t) => _join(t, 0);

/** Frees a `Thread` handle after its consuming join has completed.
    NULL does nothing.
    Raises: `<bad-state>` for running or joining handles.
*/
void Thread.free(Thread t) {
  if (!t) return;
  if (__atomic_load_n(&t.state, __ATOMIC_SEQ_CST) != <joined>)
    raise %(bad-state (operation "Thread.free"));
  free(t);
}

$region.effect(Thread.start_raw, %(summary 0 ((0 result) (0 unknown))));
$region.effect(Thread.start_raw_exported,
  %(summary 0 ((0 result) (0 unknown))));
$region.effect(Thread.start, %(summary 0 ((0 result) (1 result))));
$region.effect(Thread.start_exported, %(summary 0 ((0 result) (1 result))));
$region.effect(Thread.free, %(free));
$region.effect(Thread.wait_any, %(summary 0 (((element 0) return))));
$region.effect(Thread.join, %(summary 3 ()));
$region.effect(Thread.finish_any, %(summary 3 (((element 0) (param 0)))));
$region.effect(Iter.parallel_map, %(summary 1 ((0 result) (1 result))));
$region.effect(Iter.parallel_map_in,
  %(summary 1 ((0 result) (1 result) (2 result))));
$region.effect(ParallelMap.foldl, %(summary 3 ((1 return))));

// starting workers

static Thread _start(
  ThreadFn function, const void *input, size_t input_size,
  ParallelRun parallel, int export_result) {
  String operation = export_result ? "Thread.start_raw_exported"
                                   : "Thread.start_raw";
  if (!function || (input_size && !input))
    raise %(bad-arg (operation $operation));
  Thread thread = _new_handle(function, input, input_size, operation);
  thread.parallel = parallel;
  thread.export_result = export_result;
  int started = 0;
  defer if (!started) {
    Error.policy_release(thread.policy);
    free(thread);
  }
  x2c_native_check(
    pthread_once(&thread_shutdown_once, _register_shutdown),
    "Thread: could not register shutdown");
  __atomic_fetch_add(&thread_live_count, 1, __ATOMIC_SEQ_CST);
  Pool.thread_start();
  int error = _create_native(thread);
  if (error) {
    __atomic_fetch_sub(&thread_live_count, 1, __ATOMIC_SEQ_CST);
    x2c_io_fail("pthread_create", error);
  }
  started = 1;
  return thread;
}

/* The handle holds the copied input after its own fields, and this thread's
   `Error` policy until the worker adopts it. */
static Thread _new_handle(
  ThreadFn function, const void *input, size_t input_size, String operation) {
  size_t input_offset = _input_offset();
  if (input_size > SIZE_MAX - input_offset)
    raise %(size-limit (operation $operation));
  void *policy = Error.policy_capture();
  Thread thread = calloc(1, input_offset + input_size);
  if (!thread) {
    Error.policy_release(policy);
    raise %(alloc-fail (operation $operation));
  }
  thread.policy = policy;
  thread.function = function;
  thread.input_size = input_size;
  thread.result = void;
  thread.errors = void;
  __atomic_store_n(&thread.state, <running>, __ATOMIC_SEQ_CST);
  if (input_size) memcpy(_input(thread), input, input_size);
  return thread;
}

static void _register_shutdown(void) {
  Context.initialize();
  x2c_match_initialize();
  Scope.shutdown_hook(_shutdown);
}

/* The live count falls only after native join succeeds. Process shutdown
   rejects a finished callback whose handle and captured errors were never
   consumed. */
static void _shutdown(void) {
  int live = __atomic_load_n(&thread_live_count, __ATOMIC_SEQ_CST);
  if (live) {
    fprintf(stderr, "Thread: %d worker(s) still live at shutdown\n", live);
    abort();
  }
}

/* Descriptor registration stays stable across pthread_create. Success makes
   it permanently read-only; failure unlocks it, and the caller restores the
   live count and releases the handle while pool locking stays enabled. */
static int _create_native(Thread thread) {
  pthread_attr_t attributes;
  _stack_attributes(&attributes);
  x2c_descriptor_thread_start_begin();
  int error = pthread_create(&thread.native, &attributes, _run, thread);
  x2c_descriptor_thread_start_end(!error);
  pthread_attr_destroy(&attributes);
  return error;
}

static void _stack_attributes(pthread_attr_t *attributes) {
  if (pthread_attr_init(attributes) ||
      pthread_attr_setstacksize(attributes, _STACK_BYTES))
    x2c_fatal("Thread: could not size the worker stack");
}

// running the callback

/* Workers use shared canonical values and private mutable callback storage.
   Captured errors have separate storage until join; results keep the lifetime
   explicitly arranged by the callback. */
static void *_run(void *argument) {
  Thread thread = argument;
  running_thread = thread;
  (void) Scope.top();
  Pool.thread_initialize();
  thread.error_pool = Pool.current();
  Error.initialize_raw();
  Error.policy_adopt(thread.policy);
  thread.policy = NULL;

  if (thread.parallel) _parallel_run(thread);
  else _work(thread);

  Error.shutdown_raw();
  x2c_thread_state_release();
  _completion_check(pthread_mutex_lock(&thread_completion_mutex));
  thread.finished = 1;
  _completion_check(pthread_cond_broadcast(&thread_completion_condition));
  _completion_check(pthread_mutex_unlock(&thread_completion_mutex));
  return NULL;
}

static void _parallel_run(Thread thread) {
  while (_work(thread)) {}
}

/* Register the worker observer before opening the work Context, so failure
   constructing its bounded state is captured just like callback failure. */
static int _work(Thread thread) {
  int mark = Error.mark(), again = 0;
  try {
    ErrorHandler observer = Error.push(_capture_errors, thread);
    defer Error.pop(observer);
    auto Context work = Context.open_named("Thread callback");
    again = _call(thread, work);
  }
  catch %(join-fail *): _worker_failed(thread, mark);
  catch %(alloc-fail *): _worker_failed(thread, mark);
  if (thread.parallel && thread.errors is not void) {
    _parallel_park(thread);
    again = 0;
  }
  return again;
}

static int _call(Thread thread, Context work) {
  ErrorHandler logger_handler = Error.push(Logger.error_handler, void);
  defer Error.pop(logger_handler);
  const void *input = thread.input_size ? _input(thread) : NULL;
  thread.result = thread.function(input, thread.input_size);
  if (thread.export_result && thread.result is not void) {
    Scope source_scope = work;
    Pool source_pool = work;
    thread.result = Context.export_into(
      source_scope, source_pool, &thread.result_scope, Pool.current(),
      thread.result);
  }
  return thread.parallel ? _parallel_park(thread) : 0;
}

static void *_input(Thread thread) =>
  (unsigned char *) thread + _input_offset();

static size_t _input_offset(void) {
  size_t alignment = _Alignof(max_align_t);
  size_t remainder = sizeof(struct Thread) % alignment;
  return remainder ? sizeof(struct Thread) + alignment - remainder
                   : sizeof(struct Thread);
}

/* The outermost of the worker's registrations, so a cause the callback did not
   catch reaches it after `Logger` has had its look. A cause whose policy is
   `<abort>`, which is every shared non-returning cause and every code no
   policy names, would reach the error floor and end the process; a worker
   leaves the callback as `<join-fail>` carrying this snapshot instead. Any
   other policy resolves the cause and returns to its raise, exactly as it does
   on the starting thread, so the backstop never sees it. The replacement cause
   dispatches outward from here, which is the `try` in `_work` and nothing
   else. Error supplies records with a Symbol code field. */
static Symbol _capture_errors(List errors, Var data) {
  Thread thread = data;
  if (!errors) return <declined>;
  List entry = errors.last();
  Symbol code = entry.assoc(<code>);
  if (Error.policy_get(code) != <abort>) return <declined>;
  thread.errors = Error.snapshot_in(
    errors, &thread.error_scope, thread.error_pool);
  raise %(join-fail (operation "Thread callback"));
}

/* Records what escaped the callback so `Thread.join` can report `<join-fail>`.
   `_capture_errors` has already snapshotted the slice unless the transfer
   began before it was registered. */
static void _worker_failed(Thread thread, int mark) {
  if (thread.errors is void)
    thread.errors = Error.since_in(
      mark, &thread.error_scope, thread.error_pool);
  if (thread.result_scope) {
    Scope.destroy(thread.result_scope);
    thread.result_scope = NULL;
  }
  thread.result = void;
}

/* The caller borrows callback storage until assignment or shutdown releases
   this worker. Only the parked worker's consumer may transfer that storage. */
static int _parallel_park(Thread thread) {
  x2c_thread_wait_lock();
  if (thread.parallel.stopping) {
    thread.result = void;
    x2c_thread_wait_unlock();
    return 0;
  }
  thread.parallel.ready.push(thread);
  _completion_check(pthread_cond_broadcast(&thread_completion_condition));
  while (!thread.assigned && !thread.parallel.stopping &&
         !x2c_thread_stopping())
    x2c_thread_wait(&thread_completion_condition);
  int again = thread.assigned && !thread.parallel.stopping &&
              !x2c_thread_stopping();
  thread.assigned = 0;
  thread.result = void;
  x2c_thread_wait_unlock();
  return again;
}

static void _completion_check(int error) =>
  x2c_native_check(error, "Thread: completion synchronization failed");

static Thread _start_value(
  ThreadValueFn function, Var value, ParallelRun parallel, Pool pool,
  int export_result) {
  String operation = export_result ? "Thread.start_exported"
                                   : "Thread.start";
  if (!function) raise %(bad-arg (operation $operation));
  struct ThreadValueInput input = { function, value, pool };
  return _start(_call_value, &input, sizeof(input), parallel, export_result);
}

static Var _call_value(const void *input, size_t size) {
  (void) size;
  const struct ThreadValueInput *call = input;
  if (!call.pool) return call.function(call.value);
  Pool previous = x2c_pool_exchange(call.pool);
  defer x2c_pool_exchange(previous);
  return call.function(call.value);
}

static int _wait_any(Array pending) {
  while (!x2c_thread_stopping()) {
    for (int i = 0; i < pending.len(); i++) {
      Thread thread = pending[i];
      if (thread.finished) return i;
    }
    x2c_thread_wait(&thread_completion_condition);
  }
  return -1;
}

static Var _join(Thread t, int discard) {
  if (!t) raise %(bad-arg (operation "Thread.join"));
  Symbol expected = <running>;
  if (!__atomic_compare_exchange_n(
    &t.state, &expected, <joining>, 0,
    __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)) {
    raise %(bad-state (operation "Thread.join"));
  }
  int error = pthread_join(t.native, NULL);
  if (error) {
    __atomic_store_n(&t.state, <running>, __ATOMIC_SEQ_CST);
    x2c_io_fail("pthread_join", error);
  }

  __atomic_fetch_sub(&thread_live_count, 1, __ATOMIC_SEQ_CST);
  defer _finish_join(t);
  return _read_result(t, discard);
}

/* Export consumes the capture, so a later cleanup join of the same worker
   reports no second failure. */
static Var _read_result(Thread t, int discard) {
  if (t.errors is not void) {
    Var errors = Context.export_scope(t.error_scope, t.error_pool, t.errors);
    t.errors = void;
    raise %(join-fail (errors $errors));
  }
  if (discard) return void;
  if (t.result_scope)
    return Context.export_scope(t.result_scope, NULL, t.result);
  return t.result;
}

/* Join releases captured Error storage and any exported result Scope.
   Non-exported result ownership remains where the developer placed it. */
static void _finish_join(Thread thread) {
  thread.error_pool = NULL;
  if (thread.error_scope) Scope.destroy(thread.error_scope);
  thread.error_scope = NULL;
  if (thread.result_scope) Scope.destroy(thread.result_scope);
  thread.result_scope = NULL;
  thread.result = void;
  thread.errors = void;
  __atomic_store_n(&thread.state, <joined>, __ATOMIC_SEQ_CST);
}

static Var _batch_call(const void *bytes, size_t size) {
  (void) size;
  Func function = *(Func const *) bytes;
  return function.apply(0, NULL);
}

static void _batch_stop(Array pending) {
  stop_mask++;
  defer --stop_mask;
  foreach (Thread worker in pending) worker.stop();
  defer if (pending.len())
    x2c_fatal("Thread.run: cleanup left unjoined workers");
  Thread.finish_all(pending);
}

static void _batch_check_stop(void) {
  if (x2c_thread_stopping()) x2c_thread_cancel();
}

static ParallelMap _parallel_map(
  Iter i, Pool pool, ThreadValueFn function, int workers) {
  if (!function || workers <= 0) {
    String operation = pool ? "Iter.parallel_map_in" : "Iter.parallel_map";
    raise %(bad-arg (operation $operation));
  }
  ParallelMap map = xmalloc(sizeof(struct ParallelMap));
  *map = (struct ParallelMap) { i, function, workers, pool };
  return map;
}

static Thread _parallel_wait(ParallelRun run) {
  x2c_thread_wait_lock();
  while (!run.ready.len() && !x2c_thread_stopping())
    x2c_thread_wait(&thread_completion_condition);
  Thread ready = x2c_thread_stopping() ? NULL : run.ready.remove(0);
  x2c_thread_wait_unlock();
  if (!ready) x2c_thread_cancel();
  return ready;
}

static void _parallel_assign(Thread worker, Var input) {
  x2c_thread_wait_lock();
  if (x2c_thread_stopping()) {
    x2c_thread_wait_unlock();
    x2c_thread_cancel();
  }
  struct ThreadValueInput *call = _input(worker);
  call.value = input;
  worker.assigned = 1;
  _completion_check(pthread_cond_broadcast(&thread_completion_condition));
  x2c_thread_wait_unlock();
}

static void _parallel_stop(ParallelRun run, Array workers) {
  stop_mask++;
  defer --stop_mask;
  defer xfree(run);
  defer workers.cleanup();
  defer run.ready.cleanup();
  defer if (workers.len())
    x2c_fatal("ParallelMap: cleanup left unjoined workers");
  _completion_check(pthread_mutex_lock(&thread_completion_mutex));
  run.stopping = 1;
  _completion_check(pthread_cond_broadcast(&thread_completion_condition));
  _completion_check(pthread_mutex_unlock(&thread_completion_mutex));
  foreach (Thread worker in workers) worker.stop();
  Thread.finish_all(workers);
}

$rewrite($thread.run.jobs)
meta static Code _batch_without_callback(Code code) {
  if (code ~= $thread.run.jobs(?jobs))
    return $!void{ Thread.run($jobs, NULL) };
  return code;
}
