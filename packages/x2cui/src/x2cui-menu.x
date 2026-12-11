#pragma once
#include "x2cui.x"

/** Attaches the host menu and browser clipboard where available. */
AppMenu AppMenu.open(App app, String name, String version, bool settings) {
  return _open_menu(app, name, version, settings, false);
}

/** Also offers Check for Updates in the application menu. */
AppMenu AppMenu.open_with_updates(App app, String name, String version, bool settings) {
  return _open_menu(app, name, version, settings, true);
}

static AppMenu _open_menu(App app, String name, String version, bool settings, bool updates) {
  AppMenu menu = xcalloc(1, sizeof *menu);
  menu.app = app;
  menu.name = strdup(name ? name : "Application");
  menu.version = strdup(version ? version : "");
  menu.offers_settings = settings;
  menu.offers_updates = updates;
  menu.deferred = -1;
  x2cui_menu_attach(menu);
  return menu;
}

/** Supplies the application credits and the versions used to build this release.
    The menu copies each value. Empty values omit the corresponding line. */
void AppMenu.set_about(AppMenu menu, String build, String author, String homepage, String built_with) {
  _replace_credit(&menu.build, build);
  _replace_credit(&menu.author, author);
  _replace_credit(&menu.homepage, homepage);
  _replace_credit(&menu.built_with, built_with && *built_with ? String.format("Built with %s", built_with) : NULL);
}

static void _replace_credit(char **slot, String value) {
  free(*slot);
  *slot = value && *value ? strdup(value) : NULL;
}

/** Releases the menu before closing its window. */
void AppMenu.close(AppMenu menu) {
  if (!menu) return;
  x2cui_menu_detach(menu);
  free((void *)menu.name);
  free((void *)menu.version);
  free(menu.build);
  free(menu.author);
  free(menu.homepage);
  free(menu.built_with);
  xfree(menu);
}
$cleanup.by(AppMenu, close);

/** Advances the App and delivers a command chosen in its previous layout. */
bool AppMenu.frame(AppMenu menu) {
  if (!App.frame(menu.app)) return false;
  if (menu.deferred >= 0) {
    int action = menu.deferred;
    menu.deferred = -1;
    if (menu.deferred_target == cui_focused_id(App.ui(menu.app)))
      x2cui_action_perform(menu, action);
  }
  return true;
}

/** Identifies the custom component whose selection these commands describe. */
void AppMenu.target(AppMenu menu, cui_id target) { menu.target = target; }

/** Uses the custom control's own command modifier for Edit actions.
    Built-in fields always use CUI's normal primary modifier. */
void AppMenu.custom_modifier(AppMenu menu, int modifier) { menu.custom_modifier = modifier; }

/** Marks an Edit action available for the focused custom component. CUI
    text fields already receive these shortcuts through CUI's input route. */
void AppMenu.enable(AppMenu menu, Symbol action, bool enabled) {
  int id = _edit_action(action);
  if (enabled) menu.enabled |= 1u << id;
  else menu.enabled &= ~(1u << id);
}

bool AppMenu.enabled(AppMenu menu, Symbol action) =>
  x2cui_action_enabled(menu, _edit_action(action));

/** Invokes the same action as an Edit menu item, e.g. from a context menu. */
bool AppMenu.invoke(AppMenu menu, Symbol action) =>
  _menu_choose(menu, _edit_action(action));

/** Draws the host's in-window menu when needed and the standard About
    dialog. Returns true once when the user requests Settings. */
