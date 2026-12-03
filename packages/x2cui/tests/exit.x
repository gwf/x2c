/* Hidden native integration checks, also compiled against an installed bundle. */
import "x2cui" with App, Ui, AppExit, AppExitRequest, AppExitSupport;
#include <assert.h>

bool exit_test_title_hidden(void *window);
unsigned long exit_test_style(void *window);
double exit_test_titlebar_height(void *window);
void exit_test_close(void *window);
void exit_test_schedule_quit(void *app);
void exit_test_cancel_watchdog(void);
void *exit_test_delegate(void *window);
void *exit_test_application_delegate(void);
const char *exit_test_title(void *window);
void exit_test_replace_delegate(void *window);
void exit_test_forward_move(void *window);
void exit_test_auxiliary(bool create);
void *exit_test_second_window(bool borderless);
void exit_test_destroy_window(void *app);

static void symbols_and_tokens(AppExit guard) {
  AppExitRequest first, repeat, quit;
  assert(!guard.pending(&first));
  guard.request(<close>);
  assert(guard.pending(&first) && first.kind == <close>);
  guard.request(<close>);
  assert(guard.pending(&repeat) && first.id == repeat.id);
  guard.request(<quit>);
  assert(guard.pending(&quit) && quit.kind == <quit> && quit.id != first.id);
  guard.request(<close>);
  assert(guard.pending(&repeat) && repeat.id == quit.id);
  assert(!guard.respond(first.id, <accept>));
  bool caught = false;
  try guard.request(<unknown>);
  catch %(bad-arg *detail): caught = true;
  assert(caught && guard.pending(&repeat) && repeat.id == quit.id);
  caught = false;
  try guard.respond(quit.id, <unknown>);
  catch %(bad-arg *detail): caught = true;
  assert(caught && guard.pending(&repeat) && repeat.id == quit.id);
  caught = false;
  try guard.pending(NULL);
  catch %(bad-arg *detail): caught = true;
  assert(caught);
  assert(guard.respond(quit.id, <cancel>));
  assert(!guard.pending(&repeat));
  assert(!guard.respond(quit.id, <accept>));
}

static void native_requests(void) {
  App app = auto App.open(title: "Exit check", width: 320, height: 200,
    hidden: true, renderer: software);
  void *window = cui_app_native_window(app);
  void *original = exit_test_delegate(window);
  void *application = exit_test_application_delegate();
  AppExitSupport support = app.exit_support();
  assert(support.window_close && support.application_quit);
  assert(!support.unsaved_notification);
  auto AppExit guard = AppExit.new(app);
  assert(app.exit_support().window_close);
  auto AppExit empty = AppExit.alloc();
  empty.free();
  empty = NULL;
  symbols_and_tokens(guard);
  bool caught = false;
  try { AppExit duplicate = auto AppExit.new(app); }
  catch %(bad-state *detail): caught = true;
  assert(caught);
  caught = false;
  try { App another = auto App.open(hidden: true); }
  catch %(bad-state *detail): caught = true;
  assert(caught);
  caught = false;
  try app.close();
  catch %(bad-state *detail): caught = true;
  assert(caught);
  app.set_title("Exit fixture");
  assert(!strcmp(exit_test_title(window), "Exit fixture"));
  void *guard_delegate = exit_test_delegate(window);
  void *quit_delegate = exit_test_application_delegate();
  unsigned long style = exit_test_style(window);
  double titlebar_height = exit_test_titlebar_height(window);
  assert(!exit_test_title_hidden(window));
  assert(app.set_title_visible(false) && exit_test_title_hidden(window));
  assert(!strcmp(exit_test_title(window), "Exit fixture"));
  assert(exit_test_style(window) == style);
  assert(exit_test_titlebar_height(window) == titlebar_height);
  assert(exit_test_delegate(window) == guard_delegate);
  assert(exit_test_application_delegate() == quit_delegate);
  assert(app.set_title_visible(true) && !exit_test_title_hidden(window));
  assert(app.set_title_visible(false) && exit_test_title_hidden(window));
  exit_test_forward_move(window);
  exit_test_close(window);
  AppExitRequest close, repeat;
  assert(guard.pending(&close) && close.kind == <close>);
  exit_test_close(window);
  assert(guard.pending(&repeat) && repeat.id == close.id);
  assert(app.frame());
  assert(guard.respond(close.id, <cancel>));
  app.ui().request_wakeup(0.001f);
  assert(app.frame());
  exit_test_schedule_quit(app);
  while (!guard.pending(&close)) assert(app.frame());
  exit_test_cancel_watchdog();
  assert(close.kind == <quit>);
  assert(app.frame());
  assert(guard.respond(close.id, <accept>));
  assert(!app.frame());
  guard = guard.close();
  assert(exit_test_delegate(window) == original);
  assert(exit_test_application_delegate() == application);
}

static void lost_delegate(void) {
  App app = auto App.open(width: 320, height: 200, hidden: true, renderer: software);
  void *window = cui_app_native_window(app);
  auto AppExit guard = AppExit.new(app);
  void *application = exit_test_application_delegate();
  exit_test_replace_delegate(window);
  void *replacement = exit_test_delegate(window);
  bool caught = false;
  try app.frame();
  catch %(bad-state *detail): caught = true;
  assert(caught);
  assert(exit_test_application_delegate() == application);
  guard = guard.close();
  assert(exit_test_delegate(window) == replacement);
}

static void auxiliary_and_second_window(void) {
  App app = auto App.open(width: 320, height: 200, hidden: true, renderer: software);
  exit_test_auxiliary(true);
  defer exit_test_auxiliary(false);
  assert(app.exit_support().window_close);
  auto AppExit guard = AppExit.new(app);
  AppExitRequest request;
  assert(!guard.pending(&request));
  for (int borderless = 0; borderless < 2; borderless++) {
    void *second = exit_test_second_window(borderless != 0);
    assert(second);
    assert(!app.exit_support().window_close);
    bool caught = false;
    try guard.pending(&request);
    catch %(bad-state *detail): caught = true;
    exit_test_destroy_window(second);
    assert(caught);
    assert(!guard.pending(&request));
  }
}

static void without_attachment(void) {
  App app = auto App.open(width: 320, height: 200, hidden: true, renderer: software);
  exit_test_close(cui_app_native_window(app));
  assert(!app.frame());
}

int main(void) {
  bool caught = false;
  try { auto AppExit guard = AppExit.new(NULL); }
  catch %(bad-arg *detail): caught = true;
  assert(caught);
  native_requests();
  lost_delegate();
  auxiliary_and_second_window();
  without_attachment();
  puts("AppExit native checks passed");
  return 0;
}
