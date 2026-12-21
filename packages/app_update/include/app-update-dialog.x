#pragma once
import "app_update" with AppUpdate;
import "x2cui" with Ui, AppMenu;

// Optional desktop UI for the user-initiated Pages updater.
class AppUpdateDialog struct {
  AppUpdate update;
  bool visible, automatic, pending, install_requested;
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

void AppUpdateDialog.install(AppUpdateDialog dialog) {
  dialog.update.install();
  dialog.install_requested = dialog.automatic;
}

void AppUpdateDialog.draw(AppUpdateDialog dialog, AppMenu menu, Ui ui) {
  if (menu && menu.take_update_request()) dialog.check();
  if (dialog.pending || (!dialog.visible && !dialog.install_requested)) return;
  Symbol phase = dialog.update.phase();
  if (phase == <checking> || phase == <installing>) ui.request_wakeup(0.1);
  if (phase == <failed> && dialog.install_requested) {
    dialog.install_requested = false;
    dialog.visible = true;
  }
  bool installed = phase == <installed> && dialog.automatic;
  if (installed && dialog.install_requested) {
    dialog.install_requested = false;
    dialog.visible = false;
    dialog.pending = true;
    return;
  }
  ui.dialog ("Software Update", dialog.visible, width: 400) {
    ui.text(installed ? "Update installed. Restart to use the new version." : dialog.update.message());
    ui.dialog_footer () {
      if (phase == <available> && ui.button(dialog.automatic ? "Update and Restart" : "Install Update", variant: primary)) {
        dialog.install();
        ui.request_wakeup(0.1);
      }
      if (installed && ui.button("Restart", variant: primary)) {
        dialog.visible = false;
        dialog.pending = true;
      }
      if (!dialog.install_requested && ui.button("Close")) dialog.visible = false;
    }
  }
}
