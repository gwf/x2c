/* Disposable overlay exercise. Every operation changes local state only. */
import "x2cui" with App, Ui;

int main(void) {
  App app = auto App.open(title: "Review desk", width: 720, height: 800);
  static bool pinned, dialog, locked, sheet, notify, detail;
  static int background, choices, approved, saved, applied;
  static String last = "None";
  while (app.frame()) {
    Ui ui = app.ui();
    ui.scroll (id: "desk", width: fill, height: fill) {
      ui.menu_bar ("Main") {
        ui.menu_bar_menu ("File") {
          if (ui.menu_item("New draft", shortcut: "Ctrl N")) {
            choices++;
            last = "New draft";
          }
        }
        ui.menu_bar_menu ("Offline", disabled: true) ui.menu_item("Sync");
      }
      ui.label(%"Choices $choices Last $last");
      ui.label(%"Approved $approved Saved $saved Applied $applied Background $background");
      if (ui.button("Before")) background++;
      ui.menu ("Options") {
        ui.menu_label("Draft");
        if (ui.menu_item("Pinned", checked: pinned)) {
          pinned = !pinned;
          choices++;
          last = "Pinned";
        }
        ui.menu_separator();
        if (ui.menu_item("Unavailable", disabled: true)) background++;
        if (ui.menu_item("Discard", danger: true)) {
          choices++;
          last = "Discard";
        }
      }
      ui.user_menu ("Sam", compact: true) {
        if (ui.menu_item("Profile")) {
          choices++;
          last = "Profile";
        }
      }
      ui.button("Document");
      ui.context_menu ("Document actions") {
        if (ui.menu_item("Duplicate")) {
          choices++;
          last = "Duplicate";
        }
      }
      if (ui.button("Show details")) ui.popover_toggle("Details");
      bool apply = false;
      ui.popover ("Details") {
        ui.checkbox("Include notes", detail);
        apply = ui.button("Apply");
      }
      if (apply) {
        applied++;
        ui.popover_close("Details");
      }
      if (ui.button("Review draft")) ui.popover_open("Approval");
      if (ui.confirm_popover("Approval", title: "Approve draft?",
          description: "Counts one local approval.", confirm_label: "Approve",
          cancel_label: "Keep draft", danger: true)) approved++;
      if (ui.button("Edit draft")) dialog = true;
      ui.dialog ("Draft", dialog, description: "Save a local revision.") {
        if (ui.button("More")) ui.popover_open("Extra");
        ui.popover ("Extra") ui.checkbox("Extra notes", detail);
        ui.dialog_footer () {
          if (ui.button("Cancel")) dialog = false;
          if (ui.button("Save")) {
            saved++;
            dialog = false;
          }
        }
      }
      if (ui.button("Open required")) locked = true;
      ui.dialog ("Required", locked, persistent: true, no_close_button: true) {
        if (ui.button("Acknowledge")) locked = false;
      }
      if (ui.button("Preferences")) sheet = true;
      ui.sheet ("Alerts", sheet, description: "Local preferences") {
        ui.checkbox("Notify", notify);
        if (ui.button("Done")) sheet = false;
      }
      if (ui.button("After")) background++;
    }
  }
  return 0;
}
