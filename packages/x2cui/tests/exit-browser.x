/* Browser checks use exported entry points while the frame loop is suspended. */
import "x2cui" with App, Ui, AppExit, AppExitRequest, AppExitSupport;
#include <assert.h>

void exit_browser_report(int stage);
static AppExit browser_exit;

void exit_browser_unsaved(int unsaved) { browser_exit.set_unsaved(unsaved != 0); }

int exit_browser_request(int quit) {
  return browser_exit.request(quit ? <quit> : <close>);
}

int exit_browser_pending(void) {
  AppExitRequest request;
  if (!browser_exit.pending(&request)) return 0;
  return request.kind == <quit> ? 2 : 1;
}

int exit_browser_answer(int accept) {
  AppExitRequest request;
  if (!browser_exit.pending(&request)) return 0;
  return browser_exit.respond(request.id, accept ? <accept> : <cancel>);
}

int main(void) {
  App app = auto App.open(title: "AppExit fixture", width: 320, height: 200);
  assert(!app.set_title_visible(false));
  app.ui().set_tooltips_enabled(false);
  assert(app.ui().hover_hint() == "");
  AppExitSupport support = app.exit_support();
  assert(!support.window_close && !support.application_quit && support.unsaved_notification);
  AppExit guard = auto AppExit.new(app);
  assert(app.exit_support().unsaved_notification);
  browser_exit = guard;
  AppExitRequest request;
  guard.request(<close>);
  assert(guard.pending(&request));
  uint64_t id = request.id;
  guard.request(<quit>);
  assert(guard.pending(&request) && request.id != id);
  assert(!guard.respond(id, <accept>));
  assert(guard.respond(request.id, <cancel>));
  exit_browser_report(1);
  while (app.frame()) {
    app.ui().text("AppExit browser fixture");
    // Exported test commands can run during the JSPI wait.
    app.ui().request_wakeup(0.02f);
  }
  browser_exit = NULL;
  exit_browser_report(2);
  return 0;
}
