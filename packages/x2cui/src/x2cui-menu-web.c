#ifdef __EMSCRIPTEN__
#include "x2cui-menu-platform.h"
#include <emscripten.h>
#include <SDL.h>
#include <stdio.h>
#include <stdlib.h>

/* The browser's paste payload supplies SDL's local clipboard. Both CUI
   fields and custom components then take their ordinary Paste action. */
EMSCRIPTEN_KEEPALIVE
int x2cui_browser_edit(x2cui_app_menu *menu, int action, char *text, cui_id target, bool physical_key) {
    cui_ctx *ui = cui_app_ui(menu ? menu->app : NULL);
    bool enabled = ui && (!menu || x2cui_action_enabled(menu, action));
    // A custom component interprets its own physical keys. Only a menu
    // invocation substitutes the configured command modifier.
    if (physical_key && action != X2CUI_SETTINGS && menu && ui &&
        cui_component_has_input(ui, menu->target)) enabled = false;
    if (target && ui && target != cui_focused_id(ui)) enabled = false;
    if (action == X2CUI_PASTE && enabled)
        enabled = text && SDL_SetClipboardText(text) == 0;
    free(text);
    if (!enabled) return 0;
    if (action == X2CUI_SETTINGS) return menu && x2cui_action_perform(menu, action);
    x2cui_edit_send(menu, ui, action);
    return 1;
}

/* Safari requires a focus decision inside the touch gesture. CUI confirms
   the target again after dispatch, including when the field goes away. */
extern cui_id cui__web_field_at(float x, float y);
EMSCRIPTEN_KEEPALIVE
cui_id x2cui_browser_field(float x, float y) {
    return cui__web_field_at(x, y);
}

EM_JS(void, x2cui_web_keyboard_focus, (cui_id id), {
    Module['x2cuiClipboard']?.focusField?.(id);
});

EMSCRIPTEN_KEEPALIVE
void x2cui_browser_type(cui_id target, char *text, int key) {
    cui_ctx *ui = cui_app_ui(NULL);
    if (ui && target == cui_focused_id(ui)) {
        if (text) cui_input_text(ui, text);
        else {
            cui_input_key(ui, key, true, 0);
            cui_input_key(ui, key, false, 0);
        }
        SDL_Event event = { .type = SDL_USEREVENT };
        SDL_PushEvent(&event);
    }
    free(text);
}

