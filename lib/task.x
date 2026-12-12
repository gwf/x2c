/*  task.x -- cooperative Channel jobs on dedicated stacks
*/
#pragma once
#include "channel.x"
#include "thread-state.x"
#include "lisp/lisp.x"
#include "dispatch.x"
#include <errno.h>
#include <sched.h>
#include <limits.h>
#include <fcntl.h>
#include <poll.h>
#include <time.h>
#include <unistd.h>

/** Namespace for cooperative job batches; no public task handles exist. */
typedef struct Task *Task;

extern int x2c_task_stack_supported(void);
extern void *x2c_task_jobs_new(size_t size);
extern void x2c_task_jobs_free(void *jobs, size_t size);
extern void *x2c_task_stack_new(
  void (*entry)(void *), void *argument, size_t size);
extern void x2c_task_stack_resume(void *stack);
extern void x2c_task_stack_yield(void *stack);
extern unsigned long x2c_task_stack_low(void *stack);
extern void x2c_task_stack_free(void *stack);

static typedef struct TaskRun *TaskRun;
static typedef struct TaskJob {
  TaskRun run;
  struct TaskJob *next, *timer_next;
  long long deadline;
  Func function;
  Var result, errors;
  void *stack, *scope_state, *error_state, *exception_state, *match_state;
  void *policy;
  Context context;
  Pool pool;
  Lisp lisp;
  RenderPath *render_path;
  X2CChannelMonitor *waiting;
  unsigned long stack_low;
  int stopped, parked, queued, finished;
} *TaskJob;

static typedef struct TaskFdWait {
  struct TaskFdWait *next;
  TaskJob job;
  int fd, error, result;
  short events;
  long long deadline;
} TaskFdWait;

static struct TaskRun {
  TaskJob jobs, first, last, timers;
  int count, prepared, finished, stopping, bound;
  size_t stack_size;
  Scope base, error_scope;
  Pool pool;
  X2CChannelMonitor monitor;
#ifndef __EMSCRIPTEN__
  TaskFdWait *fd_waiters;
  int dispatches_left;
  struct pollfd *pollfds;
  int wake_pipe[2];
#endif
};

static threaded TaskJob current_task;
static threaded int task_batch_active;

macro Expression $task.run.jobs(Expr $jobs) => Task.run($jobs);

/** Runs zero-argument jobs cooperatively on the calling thread.
    A Channel wait or a native `Listener.accept` suspends only the waiting job.
    A blocking native call blocks all jobs. Jobs never migrate between threads.
    After each successful job, the runtime cleans up the job, restores the
    caller's state, and passes the result to `completed` if supplied. The
    callback must not wait for another job to make progress. Result ownership
    stays unchanged.

    Jobs borrow the caller's active `Scope` and `Pool` until `Task.run`
    returns. Each job starts without a current `Context` and copies the
    caller's effective `Error` policies and limit on accumulated errors. Each
    job starts with fresh state for Lisp callbacks and recursive rendering.

    All jobs finish before exit. A failure stops unfinished jobs. Calling
    `Thread.stop` on the owner requests cooperative cancellation of the batch.
    Cleanup bodies must not suspend.

    Set `X2C_TASK_STACK_BYTES` before the call to select the usable stack size.
    The default is 256 KiB, rounded up to a native page on native builds.
    Raises: bad-state for nested execution or an unsupported target, bad-arg
    for invalid capacity/jobs, allocation/setup causes, join-fail for escaping
    job Errors, or completion-callback and owner-stop causes.
*/
void Task.run(Array jobs, Func completed) {
  if (!x2c_task_stack_supported())
    raise %(bad-state (operation "Task.run")
                     (reason "native task backend unavailable"));
  if (task_batch_active)
    raise %(bad-state (operation "Task.run")
                     (reason "nested task batches are unsupported"));
  if (!jobs.len()) return;
  task_batch_active = 1;
  defer task_batch_active = 0;
  Scope *base = Scope.top();
  if (!*base) *base = Scope.new();
  struct TaskRun run = {
    .count = jobs.len(), .base = *base, .pool = Pool.current(),
    .bound = Error.bound(), .stack_size = _stack_size() };
  _native_check(pthread_mutex_init(&run.monitor.mutex, NULL));
  defer _native_check(pthread_mutex_destroy(&run.monitor.mutex));
  _native_check(x2c_wait_cond_init(&run.monitor.condition));
  defer _native_check(pthread_cond_destroy(&run.monitor.condition));
  defer _shutdown(&run);
  run.jobs = x2c_task_jobs_new(run.count * sizeof(struct TaskJob));
  if (!run.jobs) raise %(alloc-fail (operation "Task.run"));
  for (int i = 0; i < run.count; i++) {
    _check_stop();
    _prepare(&run, &run.jobs[i], jobs[i]);
    _ready(&run.jobs[i]);
  }
  while (run.finished < run.count) {
    _check_stop();
    TaskJob job = _take(&run);
    _resume(job);
    if (!job.finished) continue;
    run.finished++;
    _release_stack(job);
    if (job.errors is not void) {
      Var errors = Context.export_scope(run.error_scope, run.pool, job.errors);
      raise %(join-fail (errors $errors));
    }
    _check_stop();
    if (completed) completed.apply_value(job.result);
  }
  _check_stop();
}

