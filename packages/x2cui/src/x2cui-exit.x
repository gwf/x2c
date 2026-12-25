#pragma once

/* An optional exit decision keeps the application's frame loop running. */
#include "x2cui.x"
#include "x2cui-exit-platform.h"

static AppExit active_exit;

static struct LiveFrame {
  void (*draw)(cui_ctx *, void *);
  void *user;
  FfiBoundary boundary;
};

// Window lifetime and the optional exit attachment share one owner.

/** Opens a window. Raises `<init-fail>` when CUI cannot create it. */
App App.open(cui_app_desc desc) {
  _exit_check_open();
  return _opened(cui_app_create(&desc), "cui_app_create");
}

/** Opens with a requested material. Query backdrop() for the applied role. */
App App.open_with_backdrop(cui_app_desc desc, cui_window_backdrop role, uint8_t opacity) {
  _exit_check_open();
  return _opened(cui_app_create_with_backdrop(&desc, role, opacity),
                 "cui_app_create_with_backdrop");
}

static App _opened(App app, String operation) {
  if (!app)
    raise %(init-fail (library "cui") (operation $operation)
            (reason "CUI did not create a window"));
  x2cui_install_browser_clipboard();
  return app;
}

/** Opens a window from `name: value` rows of `cui_app_desc`, as in
    `App.open(title: "Mail", width: 420, height: 600)`. */
macro Expression $App.open(Entry @options) =>
  App.open($x2cui_record(%("cui_app_desc"), $options));

/** Presents the last frame, waits for input or animation, and begins the
    next frame. Returns false once the window has closed. The window's
    title bar takes the background color of the current theme.
*/
bool App.frame(App app) {
  _exit_check_frame(app);
  Ui ui = cui_app_ui(app);
  cui_color color = cui_color_of(ui, CUI_COLOR_BACKGROUND);
  x2cui_title_bar(
    cui_app_native_window(app), cui_get_theme_mode(ui) == CUI_THEME_DARK,
    (unsigned) color.r << 16 | color.g << 8 | color.b);
  bool running = cui_app_frame(app);
  _exit_check_frame(app);
  return running;
}

/** Runs a resize callback while frame waits in a native resize loop.
    The callback borrows the Ui and user data for this call only. */
bool App.frame_live(App app, void (*draw)(cui_ctx *, void *), void *user) {
  if (!draw) raise %(bad-arg (operation "App.frame_live"));
  struct LiveFrame call = { .draw = draw, .user = user, .boundary = FfiBoundary.begin() };
  cui_app_set_live_frame(app, _live_frame, &call);
  defer cui_app_set_live_frame(app, NULL, NULL);
  bool running = app.frame();
  call.boundary.reraise();
  return running;
}

static void _live_frame(Ui ui, void *data) {
  if (!_draw_live_frame(ui, data)) cui_request_redraw(ui);
}

static bool _draw_live_frame(Ui ui, struct LiveFrame *call) {
  $ffi.callback(call.boundary, false, { call.draw(ui, call.user); });
  return true;
}

/** Closes the window; idempotent on NULL, and returns NULL. */
App App.close(App app) {
  _exit_check_close(app);
  if (app) {
    x2cui_close_browser_clipboard();
    cui_app_destroy(app);
  }
  return NULL;
}

/** Reports exit handling supported for this App. Native support is
    a desktop close request, plus distinct application quit on Cocoa.
    Browser support covers in-application requests and unload notification.
*/
AppExitSupport App.exit_support(App app) {
  bool available;
  if (active_exit)
    available = active_exit.app == app && x2cui_exit_attached(active_exit.attachment);
  else available = app && x2cui_exit_supported(cui_app_native_window(app));
  return (AppExitSupport){
    .window_close = available && !x2cui_exit_has_unload_notification(),
    .application_quit = available && x2cui_exit_has_application_quit(),
    .unsaved_notification = available && x2cui_exit_has_unload_notification()
  };
}

/** Attaches on the UI thread before the first frame. Close the attachment
    before its App. Browser requests do not close the browser tab.
    Raises: <bad-arg> for NULL, <bad-state> for another attachment, or
    <init-fail> for unsupported platform or delegate ownership.
*/
AppExit AppExit.new(App app) {
  if (!app) raise %(bad-arg (operation "AppExit.new"));
  if (active_exit) raise %(bad-state (operation "AppExit.new"));
  AppExit exit = xcalloc(1, sizeof(struct AppExit));
  exit.app = app;
  exit.attachment = x2cui_exit_attach(app, exit, _exit_requested);
  if (!exit.attachment) {
    xfree(exit);
    raise %(init-fail (operation "AppExit.new")
      (reason "exit attachment requires a supported single-window host"));
  }
  active_exit = exit;
  return exit;
}
$region.effect(AppExit.new, %(summary 1 ((0 result) (0 static))));

