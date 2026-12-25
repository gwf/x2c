/* Menu Edit actions enter the focused component's ordinary input path. */
#include "x2cui-menu-platform.h"

static const struct {
    const char *title;
    cui_key key;
    bool shift;
} commands[] = {
    [X2CUI_CHECK_UPDATES] = {"Check for Updates...", CUI_KEY_NONE},
    [X2CUI_ABOUT] = {"About", CUI_KEY_NONE},
    [X2CUI_SETTINGS] = {"Settings...", CUI_KEY_COMMA},
    [X2CUI_UNDO] = {"Undo", CUI_KEY_Z},
    [X2CUI_REDO] = {"Redo", CUI_KEY_Z, true},
    [X2CUI_CUT] = {"Cut", CUI_KEY_X},
    [X2CUI_COPY] = {"Copy", CUI_KEY_C},
    [X2CUI_PASTE] = {"Paste", CUI_KEY_V},
    [X2CUI_SELECT_ALL] = {"Select All", CUI_KEY_A},
};

const char *x2cui_action_title(int action) { return commands[action].title; }

cui_key_combo x2cui_action_shortcut(int action) {
    return (cui_key_combo){
        .key = commands[action].key,
        .mods = CUI_MOD_PRIMARY | (commands[action].shift ? CUI_MOD_SHIFT : 0)
    };
}

unsigned x2cui_menu_available(x2cui_app_menu *menu) {
    cui_ctx *ui = cui_app_ui(menu->app);
    unsigned field = cui_edit_commands(ui);
    unsigned custom = cui_component_has_input(ui, menu->target) ? menu->enabled : 0;
    return (field << X2CUI_UNDO) | custom;
}

void x2cui_edit_send(x2cui_app_menu *menu, cui_ctx *ui, int action) {
    cui_key_combo shortcut = x2cui_action_shortcut(action);
    if (menu && menu->custom_modifier && cui_component_has_input(ui, menu->target))
        shortcut.mods = menu->custom_modifier | (shortcut.mods & CUI_MOD_SHIFT);
    cui_input_key(ui, shortcut.key, true, shortcut.mods);
    cui_input_key(ui, shortcut.key, false, 0);
}

bool x2cui_action_enabled(x2cui_app_menu *menu, int action) {
    if (action == X2CUI_ABOUT) return true;
    if (action == X2CUI_CHECK_UPDATES) return menu->offers_updates;
    if (action == X2CUI_SETTINGS) return menu->offers_settings;
    return (x2cui_menu_available(menu) & (1u << action)) != 0;
}

bool x2cui_action_perform(x2cui_app_menu *menu, int action) {
    if (!x2cui_action_enabled(menu, action)) return false;
    cui_ctx *ui = cui_app_ui(menu->app);
    if (action == X2CUI_ABOUT) menu->about = !x2cui_native_about(menu);
    else if (action == X2CUI_CHECK_UPDATES) menu->update_requested = true;
    else if (action == X2CUI_SETTINGS) menu->settings = true;
    else x2cui_edit_send(menu, ui, action);
    cui_request_redraw(ui);
    return true;
}

#if !defined(__EMSCRIPTEN__)
void x2cui_close_browser_clipboard(void) {}
void x2cui_install_browser_clipboard(void) {}

const char *x2cui_menu_shortcut_label(x2cui_app_menu *menu, int action) {
    cui_key_combo combo = x2cui_action_shortcut(action);
    if (menu->custom_modifier && menu->available_target == menu->target)
        combo.mods = menu->custom_modifier | (combo.mods & CUI_MOD_SHIFT);
    return cui_shortcut_label(cui_app_ui(menu->app), combo);
}
bool x2cui_menu_system_paste(x2cui_app_menu *menu) { (void)menu; return false; }
#endif

#if !defined(__APPLE__) && !defined(__EMSCRIPTEN__)
void x2cui_menu_attach(x2cui_app_menu *menu) { (void)menu; }
void x2cui_menu_detach(x2cui_app_menu *menu) { (void)menu; }
#endif

#if (!defined(__APPLE__) && !defined(__linux__)) || defined(__EMSCRIPTEN__)
bool x2cui_native_about(x2cui_app_menu *menu) { (void)menu; return false; }
#endif

#if !defined(__APPLE__) || defined(__EMSCRIPTEN__)
bool x2cui_set_frameless(void *window, bool frameless) {
    return window && !frameless;
}
#endif
