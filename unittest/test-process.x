/*  test-process.x -- unit tests for commands, pipelines, and jobs */

#include "path.x"
#include "process.x"
#include "test-support.x"
#include "test.x"
#include "test-macros.x"
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>

static void process_arguments_stay_whole(void) {
  $test.scoped();
  String spaced = "two  words", dashed = "-n", empty = "";
  EXPECT_STR_EQ(%(printf "%s|" $spaced $dashed $empty q).job().output(),
                "two  words|-n||q|");
}

static void process_job_runs_once(void) {
  $test.scoped();
  Path dir = Path.temp_dir(), log = dir.join("log");
  try {
    Job job = %(sh -c "echo run >> \$1; echo out; echo err >&2" sh $log)
      .job().options(stderr: <capture>);
    EXPECT_FALSE(job.started);
    EXPECT_INT_EQ(job.status(), 0);
    EXPECT_STR_EQ(job.output(), "out\n");
    EXPECT_LIST_EQ(job.lines(), %("out"));
    EXPECT_STR_EQ(job.errors(), "err\n");
    EXPECT_TRUE(job.check() == job);
    EXPECT_TRUE(job.start() == job);
    EXPECT_INT_EQ(job.status(), 0);
    EXPECT_STR_EQ(log.read_text(), "run\n");
  }
  finally dir.remove_tree();
}

static void process_status_reports_exit_and_signal(void) {
  $test.scoped();
  EXPECT_INT_EQ(%(true).job().status(), 0);
  EXPECT_INT_EQ(%(sh -c "exit 7").job().status(), 7);
  EXPECT_INT_EQ(%(sh -c $("kill -TERM $$")).job().status(), 128 + SIGTERM);
}

static void process_status_and_errors_never_raise(void) {
  $test.scoped();
  Job job = %(sh -c "echo out; echo err >&2; exit 3").job()
    .options(stderr: <capture>);
  EXPECT_STR_EQ(job.errors(), "err\n");
  EXPECT_INT_EQ(job.status(), 3);
  EXPECT_NULL(%(sh -c "exit 2").job().errors());
}

static void process_run_raises_command_failure(void) {
  $test.scoped();
  %(true).job().run();
  int caught = 0;
  try %(sh -c "exit 3").job().run();
  catch %(cmd-fail *detail): {
    caught++;
    EXPECT_STR_EQ(detail.repr(),
                  "((command (sh -c \"exit 3\")) (status 3))");
  }
  EXPECT_INT_EQ(caught, 1);
}

static void process_failure_detail_carries_captures(void) {
  $test.scoped();
  int caught = 0;
  try %(sh -c "echo out; exit 5").job().output();
  catch %(cmd-fail *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<command>).repr(),
                  "(sh -c \"echo out; exit 5\")");
    EXPECT_STR_EQ(detail.assoc(<output>).string(), "out\n");
    EXPECT_TRUE(detail.assoc(<errors>) is void);
  }
  try %(sh -c "echo out; echo err >&2; exit 5").job()
    .options(stderr: <capture>).lines();
  catch %(cmd-fail *detail): {
    caught++;
    EXPECT_INT_EQ(detail.assoc(<status>).integer(), 5);
    EXPECT_STR_EQ(detail.assoc(<output>).string(), "out\n");
    EXPECT_STR_EQ(detail.assoc(<errors>).string(), "err\n");
  }
  try %(sh -c "echo err >&2; exit 5").job()
    .options(stdout: <inherit>, stderr: <capture>).check();
  catch %(cmd-fail *detail): {
    caught++;
    EXPECT_TRUE(detail.assoc(<output>) is void);
    EXPECT_STR_EQ(detail.assoc(<errors>).string(), "err\n");
  }
  EXPECT_INT_EQ(caught, 3);
}

static void process_output_and_lines_capture_stdout(void) {
  $test.scoped();
  EXPECT_STR_EQ(%(printf "a\nb\n").job().output(), "a\nb\n");
  EXPECT_LIST_EQ(%(printf "a\nb\n").job().lines(), %("a" "b"));
  EXPECT_NULL(%(true).job().output());
  int caught = 0;
  try %(sh -c "echo partial; exit 2").job().output();
  catch %(cmd-fail *): caught++;
  try %(sh -c "echo partial; exit 2").job().lines();
  catch %(cmd-fail *): caught++;
  EXPECT_INT_EQ(caught, 2);
}

