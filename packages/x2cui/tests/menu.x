/* Hidden-window consumer of the menus, focused selection and frame APIs. */
import "x2cui" with App, AppMenu, AppExit, AppExitRequest, Ui, TextField;
#include <assert.h>
#include <string.h>

#ifdef __APPLE__
bool menu_test_items(const char *name, bool present);
bool menu_test_check_updates(bool choose);
bool menu_test_borderless(void *native, bool expected);
void menu_test_close(void *native);
#endif

static char copied[128];
static void copy_text(void *user, const char *bytes) {
  (void)user;
  snprintf(copied, sizeof copied, "%s", bytes);
}
static const char *paste_text(void *user) { (void)user; return "Replacement"; }

static void field_frame(AppMenu menu, Ui ui, TextField text, bool secret) {
  assert(menu.frame());
  ui.input("text", text, autofocus: true, password: secret, width: fill);
  ui.end_frame();
}

// A second host menu takes the in-window path while Cocoa owns the menu bar.
static void check_in_window_updates(App app, Ui ui) {
  auto AppMenu menu = AppMenu.open_with_updates(app, "Menu Test", "1.2.3", true);
  assert(!menu.native && !menu.take_update_request());
  const cui_key keys[] = {CUI_KEY_NONE, CUI_KEY_NONE, CUI_KEY_F10, CUI_KEY_ENTER,
    CUI_KEY_NONE, CUI_KEY_DOWN, CUI_KEY_ENTER};
  for (size_t i = 0; i < sizeof keys / sizeof *keys; i++) {
    if (keys[i] != CUI_KEY_NONE) {
      cui_input_key(ui, keys[i], true, 0);
      cui_input_key(ui, keys[i], false, 0);
    }
    assert(menu.frame());
    assert(!menu.draw());
    ui.end_frame();
  }
  assert(menu.take_update_request());
  assert(!menu.take_update_request());
}

int main(void) {
  App app = auto App.open(title: "Test", hidden: true, continuous: true, renderer: software);
  Ui ui = app.ui();
  cui_platform_iface local = {.set_clipboard = copy_text, .get_clipboard = paste_text};
  cui_set_platform(ui, &local);
  cui_input_focus(ui, true);
  auto TextField text = TextField.of("Sample", 80);
  auto AppMenu menu = AppMenu.open(app, "Menu Test", "1.2.3", true);
#ifdef __APPLE__
  assert(menu_test_items("Menu Test", true));
  assert(!menu_test_check_updates(false));
#endif
  // Finish the menu dismissal before testing a separate context menu.
  cui_set_reduced_motion(ui, true);
  check_in_window_updates(app, ui);
  field_frame(menu, ui, text, false);
  field_frame(menu, ui, text, false);
  assert(menu.frame());
  ui.input("text", text, autofocus: true, width: fill);
  menu.context_open = true;
  menu.available = 17;
  menu.available_target = 42;
  menu.draw();
  assert(menu.presenting());
  assert(menu.available == 17 && menu.available_target == 42);
  menu.context("text-actions");
  assert(menu.presenting());
  ui.end_frame();
  assert(menu.frame());
  menu.draw();
  assert(!menu.presenting());
  ui.end_frame();
  // Collapse any initial selection, then select all through the menu.
  ui.input_key(end, true, 0);
  ui.input_key(end, false, 0);
  field_frame(menu, ui, text, false);
  assert(!menu.enabled(<copy>) && !menu.invoke(<cut>));
  assert(menu.invoke(<select-all>));
  field_frame(menu, ui, text, false);
  assert(menu.enabled(<copy>) && menu.invoke(<copy>));
  field_frame(menu, ui, text, false);
  assert(!strcmp(copied, "Sample"));
  field_frame(menu, ui, text, true);
  assert(!menu.enabled(<copy>) && !menu.enabled(<cut>));
  field_frame(menu, ui, text, false);
  assert(menu.invoke(<paste>));
  field_frame(menu, ui, text, false);
  assert(!strcmp(text.buffer, "Replacement"));
  assert(menu.enabled(<undo>));
  cui_input_focus(ui, false);
  assert(!menu.enabled(<copy>) && !menu.enabled(<paste>));
  menu.close();
  menu = NULL;
#ifdef __APPLE__
  assert(menu_test_items("Menu Test", false));
  menu = AppMenu.open_with_updates(app, "Menu Test", "1.2.3", false);
  assert(!menu.take_update_request());
  assert(menu_test_check_updates(true));
  assert(menu.take_update_request());
  assert(!menu.take_update_request());
  menu.close();
  menu = NULL;
  assert(!menu_test_check_updates(false));
  AppExit exit = AppExit.new(app);
  void *native = cui_app_native_window(app);
  assert(app.set_frameless(true));
  assert(menu_test_borderless(native, true));
  cui_app_set_size(app, 510, 360);
  assert(cui_app_size(app).x == 510 && cui_app_size(app).y == 360);
  menu_test_close(native);
  AppExitRequest request;
  assert(exit.pending(&request) && request.kind == <close>);
  assert(exit.respond(request.id, <cancel>));
  assert(app.set_frameless(false));
  assert(menu_test_borderless(native, false));
  exit.close();
#else
  assert(!app.set_frameless(true));
#endif
  return 0;
}