/** Suspends the current job for the specified milliseconds. Outside a
    task this sleeps the calling thread. Nonpositive intervals return
    immediately. */
void Task.sleep(long long ms) {
  if (ms <= 0) return;
  long long delay = ms > LLONG_MAX / 1000000 ? LLONG_MAX : ms * 1000000;
  x2c_task_sleep_ns(delay);
}

/** Gives the next runnable job a turn. Outside a batch this yields the
    calling thread to the native scheduler. */
void Task.yield(void) {
  TaskJob job = current_task;
  if (!job) { sched_yield(); return; }
  if (x2c_task_stopping(job)) x2c_thread_cancel();
  _native_check(pthread_mutex_lock(&job.run.monitor.mutex));
  job.parked = 1;
  _enqueue(job);
  _native_check(pthread_mutex_unlock(&job.run.monitor.mutex));
  x2c_task_stack_yield(job.stack);
  if (x2c_task_stopping(job)) x2c_thread_cancel();
}

/** Sleeps for a positive nanosecond interval using the current scheduler. */
void x2c_task_sleep_ns(long long delay) {
  TaskJob job = current_task;
  if (!job) {
    _check_stop();
    struct timespec rest = { delay / 1000000000LL, delay % 1000000000LL };
    while (nanosleep(&rest, &rest) && errno == EINTR) _check_stop();
    _check_stop();
    return;
  }
  if (x2c_task_stopping(job)) x2c_thread_cancel();
  long long now = x2c_wait_now();
  _native_check(pthread_mutex_lock(&job.run.monitor.mutex));
  job.parked = 1;
  _add_timer(job, delay > LLONG_MAX - now ? LLONG_MAX : now + delay);
  _native_check(pthread_mutex_unlock(&job.run.monitor.mutex));
  x2c_task_stack_yield(job.stack);
  _remove_timer(job);
  if (x2c_task_stopping(job)) x2c_thread_cancel();
}

// Channel bridge

/** Returns the current borrowed task token, or NULL on native execution. */
void *x2c_task_current(void) => current_task;

/** Reads a task's queue-ordered cooperative stop request. */
int x2c_task_stopping(void *value) {
  TaskJob job = value;
  return job && __atomic_load_n(&job.stopped, __ATOMIC_ACQUIRE);
}

/** Wakes parked task waiters while the Channel monitor is locked. */
void x2c_task_channel_notify(X2CChannelMonitor *monitor) {
  for (X2CTaskWait *wait = monitor.tasks; wait; wait = wait.next)
    _ready(wait.task);
}

/** Parks the current task and returns with its Channel monitor locked.
    Channel's mutex protects this stack-local registration and stop/commit.
   Unregister native Thread before parking, then register again on resume. */
void x2c_task_channel_sleep(X2CChannelMonitor *monitor, Thread *owner) =>
  x2c_task_channel_sleep_until(monitor, owner, -1);

/** Parks a Channel waiter until notification or a monotonic deadline. */
void x2c_task_channel_sleep_until(
  X2CChannelMonitor *monitor, Thread *owner, long long deadline) {
  TaskJob job = current_task;
  X2CTaskWait wait = { .task = job, .next = monitor.tasks };
  monitor.tasks = &wait;
  job.waiting = monitor;
  _native_check(pthread_mutex_lock(&job.run.monitor.mutex));
  job.parked = 1;
  if (deadline >= 0) _add_timer(job, deadline);
  _native_check(pthread_mutex_unlock(&job.run.monitor.mutex));
  int released = x2c_thread_channel_leave(*owner, monitor);
  _native_check(pthread_mutex_unlock(&monitor.mutex));
  _acknowledge(released);
  x2c_task_stack_yield(job.stack);
  if (deadline >= 0) _remove_timer(job);
  _native_check(pthread_mutex_lock(&monitor.mutex));
  X2CTaskWait **at = &monitor.tasks;
  while (*at != &wait) at = &(*at).next;
  *at = wait.next;
  job.waiting = NULL;
  if (!x2c_thread_channel_enter(monitor, *owner))
    __atomic_store_n(&job.stopped, 1, __ATOMIC_RELEASE);
}

