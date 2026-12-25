/* Exercise a real WM_DELETE_WINDOW with and without the token policy. */
import "x2cui" with App, Ui, AppExit, AppExitRequest, AppExitSupport;
#include <assert.h>

void exit_test_close(void *connection, void *window);

static void draw(Ui ui, void *user) {
  ui.text("Live frame");
}

static void post_close(App app) {
  exit_test_close(app.native_display(), cui_app_native_window(app));
  app.wake();
  assert(app.frame_live(draw, NULL));
}

int main(void) {
  cui_app_desc desc = { .width = 320, .height = 200, .hidden = true,
                        .renderer = CUI_RENDERER_SOFTWARE };
  App app = auto App.open_with_backdrop(desc, CUI_BACKDROP_NONE, 192);
  assert(app.native_display() && app.backdrop() == CUI_BACKDROP_NONE);
  app.set_backdrop_opacity(128);
  assert(app.backdrop_opacity() == 128);
  if (app.set_custom_title_bar(true)) {
    assert(app.custom_title_bar());
    assert(app.set_custom_title_bar(false));
  }
  app.set_sw_threads(1);
  app.fullscreen();
  app.restore();
  assert(app.frame());
  app.set_intercept_close(true);
  post_close(app);
  assert(app.close_requested() && !app.close_requested());
  app.set_intercept_close(false);

  AppExitSupport support = app.exit_support();
  assert(support.window_close && !support.application_quit && !support.unsaved_notification);
  auto AppExit guard = AppExit.new(app);
  AppExitRequest first, repeat, quit;
  assert(!guard.pending(&first));
  post_close(app);
  assert(guard.pending(&first) && first.kind == <close>);
  assert(guard.pending(&repeat) && first.id == repeat.id);
  post_close(app);
  assert(guard.pending(&repeat) && first.id == repeat.id);
  bool caught = false;
  try app.set_intercept_close(false);
  catch %(bad-state *detail): caught = true;
  assert(caught);
  assert(guard.respond(first.id, <cancel>) && !guard.pending(&repeat));
  post_close(app);
  assert(guard.pending(&repeat) && repeat.id != first.id);
  guard.request(<quit>);
  assert(guard.pending(&quit) && quit.kind == <quit> && quit.id != repeat.id);
  assert(!guard.respond(repeat.id, <accept>));
  assert(guard.respond(quit.id, <accept>));
  assert(!app.frame());
  return 0;
}
