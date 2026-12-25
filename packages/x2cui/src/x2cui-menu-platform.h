#ifndef X2CUI_MENU_H
#define X2CUI_MENU_H

#include <cui/cui_app.h>

typedef enum x2cui_action {
    X2CUI_ABOUT, X2CUI_SETTINGS, X2CUI_UNDO, X2CUI_REDO, X2CUI_CUT,
    X2CUI_COPY, X2CUI_PASTE, X2CUI_SELECT_ALL, X2CUI_CHECK_UPDATES, X2CUI_ACTION_COUNT
} x2cui_action;

typedef struct x2cui_app_menu {
    cui_app *app;
    const char *name, *version;
    cui_id target, available_target, deferred_target;
    unsigned enabled, available;
    bool about, settings, offers_settings, bar_open, context_open, context_was_open;
    int deferred, custom_modifier;
    void *native;
    bool offers_updates, update_requested;
    char *build, *author, *homepage, *built_with;
} x2cui_app_menu;

const char *x2cui_action_title(int action);
cui_key_combo x2cui_action_shortcut(int action);
unsigned x2cui_menu_available(x2cui_app_menu *menu);
void x2cui_edit_send(x2cui_app_menu *menu, cui_ctx *ui, int action);
const char *x2cui_menu_shortcut_label(x2cui_app_menu *menu, int action);
void x2cui_close_browser_clipboard(void);
void x2cui_install_browser_clipboard(void);
bool x2cui_action_enabled(x2cui_app_menu *menu, int action);
bool x2cui_native_about(x2cui_app_menu *menu);
bool x2cui_action_perform(x2cui_app_menu *menu, int action);
void x2cui_menu_attach(x2cui_app_menu *menu);
void x2cui_menu_detach(x2cui_app_menu *menu);
bool x2cui_menu_system_paste(x2cui_app_menu *menu);
bool x2cui_set_frameless(void *window, bool frameless);

#endif