EM_JS(void, x2cui_browser_attach, (x2cui_app_menu *menu, int cut, int copy, int paste,
         int undo, int redo, int select_all, int settings, int backspace, int enter), {
    const canvas = Module.canvas;
    if (!canvas || typeof document === 'undefined') return;
    const previous = Module['x2cuiClipboard'];
    if (previous) {
        if (menu) previous.menu = menu;
        return;
    }
    const controller = new AbortController();
    const options = {capture: true, signal: controller.signal};
    const state = {menu, controller};
    Module['x2cuiClipboard'] = state;
    state.owns = element => element === canvas || element === state.input;
    state.transfer = text => {
        const policy = document.permissionsPolicy || document.featurePolicy;
        if (!state.owns(document.activeElement) || (policy && !policy.allowsFeature('clipboard-write')))
            return 0;
        let written = false;
        const transfer = event => {
            if (!event.isTrusted || !event.clipboardData) return;
            event.stopImmediatePropagation();
            event.clipboardData.setData('text/plain', text);
            event.preventDefault();
            written = true;
        };
        try {
            if (state.event && state.event.type === 'cut') {
                transfer(state.event);
                return written;
            }
            document.addEventListener('copy', transfer, true);
            return document.execCommand('copy') && written;
        } catch (_) {
            return 0;
        } finally {
            document.removeEventListener('copy', transfer, true);
        }
    };
    state.failed = reason => {
        if (state !== Module['x2cuiClipboard']) return;
        canvas.dispatchEvent(new CustomEvent('x2cui-copy-error', {detail: reason}));
        const notice = state.notice || document.createElement('output');
        if (!state.notice) {
            notice.style.cssText = 'position:fixed;left:50%;bottom:16px;transform:translateX(-50%);padding:8px 12px;border-radius:8px;background:#262626;color:white;font:14px system-ui;pointer-events:none;z-index:1000';
            notice.setAttribute('role', 'status');
            document.body.append(notice);
            state.notice = notice;
        }
        notice.textContent = 'Copy failed. Check clipboard access.';
        notice.hidden = false;
        clearTimeout(state.hide);
        state.hide = setTimeout(() => { notice.hidden = true; }, 3500);
    };
    const mac = /Mac|iPhone|iPad/.test(navigator.platform);
    const act = (action, text, target = 0, physicalKey = 0) => {
        const ptr = text === undefined ? 0 : stringToNewUTF8(text);
        return _x2cui_browser_edit(state.menu, action, BigInt(ptr), target, physicalKey);
    };
    const handledKeys = new Set();
    document.addEventListener('keydown', event => {
        if (!state.owns(event.target)) return;
        if (event.altKey || event.metaKey === event.ctrlKey || (mac ? !event.metaKey : !event.ctrlKey)) return;
        if (!event.shiftKey && ['KeyC', 'KeyX', 'KeyV'].includes(event.code)) {
            event.stopPropagation();
            return;
        }
        if (!state.menu) return;
        let action;
        if (event.code === 'KeyZ') action = event.shiftKey ? redo : undo;
        if (!event.shiftKey && event.code === 'KeyA') action = select_all;
        if (!event.shiftKey && event.code === 'Comma') action = settings;
        if (!event.shiftKey && !mac && event.code === 'KeyY') action = redo;
        if (action !== undefined && act(action, undefined, 0, 1)) {
            event.preventDefault();
            event.stopPropagation();
            handledKeys.add(event.code);
        }
    }, options);
    document.addEventListener('keyup', event => {
        if (!state.owns(event.target)) return;
        if (handledKeys.delete(event.code)) event.stopPropagation();
    }, options);
    state.mac = mac;
    state.paste = (text, target) => act(paste, text, target);
    Module['x2cuiKeyboard']?.(state, _x2cui_browser_field, (target, text, key) => {
        const ptr = text ? stringToNewUTF8(text) : 0;
        _x2cui_browser_type(target, BigInt(ptr), key === 'Enter' ? enter : backspace);
    });
    for (const [type, action] of [['cut', cut], ['copy', copy], ['paste', paste]]) {
        document.addEventListener(type, event => {
            if (!state.owns(event.target) || !event.clipboardData) return;
            state.event = event;
            try {
                const text = type === 'paste' ? event.clipboardData.getData('text/plain') : undefined;
                if (act(action, text, state.target) && type !== 'cut') event.preventDefault();
            } finally { delete state.event; }
        }, options);
    }
});

EM_JS(void, x2cui_browser_detach, (x2cui_app_menu *menu), {
    const state = Module['x2cuiClipboard'];
    if (state && state.menu === menu) {
        // Closing the menu leaves ordinary focused-field editing available.
        state.menu = 0n;
    }
});

/* CUI obtains the selected bytes during the editing frame. A synchronous copy
   command exposes a fresh writable clipboard event even after the original Cut
   event returned. The control deletes only when this write has finished. */
EM_JS(int, x2cui_web_clipboard_cut, (const char *bytes), {
    const state = Module['x2cuiClipboard'];
    if (!state) return -1;
    return state.transfer(UTF8ToString(Number(bytes)));
});

/* Called by CUI's SDL clipboard hook after a field or custom selection
   provides its text. A deferred input route can finish after the DOM event. */