static void _entry(void *value) {
  TaskJob job = value;
  Error.initialize_raw();
  Error.policy_adopt(job.policy);
  job.policy = NULL;
  Error.bound_set(job.run.bound);
  int mark = Error.mark();
  try {
    ErrorHandler observer = Error.push(_capture_errors, (void *)job);
    defer Error.pop(observer);
    ErrorHandler logger = Error.push(Logger.error_handler, void);
    defer Error.pop(logger);
    if (x2c_task_stopping(job)) x2c_thread_cancel();
    job.result = job.function.apply(0, NULL);
  }
  catch %(join-fail *): _failed(job, mark);
  catch %(alloc-fail *): _failed(job, mark);
  x2c_match_thread_release();
  Error.shutdown_raw();
  job.finished = 1;
}

static Symbol _capture_errors(List errors, Var value) {
  TaskJob job = value.pointer();
  if (!errors) return <declined>;
  List entry = errors.last();
  Symbol code = entry.assoc(<code>);
  if (Error.policy_get(code) != <abort>) return <declined>;
  job.errors = Error.snapshot_in(
    errors, &job.run.error_scope, job.run.pool);
  raise %(join-fail (operation "Task callback"));
}

static void _failed(TaskJob job, int mark) {
  if (job.errors is void)
    job.errors = Error.since_in(mark, &job.run.error_scope, job.run.pool);
  job.result = void;
}

static void _exchange(TaskJob job) {
  x2c_scope_execution_swap(job.scope_state);
  job.context = x2c_context_exchange(job.context);
  job.pool = x2c_pool_exchange(job.pool);
  job.lisp = x2c_lisp_exchange(job.lisp);
  job.render_path = x2c_render_path_exchange(job.render_path);
  x2c_error_execution_swap(job.error_state);
  x2c_exception_execution_swap(job.exception_state);
  x2c_match_execution_swap(job.match_state);
  job.stack_low = x2c_execution_stack_exchange(job.stack_low);
}

static void _resume(TaskJob job) {
  _exchange(job);
  current_task = job;
  x2c_task_stack_resume(job.stack);
  current_task = NULL;
  _exchange(job);
}

// preparation and scheduling

static void _prepare(TaskRun run, TaskJob job, Func function) {
  job.run = run;
  job.function = function;
  job.result = job.errors = void;
  job.pool = run.pool;
  job.parked = 1;
  run.prepared++;
  if (!function) raise %(bad-arg (operation "Task.run"));
  job.policy = Error.policy_capture();
  job.scope_state = x2c_scope_execution_new(run.base);
  job.error_state = x2c_error_execution_new();
  job.exception_state = x2c_exception_execution_new();
  job.match_state = x2c_match_execution_new();
  job.stack = x2c_task_stack_new(_entry, job, run.stack_size);
  if (!job.stack) {
    int error = errno;
    raise %(alloc-fail (operation "Task stack") (errno $error));
  }
  job.stack_low = x2c_task_stack_low(job.stack);
}

/* The only bounds check on task stack capacity. 32768 is minicoro's
   minimum stack. The native backend adds a guard page after rounding up;
   65536 of headroom covers native page sizes up to 32 KiB. */
static size_t _stack_size(void) {
  const char *setting = getenv("X2C_TASK_STACK_BYTES");
  if (!setting) return 256u << 10;
  char *end;
  errno = 0;
  unsigned long long size = strtoull(setting, &end, 10);
  if (!*setting || *setting == '-' || *end || errno ||
      size < 32768 || size > SIZE_MAX - 65536)
    raise %(bad-arg (operation "Task stack capacity"));
  return size;
}

static void _ready(TaskJob job) {
  TaskRun run = job.run;
  _native_check(pthread_mutex_lock(&run.monitor.mutex));
  _enqueue(job);
  _native_check(pthread_mutex_unlock(&run.monitor.mutex));
}

