/*  translation.x -- synchronous compiler translation requests

    Copyright (c) 2026 Gary William Flake.

    One request's units share a frontend. `unit_dirs` maps each input to its
    own output directory on the build path, where the caller reports progress;
    `x2c translate` has neither.
*/

#pragma once
#pragma x2c strict-regions
#include "frontend.x"
#include "meta-project.x"
#include "toolchain.x"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>

#include "report.x"
#include "collect/collect.x"
#include "cli/cli.x"
#include "compiler/compiler.x"
#include "deps.x"
#include "logger.x"
#include "utils.x"
#include "emit/emit.x"
#include "generate/generate.x"
#include "format.x"
#include "protocol/protocol.x"

static macro Stmt $fail.main_stem_collision(
  Expr $stem, Expr $first, Expr $other, Expr $directory) =>
  Diagnostics.driver_error(
    $dedent(%"
      inputs produce the same output stem '$($stem)'
        first input: $($first)
        other input: $($other)
        output: $($directory)/$($stem).c"));

static macro Stmt $progress.main_workers_started(Expr $jobs, Expr $total) =>
  fprintf(
    stderr, "x2c: translate with %d workers over %d files\n",
    $jobs, $total);

static macro Stmt $report.main_worker_start_failed() =>
  Diagnostics.driver_report("could not start a translation worker", NULL);

static macro Stmt $fail.main_input_not_x(Expr $input) =>
  Diagnostics.driver_error(%"translation input is not an .x file: $($input)");

static macro Stmt $fail.main_directory_unwritable(Expr $out_dir) =>
  Diagnostics.driver_error(%"output directory is not writable: $($out_dir)");

static macro Stmt $progress.main_translated(
  Expr $n, Expr $noun, Expr $out_dir, Expr $duration) =>
  report_line(
    <success>, %"Translated $($n) x2c $($noun) to $($out_dir) in $(
      $duration)");

// translation requests

static typedef struct Translation {
  CliRequest request, Frontend frontend, Map unit_dirs, staged_dirs;
  void *context;
  void (*progress)(void *context, String input, int completed);
  int total;
} Translation;

/** Translates a request synchronously. Optional per-input directories and a
    parent-process progress callback let a caller own build state. Without a
    callback, translation reports its own progress and receipt.
*/
int translate_request(
  CliRequest request, Map unit_dirs, void *context,
  void (*progress)(void *context, String input, int completed)) {
  unsigned long started_at = report_now_us();
  if (!request.out_dir) request.out_dir = ".";
  Translation t = {
    .request = request, .unit_dirs = unit_dirs, .context = context,
    .progress = progress,
    .total = request.inputs.len()};
  _preflight(t);
  if (request.verbose || request.dry_run) _print_commands(t);
  if (request.dry_run) return 0;
  t.frontend = Frontend.new(request);
  t.frontend.preprocessor_errors = _preprocessor_errors;
  /* Each worker inherits what this process has already built, so the
     parent collects the preludes once for all of them. */
  if (!t.frontend.load_prelude()) return 1;
  t.frontend.prepare_meta(request.inputs);
  if (request.strict_regions && t.total > 1 && !request.inspects()) {
    Path scratch = Path.temp_dir();
    defer scratch.remove_tree();
    t.staged_dirs = {};
    int index = 0;
    foreach (String input in request.inputs) {
      Path dir = scratch.join(%"$(index++)");
      dir.make_dirs();
      t.staged_dirs[input] = dir;
    }
    if (_translate_inputs(t)) return 1;
    _publish_strict_batch(t);
  }
  else if (_translate_inputs(t)) return 1;
  if (!progress && !request.inspects()) _report(t, started_at);
  return 0;
}

/* Inspection writes one ordered stream in the parent. Other requests can
   distribute units over persistent workers. */
static int _translate_inputs(Translation &t) {
  if (t.request.jobs > 1 && t.total > 1 && !t.request.inspects())
    return _translate_parallel(t);
  return _translate_serial(t);
}

/* Every unit passed strict analysis. Use the same changed-file publication
   as a single translation, with depfile targets in their final directory. */
static void _publish_strict_batch(Translation &t) {
  foreach (String input in t.request.inputs) {
    String stem = Path.stem(input);
    Path dir = t.staged_dirs[input];
    Path target = _output_dir(t, input);
    auto Array outputs = [];
    foreach (String suffix in %("c" "h" "xi" "d")) {
      String file = %"$stem.$suffix";
      Path staged = dir.join(file);
      if (!staged.is_file()) continue;
      Path final = suffix == "d" && t.request.dep_file
        ? t.request.dep_file : target.join(file);
      outputs.push(final);
      outputs.push(staged.read_text());
    }
    Path.publish_files(Path.changed_files(outputs));
  }
}

/** Prints the translate command that writes `inputs` to `out_dir`, as
    verbose and dry-run requests show it, quoted as a dry-run tool action
    prints its arguments.
*/
void translate_print_command(CliRequest request, String out_dir, List inputs) {
  Array args = auto ["--out-dir", out_dir];
  if (request.source_map) args.push("--source-map");
  if (request.strict_regions) args.push("--strict-regions");
  if (request.cpp_expansion) args.push("--cpp");
  if (request.live_symbols) args.push("--live-symbols");
  if (request.cpp_symbols) args.push("--cpp-symbols");
  if (request.no_cpp) args.push("--no-cpp");
  foreach (String dir in request.include_dirs) {
    args.push("--x-include-dir");
    args.push(dir);
  }
  foreach (String dir in request.package_dirs) {
    args.push("--package-dir");
    args.push(dir);
  }
  foreach (String arg in request.cpp_args) args.push(arg);
  foreach (String path in request.native_modules) {
    args.push("--native-module");
    args.push(path);
  }
  if (request.meta_cc) {
    args.push("--meta-cc");
    args.push(request.meta_cc);
  }
  foreach (String input in inputs) args.push(input);
  ToolAction.new(<translate>, args, 0, 1).start();
}

/* Each input must be a regular `.x` file. Units that write to the shared
   `--out-dir` must not share an output stem; inspection writes nothing. */
static void _preflight(Translation &t) {
  CliRequest request = t.request;
  int shared = !request.inspects() && !t.unit_dirs;
  Map stems = shared ? {} : NULL;
  foreach (String input in request.inputs) {
    CliRequest.require_input(input);
    if (!Path.is_x2c_source(input))
      $fail.main_input_not_x(input);
    if (!shared) continue;
    String stem = Path.stem(input);
    if (stem in stems)
      $fail.main_stem_collision(stem, stems[stem], input, request.out_dir);
    stems[stem] = input;
  }
  if (!request.inspects() && !request.dry_run)
    _make_out_dir(request.out_dir);
}

static void _make_out_dir(String out_dir) {
  try Path.make_dirs(out_dir);
  catch %((!or not-found io-fail) *detail): Diagnostics.host_error(detail);
  if (access(out_dir, W_OK | X_OK))
    $fail.main_directory_unwritable(out_dir);
}

/* A build writes each unit to its own directory, so it shows one command
   per unit, as its dry run does. */
static void _print_commands(Translation &t) {
  if (!t.unit_dirs) {
    translate_print_command(t.request, t.request.out_dir, t.request.inputs);
    return;
  }
  foreach (String input in t.request.inputs)
    translate_print_command(t.request, t.unit_dirs[input], $(input));
}

static void _preprocessor_errors(String text) {
  Stderr.printf("%s", text);
}

// translation workers

/* One persistent worker in the pool. `unit` is the input index currently
   running, or -1 while idle; `stderr_pos` marks the bytes of `capture`
   already claimed by earlier units. */
static typedef struct WorkerSlot {
  long pid;
  int req_fd, rep_fd, unit;
  File capture;
  off_t stderr_pos;
} WorkerSlot;

static typedef struct WorkerReply { int unit, status; } WorkerReply;

/* The live worker pool of one parallel translation. `output` holds each
   unit's captured stderr until every earlier unit has shown its own. */
static typedef struct Workers {
  Translation *t;
  Array inputs;
  WorkerSlot *slots;
  struct pollfd *fds;
  int *poll_slots;
  Block *output;
  char *completed;
  int capacity, live, next, shown, failed, done;
} Workers;

/* The running parallel translation. A stop signal reaches its live
   workers. A worker has none of its own. */
static Workers _workers;

/* Translate the inputs in a bounded pool of persistent workers. Returns the
   number of units that failed. */
static int _translate_parallel(Translation &t) {
  _preload_modules(t);
  Array inputs = auto [];
  foreach (String input in t.request.inputs) inputs.push(input);
  return _run_workers(t, inputs);
}

/* Loads the native modules of the packages the inputs import before the
   workers fork, so each worker inherits them. A worker loads a module this
   misses itself when its import needs it. */
static void _preload_modules(Translation &t) {
  List roots = t.request.package_roots();
  if (!roots) return;
  foreach (String name in _package_names(t, roots).keys()) {
    String root = NULL;
    if (!t.request.sources.package_entry(roots, name, root) ||
        Compiler.links_extension(name)) continue;
    String module = %"$root/builds/$name.module";
    if (Path.is_file(module)) Compiler.preload_native_module(module);
  }
}

/* The packages a unit's own imports name, and those its previous depfile
   records, which include imports reached through a header. */
static Map _package_names(Translation &t, List roots) {
  Map names = {};
  foreach (String input in t.request.inputs) {
    foreach (String name in _imported_packages(t.request.sources, input))
      names[name] = 1;
    String depfile = %"$(_output_dir(t, input))/$(Path.stem(input)).d";
    String text = NULL;
    if (!SourceView.read(NULL, depfile, text)) continue;
    foreach (String dependency in translation_depfile_parse(text)) {
      String package = Compiler.package_directory(roots, dependency);
      if (package) names[Path.basename(package)] = 1;
    }
  }
  return names;
}

/* The packages the top-level `import` declarations of the file at `path`
   name. A token scan suffices: an import is legal only at file scope. A
   file that cannot be read names none; its translation reports it. */
static List _imported_packages(SourceView sources, String path) {
  String text = NULL;
  if (!sources.read(path, text)) return NULL;
  Tokenizer tokens = Tokenizer.new(text, <x2c>);
  tokens.scan();
  Array names = [], int depth = 0;
  for (Token token = Compiler.next_file_scope(tokens, depth);
       token.type != <eof>; token = Compiler.next_file_scope(tokens, depth))
    if (token.text == "import") {
      token = tokens.next();
      if (token.type == <lit-char*>) names.push(token.text[1:-1]);
    }
  return names.list_free();
}

/* Runs `min(jobs, total)` persistent workers fed over request/reply pipes.
   Each worker inherits the process collection cache, translates units one
   by one, and flushes per-unit stderr into its capture file before replying.
   The parent wakes via `poll`, reports per-unit progress, and prints stderr
   in exact input order. */
static int _run_workers(Translation &t, Array inputs) {
  int jobs = t.request.jobs;
  if (jobs > t.total) jobs = t.total;
  if (t.request.verbose) $progress.main_workers_started(jobs, t.total);
  _init_workers(t, inputs, jobs);
  void (*previous_sigpipe)(int) = signal(SIGPIPE, SIG_IGN);
  struct sigaction term, interrupt;
  _forward_stop_signal(SIGTERM, &term);
  _forward_stop_signal(SIGINT, &interrupt);
  _poll_workers(_workers, previous_sigpipe);
  for (int s = 0; s < jobs; s++)
    if (_workers.slots[s].pid > 0) _stop_slot(_workers, s);
  _show(_workers);
  sigaction(SIGTERM, &term, NULL);
  sigaction(SIGINT, &interrupt, NULL);
  signal(SIGPIPE, previous_sigpipe);
  return _free_workers(_workers);
}

static void _init_workers(Translation &t, Array inputs, int jobs) {
  _workers = (Workers) {
    .t = &t, .inputs = inputs, .slots = xcalloc(jobs, sizeof(WorkerSlot)),
    .fds = xcalloc(jobs, sizeof(struct pollfd)),
    .poll_slots = xcalloc(jobs, sizeof(int)),
    .output = xcalloc(t.total, sizeof(Block)),
    .completed = xcalloc(t.total, sizeof(char)), .capacity = jobs};
  for (int s = 0; s < jobs; s++)
    _workers.slots[s] = (WorkerSlot) {.req_fd = -1, .rep_fd = -1, .unit = -1};
}

static void _poll_workers(Workers &w, void (*sigpipe_handler)(int)) {
  for (int s = 0; s < w.capacity; s++) {
    if (!_spawn_slot(w, s, sigpipe_handler)) {
      $report.main_worker_start_failed();
      break;
    }
    _dispatch_next(w, s, sigpipe_handler);
  }
  if (!w.live) w.failed += w.t.total - w.done;
  while (w.done < w.t.total && w.live > 0) {
    int nfds = _build_poll_fds(w);
    if (!nfds) break;
    int ready = poll(w.fds, (nfds_t) nfds, -1);
    if (ready < 0 && errno == EINTR) continue;
    if (ready <= 0) break;
    for (int i = 0; i < nfds; i++)
      if (w.fds[i].revents & (POLLIN | POLLHUP | POLLERR | POLLNVAL))
        _collect_reply(w, w.poll_slots[i], sigpipe_handler);
    _show(w);
  }
}

static int _free_workers(Workers &w) {
  for (int i = 0; i < w.t.total; i++)
    if (w.output[i]) w.output[i].free();
  xfree(w.completed);
  xfree(w.output);
  xfree(w.poll_slots);
  xfree(w.fds);
  xfree(w.slots);
  return w.failed;
}

// stop signals

/* Routes `number` through `_forward_stop` unless this process ignores it.
   `previous` receives the action to restore. */
static void _forward_stop_signal(int number, struct sigaction *previous) {
  struct sigaction forward = {.sa_handler = _forward_stop};
  sigaction(number, NULL, previous);
  if (previous->sa_handler != SIG_IGN) sigaction(number, &forward, NULL);
}

/* Sends TERM or INT on to each live worker, then stops this process as the
   signal's default action does. */
static void _forward_stop(int number) {
  for (int slot = 0; slot < _workers.capacity; slot++)
    if (_workers.slots[slot].pid > 0)
      kill((pid_t) _workers.slots[slot].pid, number);
  signal(number, SIG_DFL);
  kill(getpid(), number);
}

// worker lifecycle

static int _open_cloexec_pipe(int fds[2]) {
  if (pipe(fds)) return 0;
  fcntl(fds[0], F_SETFD, FD_CLOEXEC);
  fcntl(fds[1], F_SETFD, FD_CLOEXEC);
  return 1;
}

static int _open_slot_io(int req[2], int rep[2], File &capture) {
  if (!_open_cloexec_pipe(req)) return 0;
  if (!_open_cloexec_pipe(rep)) {
    close(req[0]); close(req[1]);
    return 0;
  }
  capture = tmpfile();
  if (!capture) {
    close(req[0]); close(req[1]); close(rep[0]); close(rep[1]);
    return 0;
  }
  fcntl(capture.fileno(), F_SETFD, FD_CLOEXEC);
  return 1;
}

/* Starts one persistent worker in `slot_index`. Stop signals wait until the
   parent records the worker pid so a forwarded stop reaches every worker. */
static int _spawn_slot(
  Workers &w, int slot_index, void (*sigpipe_handler)(int)) {
  int req[2] = {-1, -1}, rep[2] = {-1, -1};
  File capture = NULL;
  if (!_open_slot_io(req, rep, capture)) return 0;
  sigset_t unblocked = _block_stop_signals();
  long pid = _fork_worker();
  if (!pid) {
    int count = w.capacity;
    w.capacity = 0;
    signal(SIGPIPE, sigpipe_handler);
    sigprocmask(SIG_SETMASK, &unblocked, NULL);
    _close_other_slots(w, count);
    close(req[1]); close(rep[0]);
    dup2(capture.fileno(), STDERR_FILENO);
    capture.close();
    _worker_loop((*w.t), w.inputs, req[0], rep[1]);
  }
  if (pid > 0) {
    w.slots[slot_index] = (WorkerSlot) {
      .pid = pid, .req_fd = req[1], .rep_fd = rep[0], .unit = -1,
      .capture = capture, .stderr_pos = 0};
    w.live++;
  }
  sigprocmask(SIG_SETMASK, &unblocked, NULL);
  close(req[0]); close(rep[1]);
  if (pid > 0) return 1;
  close(req[1]); close(rep[0]);
  capture.close();
  return 0;
}

/* Closes parent-owned pipes and capture files inherited from earlier slots. */
static void _close_other_slots(Workers &w, int count) {
  for (int i = 0; i < count; i++) {
    if (w.slots[i].req_fd >= 0) close(w.slots[i].req_fd);
    if (w.slots[i].rep_fd >= 0) close(w.slots[i].rep_fd);
    if (w.slots[i].capture) w.slots[i].capture.close();
  }
}

/* Forks a worker that continues the current program with inherited state.
   Returns zero in the child, its PID in the parent, or -1 on fork failure.
   The call attempts to flush all process streams before the fork so
   successfully flushed bytes cannot be written by both processes. Flush
   failure is ignored. The child must leave through `_exit_worker`. */
static long _fork_worker(void) {
  fflush(NULL);
  pid_t pid = fork();
  return pid < 0 ? -1 : (long) pid;
}

static void _worker_loop(
  Translation &t, Array inputs, int req_fd, int rep_fd) {
  int index = -1;
  while (_read_exact(req_fd, &index, sizeof index) && index >= 0) {
    int status = _translate(t, inputs[index]);
    fflush(stdout);
    fflush(stderr);
    WorkerReply reply = {.unit = index, .status = status};
    if (!_write_exact(rep_fd, &reply, sizeof reply)) break;
  }
  Compiler.stop_meta_helper();
  close(req_fd);
  close(rep_fd);
  _exit_worker(0);
}

/* Attempts to flush process streams and terminates a worker with `status`.
   Flush failure is ignored. This function does not return and does not run
   `atexit` handlers. Those belong to the parent process and would close its
   log and process-lifetime `Scope`s twice. */
static void _exit_worker(int status) {
  fflush(NULL);
  _exit(status);
}

static int _write_exact(int fd, const void *buf, size_t size) {
  const char *p = buf;
  while (size) {
    ssize_t n = write(fd, p, size);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return 0;
    p += n;
    size -= (size_t) n;
  }
  return 1;
}

static int _read_exact(int fd, void *buf, size_t size) {
  char *p = buf;
  while (size) {
    ssize_t n = read(fd, p, size);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return 0;
    p += n;
    size -= (size_t) n;
  }
  return 1;
}

static int _build_poll_fds(Workers &w) {
  int nfds = 0;
  for (int s = 0; s < w.capacity; s++)
    if (w.slots[s].unit >= 0 && w.slots[s].rep_fd >= 0) {
      w.fds[nfds] =
        (struct pollfd) {.fd = w.slots[s].rep_fd, .events = POLLIN};
      w.poll_slots[nfds] = s;
      nfds++;
    }
  return nfds;
}

static void _dispatch_next(
  Workers &w, int slot_index, void (*sigpipe_handler)(int)) {
  int index = w.next++;
  if (w.t.progress) w.t.progress(w.t.context, w.inputs[index], 0);
  w.slots[slot_index].unit = index;
  if (!_write_exact(w.slots[slot_index].req_fd, &index, sizeof index))
    _abort_slot(w, slot_index, sigpipe_handler);
}

/* Reads one worker reply, claims its unit's stderr, dispatches the next
   unit or retires the worker, and recovers if the worker exited early. */
static void _collect_reply(
  Workers &w, int slot_index, void (*sigpipe_handler)(int)) {
  WorkerSlot *slot = &w.slots[slot_index];
  WorkerReply reply;
  if (!_read_exact(slot.rep_fd, &reply, sizeof reply)) {
    _abort_slot(w, slot_index, sigpipe_handler);
    return;
  }
  Block output = _read_capture(*slot);
  slot.unit = -1;
  _finish_unit(w, reply.unit, reply.status, output);
  if (w.next < w.t.total) _dispatch_next(w, slot_index, sigpipe_handler);
  else _stop_slot(w, slot_index);
}

/* Reaps a worker that exited without replying, records its unit as failed,
   and respawns a replacement when undispatched units remain. */
static void _abort_slot(
  Workers &w, int slot_index, void (*sigpipe_handler)(int)) {
  WorkerSlot *slot = &w.slots[slot_index];
  int index = slot.unit, status = _reap_slot(w, slot_index);
  Block output = _read_capture(*slot);
  _close_slot_io(*slot);
  _finish_unit(w, index, status ? status : 1, output);
  if (w.next < w.t.total) {
    if (_spawn_slot(w, slot_index, sigpipe_handler))
      _dispatch_next(w, slot_index, sigpipe_handler);
    else if (!w.live) {
      $report.main_worker_start_failed();
      w.failed += w.t.total - w.done;
    }
  }
}

/* Sends `-1` to retire an idle worker, closes its handles, and reaps it. */
static void _stop_slot(Workers &w, int slot_index) {
  WorkerSlot *slot = &w.slots[slot_index];
  int stop = -1;
  if (slot.req_fd >= 0) (void) _write_exact(slot.req_fd, &stop, sizeof stop);
  _close_slot_io(*slot);
  (void) _reap_slot(w, slot_index);
}

static int _reap_slot(Workers &w, int slot_index) {
  WorkerSlot *slot = &w.slots[slot_index];
  long pid = slot.pid;
  if (pid <= 0) return 0;
  int raw = 0, sig = 0;
  pid_t waited;
  do waited = waitpid((pid_t) pid, &raw, 0);
  while (waited < 0 && errno == EINTR);
  sigset_t unblocked = _block_stop_signals();
  slot.pid = 0;
  w.live--;
  sigprocmask(SIG_SETMASK, &unblocked, NULL);
  return waited < 0 ? 1 : Job.decode_wait_status(raw, sig);
}

static void _close_slot_io(WorkerSlot &slot) {
  if (slot.req_fd >= 0) close(slot.req_fd);
  if (slot.rep_fd >= 0) close(slot.rep_fd);
  if (slot.capture) slot.capture.close();
  slot.req_fd = slot.rep_fd = slot.unit = -1;
  slot.capture = NULL;
  slot.stderr_pos = 0;
}

/* Reads bytes written to `slot.capture` since `slot.stderr_pos` without
   moving the open file description's write offset shared with the worker. */
static Block _read_capture(WorkerSlot &slot) {
  Block output = Block.new(sizeof(char));
  if (!slot.capture) return output;
  int fd = slot.capture.fileno();
  char chunk[8192];
  for (;;) {
    ssize_t n = pread(fd, chunk, sizeof chunk, slot.stderr_pos);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) break;
    output.append(chunk, (size_t) n);
    slot.stderr_pos += n;
  }
  return output;
}

static void _finish_unit(Workers &w, int index, int status, Block output) {
  if (status) w.failed++;
  w.output[index] = output;
  w.completed[index] = 1;
  w.done++;
  if (w.t.progress && !status) w.t.progress(w.t.context, w.inputs[index], 1);
  if (!w.t.progress) report_progress(<translate>, w.done, w.t.total, NULL);
}

/* Blocks TERM and INT and returns the mask that unblocks them again. */
static sigset_t _block_stop_signals(void) {
  sigset_t stops, previous;
  sigemptyset(&stops);
  sigaddset(&stops, SIGTERM);
  sigaddset(&stops, SIGINT);
  sigprocmask(SIG_BLOCK, &stops, &previous);
  return previous;
}

/* Prints each ended unit's captured standard error once every earlier unit
   has printed its own. */
static void _show(Workers &w) {
  while (w.shown < w.t.total && w.completed[w.shown]) {
    auto Block output = w.output[w.shown];
    w.output[w.shown] = NULL;
    w.shown++;
    if (output == NULL || !output.length) continue;
    report_suspend();
    File.write_all(stderr, output.bytes, output.length);
  }
}

static int _translate_serial(Translation &t) {
  int done = 0;
  foreach (String input in t.request.inputs) {
    if (t.progress) t.progress(t.context, input, 0);
    else report_progress(<translate>, done, t.total, input);
    if (_translate(t, input)) return 1;
    done++;
    if (t.progress) t.progress(t.context, input, 1);
    else report_progress(<translate>, done, t.total, input);
  }
  return 0;
}

static int _translate(Translation &t, String input) =>
  _translate_unit(
    t.frontend, input, _output_dir(t, input),
    t.staged_dirs ? t.staged_dirs[input].str() : NULL);

// translating a unit

/* Compile one translation unit through the pipeline. Returns 0 on success
   and 1 on failure so persistent workers can continue to later units. An
   inspection prints its stage and returns 0. */
static int _translate_unit(
  Frontend frontend, String filename, String output_dir, Path staged) {
  CliRequest request = frontend.request;
  Symbol dump = request.dump;
  ParsedUnit unit;
  int started = frontend.start(filename, unit);
  defer unit.close();
  Compiler c = unit.compiler;
  if (!started) return _fail(c);
  c.own_diagnostics();
  c.dump_expansions = dump == <expansions>;
  int collected = unit.collect(frontend);
  _report_diagnostics(c);
  if (!collected) return 1;
  if (dump == <tokens>) {
    c.dump_tokens();
    return 0;
  }
  if (_inspect_collected(unit, dump)) return 0;
  if (!unit.parse()) return _fail(c);
  if (_inspect_parsed(unit, filename, dump)) return 0;
  List ast = NULL;
  with (c.recovery_depth = c.recovery_depth + 1) {
    try {
      ast = c.transform(c.generate_protocol_adapters(unit.ast));
      if (c.error_count()) return _fail(c);
      if (_inspect_transformed(c, ast, dump)) return 0;
      c.write_generated_code(ast, output_dir, staged);
    }
    catch %(malformed *): return _fail(c);
  }
  if (c.error_count()) return _fail(c);
  if (!c.write_depfile(request, filename, output_dir, staged)) return 1;
  // A unit that reaches here has no errors, so any diagnostic is a warning.
  return request.fatal_warnings && c.diagnostics() ? 1 : 0;
}

/* Each inspection prints one stage's view of the unit and returns 1 when
   `dump` selects it. A unit collected with `--no-cpp` has no preprocessor
   output to print. */
static int _inspect_collected(ParsedUnit &unit, Symbol dump) {
  Compiler cpp = unit.preprocessor;
  String text = unit.preprocessor_output;
  switch (dump) {
    case <dump-cpp>:   if (text) printf("%s", text); break;
    case <cpp-tokens>: if (cpp) cpp.dump_tokens(); break;
    case <dump-csym>:  if (cpp) cpp.dump_symbol_table(unit.globals); break;
    default:           return 0;
  }
  return 1;
}

static int _inspect_parsed(ParsedUnit &unit, String filename, Symbol dump) {
  Compiler c = unit.compiler;
  switch (dump) {
    case <expansions>: break;
    case <dump-cache>: c.dump_cache(); break;
    case <symbols>:    c.dump_symbol_table(c.sym.current_symbols()); break;
    case <dump-ast>:   Ast.print_dump(unit.ast); break;
    case <conform>:    _print_conformance(c, filename, unit.globals); break;
    default:           return 0;
  }
  return 1;
}

static void _print_conformance(Compiler c, String filename, Map globals) {
  printf("(unit %s)\n", filename);
  c.dump_conformance(globals);
}

static int _fail(Compiler c) {
  _report_diagnostics(c);
  return 1;
}

// Emit collected diagnostics when the compiler has not already logged them.
static void _report_diagnostics(Compiler c) {
  if (c.diagnostics.printer) return;
  List entries = c.diagnostics();
  if (entries) report_suspend();
  foreach (List entry in entries) c.print_diagnostic(entry);
}

static int _inspect_transformed(Compiler c, List ast, Symbol dump) {
  switch (dump) {
    case <transforms>: Ast.print_dump(ast); break;
    case <dump-defs>:  c.dump_definitions(ast); break;
    case <dump-code>:
      puts(c.code_pretty_string(c.emit(ast, NULL), NULL)); break;
    default:           return 0;
  }
  return 1;
}

/* Where one unit's generated C, header, and depfile are written. A build
   gives each unit its own directory so units sharing an output stem cannot
   collide; `x2c translate` writes them all to the shared `--out-dir`. */
static String _output_dir(Translation &t, String input) {
  if (!t.unit_dirs) return t.request.out_dir;
  return t.unit_dirs[input];
}

static void _report(Translation &t, unsigned long started_at) {
  if (!report_receipts()) return;
  String out_dir = t.request.out_dir;
  unsigned long long bytes = 0;
  foreach (String input in t.request.inputs) {
    String stem = Path.stem(input);
    bytes += Path.regular_bytes(%"$out_dir/$stem.c");
    bytes += Path.regular_bytes(%"$out_dir/$stem.h");
  }
  String duration = report_duration(report_now_us() - started_at);
  int n = t.total;
  String noun = n == 1 ? "file" : "files";
  $progress.main_translated(n, noun, out_dir, duration);
  report_generated(n, bytes);
}