/** Reads the current request without consuming it. Returns false when none
    is pending. Raises <bad-state> if native delegate ownership was lost.
*/
bool AppExit.pending(AppExit exit, AppExitRequest *request) {
  _exit_check(exit);
  if (!request) raise %(bad-arg (operation "AppExit.pending"));
  // Preserve CUI's one-shot close until the application answers its token.
  if (cui_app_close_requested(exit.app)) _exit_record(exit, <close>);
  *request = exit.decision;
  return exit.decision.kind != 0;
}

/** Requests <close> or <quit>. Equivalent requests
    coalesce. Quit supersedes a pending close and receives a new token.
*/
bool AppExit.request(AppExit exit, Symbol kind) {
  _exit_check(exit);
  if (kind != <close> && kind != <quit>)
    raise %(bad-arg (operation "AppExit.request") (kind $kind));
  _exit_record(exit, kind);
  return true;
}

/** Answers the matching token with <accept> or <cancel>. Stale tokens return
    false. Accept ends the App loop through the existing CUI quit operation.
*/
bool AppExit.respond(AppExit exit, uint64_t id, Symbol response) {
  _exit_check(exit);
  if (response != <accept> && response != <cancel>)
    raise %(bad-arg (operation "AppExit.respond") (response $response));
  if (!exit.decision.kind || exit.decision.id != id) return false;
  exit.decision = (AppExitRequest){};
  if (response == <accept>) cui_app_quit(exit.app);
  return true;
}

/** Requests the browser's standard unload confirmation while unsaved.
    Native hosts keep their own document-modified indication.
*/
void AppExit.set_unsaved(AppExit exit, bool unsaved) {
  _exit_check(exit);
  x2cui_exit_unsaved(exit.attachment, unsaved);
}

/** Cancels a pending decision and releases hooks. Restores delegate slots
    only while this attachment still owns them. Returns NULL; accepts NULL.
*/
AppExit AppExit.close(AppExit exit) {
  if (!exit) return NULL;
  if (exit.attachment) x2cui_exit_detach(exit.attachment);
  if (active_exit == exit) active_exit = NULL;
  xfree(exit);
  return NULL;
}
$region.effect(AppExit.close, %(free));

/** Releases the attachment through the class release operation. */
void AppExit.free(AppExit exit) { exit.close(); }
$region.effect(AppExit.free, %(free));

/** Updates the window title using the existing CUI operation. */
void App.set_title(App app, String title) {
  cui_app_set_title(app, title);
}

/** Enables one-shot close interception for a loop without AppExit. */
void App.set_intercept_close(App app, bool enabled) {
  _exit_check_manual(app);
  cui_app_set_intercept_close(app, enabled);
}

/** Consumes an intercepted close in a loop without AppExit. */
bool App.close_requested(App app) {
  _exit_check_manual(app);
  return cui_app_close_requested(app);
}

static void _exit_check_manual(App app) {
  if (active_exit && active_exit.app == app)
    raise %(bad-state (operation "AppExit") (reason "AppExit owns close requests"));
}

// Platform callbacks record state without raising through the OS callback.
static void _exit_requested(void *user, bool application_quit) {
  _exit_record(user, application_quit ? <quit> : <close>);
}

static void _exit_record(AppExit exit, Symbol kind) {
  if (exit.decision.kind == kind || exit.decision.kind == <quit>) return;
  exit.decision = (AppExitRequest){ ++exit.sequence, kind };
  cui_app_wake(exit.app);
}

static void _exit_check(AppExit exit) {
  if (!exit) raise %(bad-arg (operation "AppExit"));
  if (!x2cui_exit_attached(exit.attachment))
    raise %(bad-state (operation "AppExit") (reason "exit delegate ownership lost"));
}

static void _exit_check_frame(App app) {
  if (active_exit && active_exit.app == app) _exit_check(active_exit);
}

static void _exit_check_open(void) {
  if (active_exit)
    raise %(bad-state (operation "App.open") (reason "AppExit supports one window per process"));
}

static void _exit_check_close(App app) {
  if (active_exit && active_exit.app == app)
    raise %(bad-state (operation "App.close") (reason "close AppExit before its App"));
}
