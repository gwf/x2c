/* Preview and acknowledge OS-recorded crashes on the next native launch. */
#include "x2c.x"
#include "crash-job.h"
import "file_store" with FileStore, FileOp, FileResult;

static const char *cursor_file = "last-crash-seen";

class AppCrash struct {
  FileStore store;
  struct crash_job *job;
} *;

/** Call on the main thread before any test or window setup. */
void AppCrash.mark_test(bool fixture) {
  const char *test = getenv("X2C_APP_TEST");
  if (fixture || getenv("CUI_SCREENSHOT") || (test && !strcmp(test, "1"))) {
    int status = app_crash_mark_test();
    if (status) raise %(io-fail (operation "AppCrash.mark_test") (errno $(status)));
  }
}

/** Looks for the most recent unacknowledged incident without reading OS reports
    on the window thread. An unavailable collector or store produces no notice. */
AppCrash AppCrash.new(String id, String executable) {
  if (!executable || !*executable || strchr(executable, '/'))
    raise %(bad-arg (operation "AppCrash.new") (reason "expected executable basename"));
  AppCrash report = xcalloc(1, sizeof *report);
  auto FileOp opening = FileStore.preferences(id);
  if (opening.result().status != <ok>) return report;
  report.store = opening.take_store();
  auto FileOp reading = report.store.read(String.new(cursor_file), 255);
  const FileResult *result = reading.result();
  String seen = "";
  if (result.status == <ok>) {
    seen = String.printf("%.*s", (int)result.length, (const char *)result.bytes);
  } else if (result.status != <not-found>) return report;
  report.job = crash_job_open(id, executable, seen);
  return report;
}

Symbol AppCrash.phase(AppCrash report) {
  if (!report.job) return <none>;
  if (!crash_job_done(report.job)) return <checking>;
  const struct crash_report *incident = crash_job_result(report.job);
  if (*incident.key) return <available>;
  _finish(report);
  return <none>;
}

/** Identifies the reported incident even after an application update. */
String AppCrash.message(AppCrash report, String name) {
  if (report.phase() != <available>) return NULL;
  const struct crash_report *incident = crash_job_result(report.job);
  if (!*incident.version) return String.printf("%s crashed on %s.", name, incident.date);
  return String.printf("%s %s crashed on %s.", name, incident.version, incident.date);
}

/** Returns the complete, user-shareable preview. */
String AppCrash.text(AppCrash report) =>
  report.phase() == <available> ? String.new(crash_job_result(report.job).text) : NULL;

/** Records only the incident key. Concurrent windows cannot roll back a
    cursor that another window has advanced. */
void AppCrash.dismiss(AppCrash report) {
  if (report.phase() != <available>) return;
  const char *key = crash_job_result(report.job).key;
  String file = String.new(cursor_file);
  while (true) {
    auto FileOp read = report.store.read(file, 255);
    const FileResult *current = read.result();
    auto FileOp save = NULL;
    if (current.status == <not-found>)
      save = report.store.create(file, key, strlen(key));
    else if (current.status == <ok>) {
      String seen = String.printf("%.*s", (int)current.length, (const char *)current.bytes);
      if (seen && strcmp(seen, key) >= 0) break;
      save = report.store.replace(file, current.version, key, strlen(key));
    } else break;
    if (save.result().status != <conflict>) break;
  }
  _finish(report);
}

void AppCrash.free(AppCrash report) {
  if (!report) return;
  _finish(report);
  xfree(report);
}

static void _finish(AppCrash report) {
  crash_job_close(report.job);
  report.job = NULL;
  report.store = report.store.close();
}