static void process_live_passes_output_through(void) {
  $test.scoped();
  Path dir = Path.temp_dir(), log = dir.join("stdout");
  try {
    int fd = open(log, O_WRONLY | O_CREAT, 0600);
    if (!EXPECT_TRUE(fd >= 0)) return;
    int saved = dup(STDOUT_FILENO);
    fflush(stdout);
    dup2(fd, STDOUT_FILENO);
    close(fd);
    Job captured = %(echo captured);
    Job live = %(echo live).job().live();
    try {
      EXPECT_STR_EQ(captured.output(), "captured\n");
      EXPECT_NULL(live.output());
      EXPECT_NULL(live.lines());
    }
    finally {
      fflush(stdout);
      dup2(saved, STDOUT_FILENO);
      close(saved);
    }
    EXPECT_STR_EQ(log.read_text(), "live\n");
  }
  finally dir.remove_tree();
}

static void process_pipelines_join_stages(void) {
  $test.scoped();
  EXPECT_STR_EQ(%(printf "b\na\nb\n").job().pipe(%(sort), %(uniq))
                  .output(),
                "a\nb\n");
  EXPECT_STR_EQ(%(printf "x\ny\n").job().pipe(%(wc -l)).output()
                  .strip(" \n"),
                "2");
  Job three = %(printf "c\n").job().pipe(%(cat), %(tr c d));
  EXPECT_INT_EQ(three.stages.len(), 3);
  EXPECT_STR_EQ(three.output(), "d\n");
  int caught = 0;
  try %(false).job().pipe(%(cat)).check();
  catch %(cmd-fail *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<command>).repr(), "((false) (cat))");
  }
  EXPECT_INT_EQ(caught, 1);
}

static void process_nested_pipelines_compose_with_pipe(void) {
  $test.scoped();
  EXPECT_STR_EQ(%((printf "b\na\nb\n") (sort) (uniq)).job().output(),
                "a\nb\n");
  Job nested = %((printf "c\n") (cat)).job().pipe(%(tr c d));
  EXPECT_INT_EQ(nested.stages.len(), 3);
  EXPECT_STR_EQ(nested.output(), "d\n");
  Job appended = %(printf "e\n").job().pipe(%((cat) (tr e f)));
  EXPECT_INT_EQ(appended.stages.len(), 3);
  EXPECT_STR_EQ(appended.output(), "f\n");

  List commands = %((cat) (tr c d));
  Job spliced = %(printf "c\n").job().pipe(@commands);
  EXPECT_PTR_EQ(spliced.pipe(), spliced);
  EXPECT_FALSE(spliced.started);
  EXPECT_INT_EQ(spliced.stages.len(), 3);
  EXPECT_STR_EQ(spliced.output(), "d\n");
  EXPECT_INT_EQ(%((sh -c "exit 4") (cat)).job().status(), 4);
  EXPECT_INT_EQ(%((sh -c "exit 4") (sh -c "cat; exit 5")).job().status(), 5);
  EXPECT_INT_EQ(%((false) (true)).job().status(), 1);
  int caught = 0;
  try %((false) (cat)).job().check();
  catch %(cmd-fail *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<command>).repr(), "((false) (cat))");
  }
  EXPECT_INT_EQ(caught, 1);
  EXPECT_STR_EQ(%((sh -c "pwd; echo one >&2") (sh -c "cat; echo two >&2"))
                  .job().options(dir: "/", input: "in\n", stderr: <stdout>)
                  .output(),
                "/\none\ntwo\n");
  Job logged = %((sh -c "cat; echo one >&2") (sh -c "cat; echo two >&2"))
    .job().options(input: "in\n", stderr: <capture>);
  EXPECT_STR_EQ(logged.output(), "in\n");
  EXPECT_TRUE(logged.errors() == "one\ntwo\n" ||
              logged.errors() == "two\none\n");
}