static void _enqueue(TaskJob job) {
  TaskRun run = job.run;
  if (job.parked && !job.queued && !job.finished) {
    job.next = NULL;
    if (run.last) run.last.next = job;
    else run.first = job;
    run.last = job;
    job.queued = 1;
    _native_check(pthread_cond_signal(&run.monitor.condition));
    if (run.monitor.wake_fd_plus_one) x2c_task_wake_poll(&run.monitor);
  }
}

/* Only the scheduler thread modifies the ordered timer list. */
static void _add_timer(TaskJob job, long long deadline) {
  TaskJob *at = &job.run.timers;
  while (*at && (*at).deadline <= deadline) at = &(*at).timer_next;
  job.deadline = deadline;
  job.timer_next = *at;
  *at = job;
}

static void _remove_timer(TaskJob job) {
  if (!job.deadline) return;
  TaskJob *at = &job.run.timers;
  while (*at != job) at = &(*at).timer_next;
  *at = job.timer_next;
  job.deadline = 0;
}

static void _wake_timers(TaskRun run) {
  long long now = x2c_wait_now();
  while (run.timers && run.timers.deadline <= now) {
    TaskJob job = run.timers;
    _remove_timer(job);
    _enqueue(job);
  }
}

static TaskJob _take(TaskRun run) {
  _native_check(pthread_mutex_lock(&run.monitor.mutex));
  for (;;) {
    if (run.timers) _wake_timers(run);
    if (run.first) break;
    Thread owner = NULL;
    if (!run.stopping &&
        !x2c_thread_channel_enter(&run.monitor, owner)) {
      _native_check(pthread_mutex_unlock(&run.monitor.mutex));
      x2c_thread_cancel();
    }
#ifndef __EMSCRIPTEN__
    if (run.fd_waiters) {
      _poll_io(run, 1);
      run.dispatches_left = 32;
    }
    else
#endif
    _native_check(
      x2c_wait_until(&run.monitor, run.timers ? run.timers.deadline : -1));
    int released = run.stopping ||
      x2c_thread_channel_leave(owner, &run.monitor);
    _native_check(pthread_mutex_unlock(&run.monitor.mutex));
    _acknowledge(released);
    if (!run.stopping) _check_stop();
    _native_check(pthread_mutex_lock(&run.monitor.mutex));
  }
#ifndef __EMSCRIPTEN__
  /* Sample after 32 runnable dispatches while descriptors wait. The idle
     path polls immediately, and a Channel-only batch never polls. */
  if (run.fd_waiters) {
    if (!run.dispatches_left) {
      _poll_io(run, 0);
      run.dispatches_left = 32;
    }
    run.dispatches_left--;
  }
#endif
  TaskJob job = run.first;
  run.first = job.next;
  if (!run.first) run.last = NULL;
  job.queued = 0;
  job.parked = 0;
  _native_check(pthread_mutex_unlock(&run.monitor.mutex));
  return job;
}

/** Waits for descriptor readiness or timeout on the current task.
    Returns -1 with ECANCELED when the job stops. */
int x2c_task_poll_fd(int fd, short events, int timeout_ms) {
#ifdef __EMSCRIPTEN__
  errno = ENOSYS;
  return -1;
#else
  TaskJob job = current_task;
  TaskRun run = job.run;
  if (x2c_task_stopping(job)) { errno = ECANCELED; return -1; }
  if (!run.pollfds && !_open_poll(run)) return -1;
  TaskFdWait wait = { .job = job, .fd = fd, .events = events,
    .deadline = timeout_ms < 0 ? -1 : _clock_ms() + timeout_ms };
  wait.next = run.fd_waiters;
  run.fd_waiters = &wait;
  job.parked = 1;
  x2c_task_stack_yield(job.stack);
  TaskFdWait **at = &run.fd_waiters;
  while (*at != &wait) at = &(*at).next;
  *at = wait.next;
  if (!run.fd_waiters) run.dispatches_left = 0;
  if (x2c_task_stopping(job)) { errno = ECANCELED; return -1; }
  if (wait.error) { errno = wait.error; return -1; }
  return wait.result;
#endif
}

#ifndef __EMSCRIPTEN__
static int _open_poll(TaskRun run) {
  if (pipe(run.wake_pipe)) return 0;
  if (_pipe_flags(run.wake_pipe[0]) && _pipe_flags(run.wake_pipe[1]))
    run.pollfds = calloc((size_t)run.count + 1, sizeof(struct pollfd));
  if (run.pollfds) return 1;
  int error = errno;
  close(run.wake_pipe[0]);
  close(run.wake_pipe[1]);
  errno = error;
  return 0;
}

