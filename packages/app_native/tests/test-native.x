/* Exercise two successive window attachments without contacting a release server. */
import "x2cui" with App, Ui;
import "app_native" with NativeApp;
#include <assert.h>
#include <string.h>

#define APP_ID "org.example.native-test"
#define APP_SLUG "native-test"
#define APP_NAME "Native Test"
#define APP_VERSION "1.2.3"
#define APP_BUILD "7"
#define APP_AUTHOR "Test Author"
#define APP_HOMEPAGE "https://example.org/apps/native-test/"
#define APP_BUILT_WITH "Test compiler"
#define APP_COMMIT "0123456789012345678901234567890123456789"
#define APP_SUPPORT "https://example.org/support/"

static void exercise(App app, bool settings) {
  auto NativeApp host = $native_app(app, settings);
  Ui ui = app.ui();
  assert(!host.restart_pending() && !host.restart(NULL) && !host.updates.automatic);
  host.enable_restart();
  assert(host.updates.automatic);
  host.updates.pending = true;
  assert(host.restart_pending());
  host.defer_restart();
  assert(!host.restart_pending() && !host.restart(NULL));
  assert(host.menu.offers_settings == settings && host.menu.offers_updates);
  assert(!strcmp(host.menu.name, APP_NAME) && !strcmp(host.menu.version, APP_VERSION));
  assert(!strcmp(host.menu.author, APP_AUTHOR) && !strcmp(host.menu.homepage, APP_HOMEPAGE));
  assert(!strcmp(host.menu.build, APP_BUILD) && !strcmp(host.menu.built_with, "Built with " APP_BUILT_WITH));
  assert(!strcmp(host.crash.support, APP_SUPPORT));
  assert(host.menu.frame());
  host.menu.settings = settings;
  assert(host.menu.draw() == settings);
  ui.box (dir: stack, width: fill, height: fill) {
    ui.column (width: fill, height: fill) ui.text("Content");
    host.notice(ui);
  }
  host.dialogs(ui);
  ui.end_frame();

  cui_input_event key = {.kind = CUI_INPUT_KEY};
  assert(!host.modal() && !host.owns_input(ui, &key));
  host.updates.visible = true;
  assert(host.modal() && host.owns_input(ui, &key));
  host.updates.visible = false;
  host.crash.preview = true;
  assert(host.modal() && host.owns_input(ui, &key));
  host.crash.preview = false;
  assert(!host.modal() && !host.owns_input(ui, &key));
}

int main(void) {
  App app = auto App.open(title: APP_NAME, hidden: true, continuous: true, renderer: software);
  exercise(app, true);
  exercise(app, false);
  return 0;
}