static void process_pipeline_status_is_last_failure(void) {
  $test.scoped();
  EXPECT_INT_EQ(%(sh -c "exit 4").job().pipe(%(cat)).status(), 4);
  EXPECT_INT_EQ(%(sh -c "exit 4").job().pipe(%(sh -c "cat; exit 5"))
                  .status(),
                5);
  EXPECT_INT_EQ(%(false).job().pipe(%(true)).status(), 1);
}

static void process_options_route_streams(void) {
  $test.scoped();
  Map options = {input: "quiet", stderr: <capture>};
  Job overridden = %(tr a-z A-Z).job().options(@options, input: "loud");
  EXPECT_PTR_EQ(overridden.options(), overridden);
  EXPECT_STR_EQ(overridden.output(), "LOUD");
  EXPECT_STR_EQ(options[<input>].string(), "quiet");
  EXPECT_STR_EQ(%(tr a-z A-Z).job().options(input: "shout").output(),
                "SHOUT");
  EXPECT_STR_EQ(%(pwd).job().options(dir: "/").output(), "/\n");
  EXPECT_STR_EQ(%(sh -c "echo \$X2C_PROCESS_TEST").job()
                  .options(env: {X2C_PROCESS_TEST: "set"}).output(),
                "set\n");
  EXPECT_STR_EQ(%(sh -c "echo out; echo err >&2").job()
                  .options(stderr: <stdout>).output(),
                "out\nerr\n");
  Job job = %(sh -c "echo err >&2; exit 6").job()
    .options(stderr: <capture>).start();
  EXPECT_INT_EQ(job.status(), 6);
  EXPECT_STR_EQ(job.errors(), "err\n");
}

static void process_options_write_files_and_merge(void) {
  $test.scoped();
  Path dir = Path.temp_dir(), output = dir.join("stdout");
  try {
    %(printf hello).job().options(stdout: output).check();
    EXPECT_STR_EQ(output.read_text(), "hello");
    Job job = %(pwd).job().options(dir: "/", stdout: output)
      .options(input: "x").live().options(stdout: <capture>);
    EXPECT_STR_EQ(job.output(), "/\n");
    EXPECT_STR_EQ(%(pwd).job().options(dir: "/").pipe(%(cat)).output(),
                  "/\n");
  }
  finally dir.remove_tree();
}

static void process_changes_after_start_raise(void) {
  $test.scoped();
  Job job = %(true);
  job.status();
  int caught = 0;
  try job.options(dir: "/");
  catch %(bad-arg *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<operation>).string(), "Job.options");
  }
  try job.pipe(%(cat));
  catch %(bad-arg *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<operation>).string(), "Job.pipe");
  }
  try job.live();
  catch %(bad-arg *): caught++;
  try job.run();
  catch %(bad-arg *): caught++;
  try %(true).job().options(cwd: "/");
  catch %(bad-arg *detail): {
    caught++;
    EXPECT_TRUE(detail.assoc(<option>).symbol() == <cwd>);
  }
  EXPECT_INT_EQ(caught, 5);
}

static void process_live_names_itself(void) {
  $test.scoped();
  Job job = %(true);
  job.run();
  String raised = NULL;
  $record_raise(raised, job.live());
  EXPECT_STR_EQ(raised, "bad-arg Job.live; ");
}

/* The result accessors report the Job.start they reach first, and run
   reports Job.live. */
static void process_null_job_contract(void) {
  $test.scoped();
  Job job = NULL;
  Array pending = [];
  pending.push(NULL);
  String raised = NULL;
  $record_raise(raised, job.pipe(%(cat)));
  $record_raise(raised, job.options(dir: "/"));
  $record_raise(raised, job.live());
  $record_raise(raised, job.run());
  $record_raise(raised, job.start());
  $record_raise(raised, job.status());
  $record_raise(raised, job.check());
  $record_raise(raised, job.output());
  $record_raise(raised, job.lines());
  $record_raise(raised, job.errors());
  $record_raise(raised, job.kill(SIGTERM));
  $record_raise(raised, job.ready());
  $record_raise(raised, Job.wait_any(pending));
  $record_raise(raised, job.cleanup());
  EXPECT_STR_EQ(
    raised,
    "bad-arg Job.pipe; bad-arg Job.options; bad-arg Job.live; "
    "bad-arg Job.live; bad-arg Job.start; bad-arg Job.start; "
    "bad-arg Job.start; bad-arg Job.start; bad-arg Job.start; "
    "bad-arg Job.start; bad-arg Job.kill; bad-arg Job.ready; "
    "bad-arg Job.wait_any; ");
}

