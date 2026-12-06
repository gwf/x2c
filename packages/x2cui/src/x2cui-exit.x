#pragma once

/* An optional exit decision keeps the application's frame loop running. */
#include "x2cui.x"
#include "x2cui-exit-platform.h"

static AppExit active_exit;

// Window lifetime and the optional exit attachment share one owner.

/** Opens a window. Raises `<init-fail>` when CUI cannot create it. */
App App.open(cui_app_desc desc) {
  _exit_check_open();
  App app = cui_app_create(&desc);
  if (!app)
    raise %(init-fail (library "cui") (operation "cui_app_create")
            (reason "CUI did not create a window"));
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

/** Closes the window; idempotent on NULL, and returns NULL. */
App App.close(App app) {
  _exit_check_close(app);
  if (app) cui_app_destroy(app);
  return NULL;
}

/** Reports exit handling supported for this App. Native support is
    one Cocoa window with CUI owning its window and application delegates.
    Browser support covers in-application requests and unload notification.
*/
AppExitSupport App.exit_support(App app) {
  bool available;
  if (active_exit)
    available = active_exit.app == app && x2cui_exit_attached(active_exit.attachment);
  else available = app && x2cui_exit_supported(cui_app_native_window(app));
  return (AppExitSupport){
    .window_close = available && x2cui_exit_has_native_close(),
    .application_quit = available && x2cui_exit_has_native_close(),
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
  exit.attachment = x2cui_exit_attach(cui_app_native_window(app), exit, _exit_requested);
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

// Platform callbacks record state without raising through the OS callback.
static void _exit_requested(void *user, bool application_quit) {
  _exit_record(user, application_quit ? <quit> : <close>);
}

static void _exit_record(AppExit exit, Symbol kind) {
  if (exit.decision.kind == kind || exit.decision.kind == <quit>) return;
  exit.decision = (AppExitRequest){ ++exit.sequence, kind };
  x2cui_exit_wake(exit.attachment);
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
