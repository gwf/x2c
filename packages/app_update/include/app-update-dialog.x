#pragma once
import "app_update" with AppUpdate;
import "x2cui" with Ui, AppMenu;

// Optional desktop UI for the user-initiated Pages updater.
class AppUpdateDialog struct {
  AppUpdate update;
  bool visible;
} *;

AppUpdateDialog AppUpdateDialog.new(String id, String slug, String homepage,
                                    String version, String build, String commit) {
  AppUpdateDialog dialog = xcalloc(1, sizeof *dialog);
  dialog.update = AppUpdate.new(id, slug, homepage, version, build, commit);
  return dialog;
}

void AppUpdateDialog.close(AppUpdateDialog dialog) {
  if (!dialog) return;
  dialog.update.close();
  xfree(dialog);
}
void AppUpdateDialog.free(AppUpdateDialog dialog) { dialog.close(); }

void AppUpdateDialog.check(AppUpdateDialog dialog) {
  Symbol phase = dialog.update.phase();
  if (phase != <checking> && phase != <installing> && phase != <installed>)
    dialog.update.check();
  dialog.visible = true;
}

void AppUpdateDialog.draw(AppUpdateDialog dialog, AppMenu menu, Ui ui) {
  if (menu && menu.take_update_request()) dialog.check();
  if (!dialog.visible) return;
  Symbol phase = dialog.update.phase();
  if (phase == <checking> || phase == <installing>) ui.request_wakeup(0.1);
  ui.dialog ("Software Update", dialog.visible, width: 400) {
    ui.text(dialog.update.message());
    ui.dialog_footer () {
      if (phase == <available> && ui.button("Install Update", variant: primary))
        dialog.update.install();
      if (ui.button("Close")) dialog.visible = false;
    }
  }
}