static void process_start_failures_raise(void) {
  $test.scoped();
  int caught = 0;
  try %(x2c-process-test-missing-program).job().run();
  catch %(not-found *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<program>).string(),
                  "x2c-process-test-missing-program");
    EXPECT_INT_EQ(detail.assoc(<"errno">).integer(), ENOENT);
  }
  try %(pwd).job().options(dir: "/x2c-process-test-missing").run();
  catch %(not-found *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<path>).string(), "/x2c-process-test-missing");
  }
  try %(sleep 30).job().pipe(%(x2c-process-test-missing-program)).run();
  catch %(not-found *): caught++;
  Job empty = %();
  try empty.start();
  catch %(bad-arg *): caught++;
  EXPECT_INT_EQ(empty.status(), 127);
  EXPECT_INT_EQ(caught, 4);

  int before = dup(STDERR_FILENO);
  close(before);
  for (int i = 0; i < 64; i++) {
    try %(pwd).job().options(stderr: <capture>, dir: "/x2c-missing")
      .output();
    catch %(not-found *): caught++;
  }
  int after = dup(STDERR_FILENO);
  close(after);
  EXPECT_INT_EQ(caught, 68);
  EXPECT_INT_EQ(after, before);
}

static int _open_descriptors(void) {
  int count = 0;
  for (int fd = 0; fd < 1024; fd++) count += fcntl(fd, F_GETFD) != -1;
  return count;
}

static void process_empty_input_is_empty_stdin(void) {
  $test.scoped();
  int saved = dup(STDIN_FILENO), link[2];
  if (!EXPECT_INT_EQ(pipe(link), 0)) return;
  EXPECT_INT_EQ(write(link[1], "parent\n", 7), 7);
  close(link[1]);
  dup2(link[0], STDIN_FILENO);
  close(link[0]);
  String output = "unset";
  try output = %(cat).job().options(input: "").output();
  finally {
    dup2(saved, STDIN_FILENO);
    close(saved);
  }
  EXPECT_NULL(output);
}

static void process_nul_capture_keeps_the_record(void) {
  $test.scoped();
  int before = _open_descriptors();
  Job job = %(sh -c "printf 'a\\000b'; printf 'c\\000d' >&2").job()
    .options(stderr: <capture>);
  EXPECT_INT_EQ(job.status(), 0);
  EXPECT_INT_EQ(job.status(), 0);
  int caught = 0;
  try job.output();
  catch %(bad-arg *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<operation>).string(), "Job.output");
  }
  try job.lines();
  catch %(bad-arg *): caught++;
  try job.errors();
  catch %(bad-arg *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<operation>).string(), "Job.errors");
  }
  EXPECT_INT_EQ(caught, 3);
  EXPECT_INT_EQ(_open_descriptors(), before);
}

static void process_failed_starts_close_descriptors(void) {
  $test.scoped();
  int before = _open_descriptors(), caught = 0;
  for (int i = 0; i < 16; i++) {
    try %(cat).job().options(input: "x", stdout: "/x2c-missing/out")
      .check();
    catch %(io-fail *): caught++;
    try %(cat).job().options(input: "x", stderr: "/x2c-missing/err")
      .output();
    catch %(io-fail *): caught++;
  }
  EXPECT_INT_EQ(caught, 32);
  EXPECT_INT_EQ(_open_descriptors(), before);
}

/* A middle stage that cannot spawn leaves its pipe behind unless both ends
   are released on the transfer, and the count grew by one per attempt. */