bool AppMenu.draw(AppMenu menu) {
  Ui ui = App.ui(menu.app);
  bool editing = false;
  menu.bar_open = false;
  if (!menu.native) ui.menu_bar ("x2c-application") {
    ui.menu_bar_menu (String.new(menu.name)) {
      menu.bar_open = true;
      if (ui.menu_item("About")) x2cui_action_perform(menu, X2CUI_ABOUT);
      if (menu.offers_updates && ui.menu_item("Check for Updates..."))
        x2cui_action_perform(menu, X2CUI_CHECK_UPDATES);
      if (menu.offers_settings && ui.menu_item("Settings..."))
        x2cui_action_perform(menu, X2CUI_SETTINGS);
    }
    ui.menu_bar_menu ("Edit") {
      editing = true;
      menu.bar_open = true;
      _menu_items(menu, menu.available);
    }
  }
  menu.context_was_open = menu.context_open;
  menu.context_open = false;
  if (!editing && !menu.context_was_open) {
    menu.available = x2cui_menu_available(menu);
    menu.available_target = cui_focused_id(ui);
  }
  if (menu.offers_settings && ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_COMMA))
    menu.settings = true;
  if (menu.about) ui.dialog ("About", menu.about, width: 340) {
    ui.heading(String.new(menu.name), 2);
    if (menu.build) ui.textf("Version %s (%s)", String.new(menu.version), String.new(menu.build));
    else ui.text(String.new(menu.version));
    if (menu.author) ui.text(String.new(menu.author));
    if (menu.homepage && ui.link(String.new(menu.homepage))) cui_app_open_url(menu.homepage);
    if (menu.built_with) ui.text(String.new(menu.built_with));
    if (ui.button("OK")) menu.about = false;
  }
  bool requested = menu.settings;
  menu.settings = false;
  return requested;
}

/** Returns true once after the user selects Check for Updates. */
bool AppMenu.take_update_request(AppMenu menu) {
  bool requested = menu.update_requested;
  menu.update_requested = false;
  return requested;
}

/** True while a menu or About dialog takes pointer input from custom content. */
bool AppMenu.presenting(AppMenu menu) =>
  menu.bar_open || menu.context_was_open || menu.context_open || menu.about;

/** Draws the same Edit commands in a context menu on the preceding control. */
void AppMenu.context(AppMenu menu, String id) {
  Ui ui = App.ui(menu.app);
  cui_id control = cui_last_id(ui);
  ui.context_menu (id) {
    menu.context_open = true;
    _menu_items(menu, control == menu.available_target ? menu.available : 0);
  }
}

static void _menu_items(AppMenu menu, unsigned available) {
  Ui ui = App.ui(menu.app);
  for (int id = X2CUI_UNDO; id <= X2CUI_SELECT_ALL; id++) {
    if (id == X2CUI_CUT || id == X2CUI_SELECT_ALL) ui.menu_separator();
    cui_menu_item_opts options = {
      .shortcut = x2cui_menu_shortcut_label(menu, id),
      .disabled = !(available & (1u << id))
    };
    if (cui_command_item(ui, x2cui_action_title(id), &options))
      _menu_defer(menu, id);
  }
}

/** Requests a frameless native window. False leaves the system frame in place. */
bool App.set_frameless(App app, bool frameless) =>
  x2cui_set_frameless(cui_app_native_window(app), frameless);

static bool _menu_choose(AppMenu menu, int id) {
  if (!x2cui_action_enabled(menu, id)) return false;
  if (menu.deferred >= 0) return false;
  menu.available_target = cui_focused_id(App.ui(menu.app));
  _menu_defer(menu, id);
  return true;
}

static void _menu_defer(AppMenu menu, int id) {
  if (id == X2CUI_PASTE && x2cui_menu_system_paste(menu)) return;
  menu.deferred = id;
  menu.deferred_target = menu.available_target;
  cui_request_redraw(App.ui(menu.app));
}

static int _edit_action(Symbol action) {
  switch (action) {
    case <undo>: return X2CUI_UNDO;
    case <redo>: return X2CUI_REDO;
    case <cut>: return X2CUI_CUT;
    case <copy>: return X2CUI_COPY;
    case <paste>: return X2CUI_PASTE;
    case <select-all>: return X2CUI_SELECT_ALL;
    default: raise %(bad-arg (operation "Edit action") (action $action));
  }
}
