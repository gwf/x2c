#include "x2cui-exit-platform.h"

#if defined(__EMSCRIPTEN__)
#include <emscripten.h>

EM_JS(int, x2cui_exit_in_browser, (void), {
    return typeof window !== 'undefined';
});

EM_JS(void, x2cui_exit_browser_unsaved, (int unsaved), {
    if (unsaved && !Module['x2cuiBeforeUnload']) {
        const handler = event => {
            event.preventDefault();
            event.returnValue = '';
        };
        Module['x2cuiBeforeUnload'] = handler;
        window.addEventListener('beforeunload', handler);
    }
    if (!unsaved && Module['x2cuiBeforeUnload']) {
        window.removeEventListener('beforeunload', Module['x2cuiBeforeUnload']);
        delete Module['x2cuiBeforeUnload'];
    }
});

bool x2cui_exit_supported(void *window) { (void)window; return x2cui_exit_in_browser(); }
bool x2cui_exit_has_native_close(void) { return false; }
bool x2cui_exit_has_unload_notification(void) { return x2cui_exit_in_browser(); }
void *x2cui_exit_attach(void *window, void *user, x2cui_exit_request_fn request) {
    (void)window;
    (void)request;
    return x2cui_exit_in_browser() ? user : NULL;
}
bool x2cui_exit_attached(void *attachment) { return attachment != NULL; }
void x2cui_exit_wake(void *attachment) { (void)attachment; }
void x2cui_exit_unsaved(void *attachment, bool unsaved) {
    (void)attachment;
    x2cui_exit_browser_unsaved(unsaved);
}
void x2cui_exit_detach(void *attachment) { x2cui_exit_unsaved(attachment, false); }

#elif !defined(__APPLE__)

bool x2cui_exit_supported(void *window) { (void)window; return false; }
bool x2cui_exit_has_native_close(void) { return false; }
bool x2cui_exit_has_unload_notification(void) { return false; }
void *x2cui_exit_attach(void *window, void *user, x2cui_exit_request_fn request) {
    (void)window;
    (void)user;
    (void)request;
    return NULL;
}
bool x2cui_exit_attached(void *attachment) { (void)attachment; return false; }
void x2cui_exit_wake(void *attachment) { (void)attachment; }
void x2cui_exit_unsaved(void *attachment, bool unsaved) { (void)attachment; (void)unsaved; }
void x2cui_exit_detach(void *attachment) { (void)attachment; }

#endif
