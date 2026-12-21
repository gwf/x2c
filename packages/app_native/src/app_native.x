/* Single-window desktop facilities. The caller owns the window and frame loop. */
#pragma once
import "x2cui" with App, AppMenu, Ui;

import "app_update" with AppUpdate;

module {
  "../../app_update/include/app-update-dialog.x",
  "../../app_crash/include/app-crash-notice.x",
}

class NativeApp struct {
  AppMenu menu;
  AppUpdateDialog updates;
  AppCrashNotice crash;
} *;

void NativeApp.free(NativeApp host) {
  if (!host) return;
  AppCrashNotice.free(host.crash);
  AppUpdateDialog.free(host.updates);
  AppMenu.close(host.menu);
  xfree(host);
}

/** Attach after renderer selection, before installing application input hooks. */
NativeApp NativeApp.new(App app, bool settings, String id, String slug,
    String name, String version, String build, String author, String homepage,
    String built_with, String commit, String support) {
  NativeApp host = xcalloc(1, sizeof *host);
  bool ready = false;
  defer { if (!ready) host.free(); }
  host.menu = AppMenu.open_with_updates(app, name, version, settings);
  host.menu.set_about(build, author, homepage, built_with);
  host.updates = AppUpdateDialog.new(id, slug, homepage, version, build, commit);
  host.crash = AppCrashNotice.new(id, slug, name, support);
  ready = true;
  return host;
}

/** Read the generated identity in the application translation unit. */
macro Expression $native_app(Expr $app, Expr $settings) =>
  NativeApp.new($app, $settings, String.new(APP_ID), String.new(APP_SLUG),
    String.new(APP_NAME), String.new(APP_VERSION), String.new(APP_BUILD),
    String.new(APP_AUTHOR), String.new(APP_HOMEPAGE), String.new(APP_BUILT_WITH),
    String.new(APP_COMMIT), String.new(APP_SUPPORT));

/** Place the notice over the workspace, above the bottom controls. */
void NativeApp.notice(NativeApp host, Ui ui) {
  Symbol phase = host.crash.report.phase();
  if (phase == <checking>) ui.request_wakeup(0.1);
  else if (phase == <available>) {
    ui.column (width: fill, height: fill, align: end, justify: end, pad_x: 12, pad_bottom: 52)
      ui.column (width: fill, max_width: 440, elevation: floating)
        host.crash.draw(ui);
  }
}
void NativeApp.dialogs(NativeApp host, Ui ui) => host.updates.draw(host.menu, ui);

bool NativeApp.owns_input(NativeApp host, Ui ui, const cui_input_event *event) =>
  host.updates.visible || host.crash.owns_input(ui, event);

bool NativeApp.modal(NativeApp host) => host.updates.visible || host.crash.preview;

/** Opt in only when the main loop handles restart_pending and calls relaunch after cleanup. */
void NativeApp.enable_restart(NativeApp host) { host.updates.automatic = true; }

bool NativeApp.restart_pending(NativeApp host) => host.updates.pending;

/** An ordinary quit must not relaunch after the user cancels the update quit. */
void NativeApp.defer_restart(NativeApp host) { host.updates.pending = false; }

bool NativeApp.restart(NativeApp host, String argument) {
  if (!host.restart_pending()) return false;
  host.defer_restart();
  if (host.updates.update.restart(argument)) return true;
  host.updates.visible = true;
  return false;
}

int NativeApp.relaunch(void) => AppUpdate.relaunch();