static void process_failed_pipeline_closes_both_pipe_ends(void) {
  $test.scoped();
  int before = _open_descriptors(), caught = 0;
  for (int i = 0; i < 8; i++) {
    try %((echo hi) (x2c-missing-program) (cat)).job().status();
    catch %(not-found *): caught++;
    catch %(io-fail *): caught++;
  }
  EXPECT_INT_EQ(caught, 8);
  EXPECT_INT_EQ(_open_descriptors(), before);
}

static void process_child_stdio_without_parent_stdio(void) {
  $test.scoped();
  int saved[3];
  fflush(NULL);
  for (int fd = 0; fd < 3; fd++) saved[fd] = fcntl(fd, F_DUPFD, 3);
  for (int fd = 0; fd < 3; fd++) close(fd);
  String output = NULL, errors = NULL, merged = NULL;
  try {
    output = %(cat).job().options(input: "in").output();
    errors = %(sh -c "echo err >&2").job().options(stderr: <capture>)
      .errors();
    merged = %(sh -c "cat; echo err >&2").job()
      .options(input: "in\n", stderr: <stdout>).output();
  }
  finally {
    for (int fd = 0; fd < 3; fd++) {
      dup2(saved[fd], fd);
      close(saved[fd]);
    }
  }
  EXPECT_STR_EQ(output, "in");
  EXPECT_STR_EQ(errors, "err\n");
  EXPECT_STR_EQ(merged, "in\nerr\n");
}

static void process_cleanup_kills_a_job_ignoring_term(void) {
  $test.scoped();
  long pid = 0;
  time_t start = time(NULL);
  {
    Job stubborn = auto %(sh -c "trap '' TERM; exec sleep 30").job()
                           .start();
    pid = stubborn.pids[0];
    usleep(100000);
  }
  EXPECT_TRUE(time(NULL) - start < 5);
  EXPECT_TRUE(pid > 0 && kill((pid_t) pid, 0) != 0);
}

/* A job's Scope terminates and reaps it only while it is still running. */
static void process_scope_end_reaps_an_abandoned_job(void) {
  $test.scoped();
  long pid = 0;
  time_t start = time(NULL);
  Scope.open();
  Job abandoned = %(sleep 30).job()
    .options(stderr: <capture>).start();
  pid = abandoned.pids[0];
  int output_fd = fileno(abandoned.output_file);
  int errors_fd = fileno(abandoned.errors_file);
  Job done = %(true).job().start();
  EXPECT_INT_EQ(done.status(), 0);
  Job cleaned = %(sleep 30).job().start();
  cleaned.cleanup();
  EXPECT_INT_EQ(cleaned.status(), 128 + SIGTERM);
  cleaned.cleanup();
  %(sleep 30).job();
  Scope.close();
  EXPECT_TRUE(fcntl(output_fd, F_GETFD) == -1 && errno == EBADF);
  EXPECT_TRUE(fcntl(errors_fd, F_GETFD) == -1 && errno == EBADF);
  EXPECT_TRUE(time(NULL) - start < 5);
  EXPECT_TRUE(pid > 0 && kill((pid_t) pid, 0) == -1 && errno == ESRCH);
}

static void process_capture_transfer_clears_owned_field(void) {
  $test.scoped();
  Scope.open();
  Job job = %(true).job().options(stderr: <capture>).start();
  job.output_file.close();
  job.output_file = fopen("/dev/null", "w");
  int output_fd = fileno(job.output_file);
  int errors_fd = fileno(job.errors_file), caught = 0;
  try job.status();
  catch %(io-fail *): caught++;
  EXPECT_INT_EQ(caught, 1);
  EXPECT_NULL(job.output_file);
  EXPECT_TRUE(fcntl(output_fd, F_GETFD) == -1 && errno == EBADF);
  EXPECT_TRUE(fcntl(errors_fd, F_GETFD) != -1);
  Scope.close();
  EXPECT_TRUE(fcntl(errors_fd, F_GETFD) == -1 && errno == EBADF);
}