EM_JS(void, x2cui_web_clipboard_write, (const char *bytes), {
    const state = Module['x2cuiClipboard'];
    if (!state) return;
    const text = UTF8ToString(Number(bytes));
    if (state.event && state.event.type !== 'paste') {
        state.event.clipboardData.setData('text/plain', text);
    } else if (!state.owns(document.activeElement) ||
               (navigator.userActivation && !navigator.userActivation.isActive)) {
        state.failed('User activation required');
    } else {
        const policy = document.permissionsPolicy || document.featurePolicy;
        if (policy && !policy.allowsFeature('clipboard-write')) {
            state.failed('Clipboard write denied');
            return;
        }
        // A sandboxed app may have a writable copy event but no permission
        // to use the asynchronous system clipboard.
        if (state.transfer(text)) return;
        if (!navigator.clipboard) state.failed('Clipboard unavailable');
        else navigator.clipboard.writeText(text).catch(error => state.failed(error.name));
    }
});

EM_JS(int, x2cui_browser_request_paste, (x2cui_app_menu *menu, cui_id target), {
    const state = Module['x2cuiClipboard'];
    if (!state || state.menu !== menu) return 0;
    if (!navigator.clipboard) {
        console.warn('Paste using the browser Paste command.');
        return 1;
    }
    navigator.clipboard.readText().then(text => {
        if (Module['x2cuiClipboard'] === state) state.paste(text, target);
    }).catch(error => console.warn('Paste failed:', error.name));
    return 1;
});

EM_JS(void, x2cui_close_browser_clipboard, (void), {
    const state = Module['x2cuiClipboard'];
    if (!state) return;
    state.controller.abort();
    clearTimeout(state.hide);
    state.notice?.remove();
    delete Module['x2cuiClipboard'];
});

/* A browser host can adopt clipboard events independently of an AppMenu.
   Its ordinary running CUI window supplies the focused component. */
void x2cui_install_browser_clipboard(void) {
    x2cui_browser_attach(NULL, X2CUI_CUT, X2CUI_COPY, X2CUI_PASTE,
                         X2CUI_UNDO, X2CUI_REDO, X2CUI_SELECT_ALL, X2CUI_SETTINGS,
                         CUI_KEY_BACKSPACE, CUI_KEY_ENTER);
}
EM_JS(int, x2cui_browser_mac, (void), {
    return !!(Module['x2cuiClipboard'] && Module['x2cuiClipboard'].mac);
});

const char *x2cui_menu_shortcut_label(x2cui_app_menu *menu, int action) {
    cui_key_combo combo = x2cui_action_shortcut(action);
    bool custom = menu->custom_modifier && menu->available_target == menu->target;
    if (custom)
        combo.mods = menu->custom_modifier | (combo.mods & CUI_MOD_SHIFT);
    if (x2cui_browser_mac()) {
        static const char *const labels[] = {
            "", "Cmd ,", "Cmd Z", "Cmd Shift Z", "Cmd X", "Cmd C", "Cmd V", "Cmd A"
        };
        if (!custom) return labels[action];
        char *label = cui_frame_alloc(cui_app_ui(menu->app), 64);
        snprintf(label, 64, "%s%s%s%s%s", (combo.mods & CUI_MOD_CTRL) ? "Ctrl " : "",
                 (combo.mods & CUI_MOD_ALT) ? "Opt " : "",
                 (combo.mods & CUI_MOD_SHIFT) ? "Shift " : "",
                 (combo.mods & CUI_MOD_SUPER) ? "Cmd " : "", cui_key_name(combo.key));
        return label;
    }
    return cui_shortcut_label(cui_app_ui(menu->app), combo);
}

void x2cui_menu_attach(x2cui_app_menu *menu) {
    x2cui_browser_attach(menu, X2CUI_CUT, X2CUI_COPY, X2CUI_PASTE,
                         X2CUI_UNDO, X2CUI_REDO, X2CUI_SELECT_ALL, X2CUI_SETTINGS,
                         CUI_KEY_BACKSPACE, CUI_KEY_ENTER);
}
void x2cui_menu_detach(x2cui_app_menu *menu) { x2cui_browser_detach(menu); }
bool x2cui_menu_system_paste(x2cui_app_menu *menu) { return menu->available_target && x2cui_browser_request_paste(menu, menu->available_target); }
#endif