static int _pipe_flags(int fd) =>
  !fcntl(fd, F_SETFL, O_NONBLOCK) && !fcntl(fd, F_SETFD, FD_CLOEXEC);

static long long _clock_ms(void) => x2c_wait_now() / 1000000;

static void _poll_io(TaskRun run, int blocking) {
  struct pollfd *fds = run.pollfds;
  fds[0] = (struct pollfd) { .fd = run.wake_pipe[0], .events = POLLIN };
  int count = 1, timeout = blocking ? -1 : 0;
  if (blocking && run.timers) {
    long long remaining = run.timers.deadline - x2c_wait_now();
    long long ms = remaining > 0 ? 1 + (remaining - 1) / 1000000 : 0;
    timeout = ms > INT_MAX ? INT_MAX : (int) ms;
  }
  long long now = _clock_ms();
  for (TaskFdWait *w = run.fd_waiters; w; w = w.next) {
    fds[count++] = (struct pollfd) {
      .fd = w.job.queued ? -1 : w.fd, .events = w.events };
    if (w.deadline < 0) continue;
    int remaining = w.deadline > now ? (int)(w.deadline - now) : 0;
    if (timeout < 0 || remaining < timeout) timeout = remaining;
  }
  if (blocking) run.monitor.wake_fd_plus_one = run.wake_pipe[1] + 1;
  _native_check(pthread_mutex_unlock(&run.monitor.mutex));
  int ready = poll(fds, count, timeout);
  int error = ready < 0 ? errno : 0;
  _native_check(pthread_mutex_lock(&run.monitor.mutex));
  run.monitor.wake_fd_plus_one = 0;
  if (error == EINTR) return;
  if (fds[0].revents) {
    char bytes[64];
    while (read(fds[0].fd, bytes, sizeof(bytes)) > 0) {}
  }
  now = _clock_ms();
  int i = 0;
  for (TaskFdWait *w = run.fd_waiters; w; w = w.next) {
    i++;
    if (w.job.queued) continue;
    w.result = fds[i].revents;
    if (error || w.result || (w.deadline >= 0 && w.deadline <= now)) {
      w.error = error;
      _enqueue(w.job);
    }
  }
}

#endif

static void _check_stop(void) {
  if (x2c_thread_stopping()) x2c_thread_cancel();
}

static void _acknowledge(int released) {
  if (released) return;
  x2c_thread_wait_lock();
  x2c_thread_wait_unlock();
}

static void _shutdown(TaskRun run) {
  run.stopping = 1;
  int unfinished = 0;
  for (int i = 0; i < run.prepared; i++) {
    TaskJob job = &run.jobs[i];
    if (!job.stack || job.finished) continue;
    unfinished++;
    X2CChannelMonitor *monitor = job.waiting;
    if (monitor) _native_check(pthread_mutex_lock(&monitor.mutex));
    __atomic_store_n(&job.stopped, 1, __ATOMIC_RELEASE);
    _ready(job);
    if (monitor) _native_check(pthread_mutex_unlock(&monitor.mutex));
  }
  while (unfinished) {
    TaskJob job = _take(run);
    _resume(job);
    if (job.finished) { _release_stack(job); unfinished--; }
  }
  for (int i = 0; i < run.prepared; i++) _free(&run.jobs[i]);
#ifndef __EMSCRIPTEN__
  if (run.pollfds) {
    close(run.wake_pipe[0]);
    close(run.wake_pipe[1]);
    free(run.pollfds);
  }
#endif
  x2c_task_jobs_free(run.jobs, run.count * sizeof(struct TaskJob));
  if (run.error_scope) run.error_scope.destroy();
}

static void _release_stack(TaskJob job) {
  x2c_task_stack_free(job.stack);
  job.stack = NULL;
}

static void _free(TaskJob job) {
  Error.policy_release(job.policy);
  if (job.scope_state) x2c_scope_execution_free(job.scope_state);
  if (job.error_state) x2c_error_execution_free(job.error_state);
  if (job.exception_state) x2c_exception_execution_free(job.exception_state);
  if (job.match_state) x2c_match_execution_free(job.match_state);
}

static void _native_check(int error) =>
  x2c_native_check(error, "Task: native synchronization failed");

$rewrite($task.run.jobs)
meta static Code _task_without_callback(Code code) {
  if (code ~= $task.run.jobs(?jobs))
    return $!void{ Task.run($jobs, NULL) };
  return code;
}
