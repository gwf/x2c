#ifndef X2CUI_EXIT_PLATFORM_H
#define X2CUI_EXIT_PLATFORM_H

#include <stdbool.h>
#include <stddef.h>

typedef void (*x2cui_exit_request_fn)(void *user, bool application_quit);

bool x2cui_exit_supported(void *window);
bool x2cui_exit_has_native_close(void);
bool x2cui_exit_has_unload_notification(void);
void *x2cui_exit_attach(void *window, void *user, x2cui_exit_request_fn request);
bool x2cui_exit_attached(void *attachment);
void x2cui_exit_wake(void *attachment);
void x2cui_exit_unsaved(void *attachment, bool unsaved);
void x2cui_exit_detach(void *attachment);

#endif
