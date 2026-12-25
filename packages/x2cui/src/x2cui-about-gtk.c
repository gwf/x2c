/* GTK is optional for an X11 host. Keep the in-window About on desktops
   where GTK 3 or its display is unavailable. */
#if defined(__linux__) && !defined(__EMSCRIPTEN__)
#include "x2cui-menu-platform.h"
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

/* GObject registers GTK types for the process lifetime. Keep the library
   loaded after the first About dialog and resolve only these stable GTK 3 APIs. */
bool x2cui_native_about(x2cui_app_menu *menu) {
    if (strcmp(cui_app_backend(menu->app), "x11") != 0) return false;
    static void *gtk;
    if (!gtk) gtk = dlopen("libgtk-3.so.0", RTLD_LAZY | RTLD_LOCAL);
    if (!gtk) return false;
#define GTK(RET, NAME, ARGS) RET (*NAME) ARGS = dlsym(gtk, #NAME)
    GTK(int, gtk_init_check, (int *, char ***));
    GTK(void *, gdk_display_get_default, (void));
    GTK(void, gtk_disable_setlocale, (void));
    GTK(void *, gtk_about_dialog_new, (void));
    GTK(void, g_object_set, (void *, const char *, ...));
    GTK(void, gtk_widget_realize, (void *));
    GTK(void *, gtk_widget_get_window, (void *));
    GTK(unsigned long, gdk_x11_window_get_type, (void));
    GTK(int, g_type_check_instance_is_a, (void *, unsigned long));
    GTK(unsigned long, gdk_x11_window_get_xid, (void *));
    GTK(void *, gdk_window_get_display, (void *));
    GTK(void, gdk_display_flush, (void *));
    GTK(void *, gdk_x11_display_get_xdisplay, (void *));
    GTK(int, XSetTransientForHint, (void *, unsigned long, unsigned long));
    GTK(int, XFlush, (void *));
    GTK(int, gtk_dialog_run, (void *));
    GTK(void, gtk_widget_destroy, (void *));
#undef GTK
    /* Opening About must preserve the host's numeric and text locale. */
    if (!gdk_display_get_default()) gtk_disable_setlocale();
    if (!gtk_init_check(NULL, NULL)) return false;

    void *dialog = gtk_about_dialog_new();
    const char *authors[] = {menu->author, NULL};
    const char *build = menu->build ? menu->build : "";
    char version[strlen(menu->version) + strlen(build) + 4];
    if (menu->build) snprintf(version, sizeof version, "%s (%s)", menu->version, build);
    else snprintf(version, sizeof version, "%s", menu->version);
    g_object_set(dialog, "program-name", menu->name, "version", version,
        "authors", menu->author ? authors : NULL, "website", menu->homepage,
        "comments", menu->built_with, "modal", 1, NULL);
    gtk_widget_realize(dialog);
    void *window = gtk_widget_get_window(dialog);
    void *gtk_display = gdk_window_get_display(window);
    if (XSetTransientForHint && XFlush && cui_app_native_display(menu->app) &&
        gdk_x11_window_get_type &&
        gdk_x11_display_get_xdisplay && gdk_x11_window_get_xid &&
        g_type_check_instance_is_a(window, gdk_x11_window_get_type())) {
        void *display = gdk_x11_display_get_xdisplay(gtk_display);
        XSetTransientForHint(display, gdk_x11_window_get_xid(window),
            (unsigned long)(uintptr_t)cui_app_native_window(menu->app));
        XFlush(display);
    }
    gtk_dialog_run(dialog);
    gtk_widget_destroy(dialog);
    /* CUI resumes its own event loop after this call. Flush GTK's
       display connection so the window manager sees the destruction. */
    gdk_display_flush(gtk_display);
    return true;
}
#endif