static void process_jobs_wait_kill_and_clean_up(void) {
  $test.scoped();
  Array jobs = [];
  for (int i = 3; i >= 1; i--)
    jobs.push(%(sh -c $(%"exit $i")).job().start());
  // When all jobs have finished, wait_any removes them in array order.
  foreach (Job job in jobs) job.status();
  for (int i = 3; i >= 1; i--) {
    EXPECT_INT_EQ(Job.wait_any(jobs).status(), i);
    EXPECT_INT_EQ(jobs.len(), i - 1);
  }
  EXPECT_NULL(Job.wait_any(jobs));
  jobs.push(%(true).job());
  int caught = 0;
  try Job.wait_any(jobs);
  catch %(bad-arg *detail): {
    caught++;
    EXPECT_STR_EQ(detail.assoc(<operation>).string(), "Job.wait_any");
  }
  EXPECT_INT_EQ(caught, 1);
  EXPECT_INT_EQ(jobs.len(), 1);
  jobs.pop();

  // Keep the first job pending until we kill it, even if the caller pauses.
  Job killed = %(sh -c $("kill -STOP $$"));
  EXPECT_FALSE(killed.ready());
  killed.start();
  EXPECT_FALSE(killed.ready());
  jobs.push(killed);
  jobs.push(%(true).job().start());
  EXPECT_INT_EQ(Job.wait_any(jobs).status(), 0);
  killed.kill(SIGKILL);
  EXPECT_TRUE(Job.wait_any(jobs) == killed);
  EXPECT_INT_EQ(killed.status(), 128 + SIGKILL);
  EXPECT_TRUE(killed.ready());

  long pid = 0;
  {
    Job sleeper = auto %(sleep 30).job().start();
    pid = sleeper.pids[0];
  }
  EXPECT_TRUE(pid > 0 && kill((pid_t) pid, 0) != 0);

  pid = 0;
  try {
    Job sleeper = auto %(sleep 30).job().start();
    pid = sleeper.pids[0];
    raise %(bad-state (operation "test"));
  }
  catch %(bad-state *): {}
  EXPECT_TRUE(pid > 0 && kill((pid_t) pid, 0) != 0);

  Job done = %(echo done).job().start();
  EXPECT_STR_EQ(done.output(), "done\n");
  EXPECT_INT_EQ(done.status(), 0);
}

static void process_env_reads_the_calling_process(void) {
  $test.scoped();
  EXPECT_NULL(Env.get(""));
  String name = "X2C_TEST_ENVIRONMENT_VALUE";
  EXPECT_NULL(Env.get(name));
  setenv(name, "present", 1);
  EXPECT_STR_EQ(Env.get(name), "present");
  unsetenv(name);
  EXPECT_NULL(Env.get(name));
}

void process_suite(void) {
  $test.run(process_arguments_stay_whole);
  $test.run(process_env_reads_the_calling_process);
  $test.run(process_job_runs_once);
  $test.run(process_status_reports_exit_and_signal);
  $test.run(process_status_and_errors_never_raise);
  $test.run(process_run_raises_command_failure);
  $test.run(process_failure_detail_carries_captures);
  $test.run(process_output_and_lines_capture_stdout);
  $test.run(process_live_passes_output_through);
  $test.run(process_pipelines_join_stages);
  $test.run(process_nested_pipelines_compose_with_pipe);
  $test.run(process_pipeline_status_is_last_failure);
  $test.run(process_options_route_streams);
  $test.run(process_options_write_files_and_merge);
  $test.run(process_changes_after_start_raise);
  $test.run(process_start_failures_raise);
  $test.run(process_capture_transfer_clears_owned_field);
  $test.run(process_jobs_wait_kill_and_clean_up);
  $test.run(process_empty_input_is_empty_stdin);
  $test.run(process_nul_capture_keeps_the_record);
  $test.run(process_failed_starts_close_descriptors);
  $test.run(process_failed_pipeline_closes_both_pipe_ends);
  $test.run(process_child_stdio_without_parent_stdio);
  $test.run(process_cleanup_kills_a_job_ignoring_term);
  $test.run(process_scope_end_reaps_an_abandoned_job);
  $test.run(process_live_names_itself);
  $test.run(process_null_job_contract);
}
