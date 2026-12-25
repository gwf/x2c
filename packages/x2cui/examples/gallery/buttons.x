#pragma once

/*  buttons.x -- the gallery's Buttons page */

#include "state.x"

static bool saving;
static int view, period;

void page_buttons(Ui ui) {
  section(ui, "Variants",
          "One primary action per view. Secondary for everything else.");
  ui.card ()
  ui.row (gap: 8, wrap: true) {
    ui.button("Primary", variant: primary);
    ui.button("Secondary");
    ui.button("Outline", variant: outline);
    ui.button("Ghost", variant: ghost);
    ui.button("Danger", variant: danger);
    ui.button("Link", variant: link);
  }
  section(ui, "Sizes and icons", NULL);
  ui.card (gap: 16) {
    ui.row (gap: 8, wrap: true) {
      ui.button("Small", size: sm);
      ui.button("Medium");
      ui.button("Large", size: lg);
    }
    ui.row (gap: 8, wrap: true) {
      ui.button("New project", variant: primary,
                               icon: plus);
      ui.button("Download", icon: download);
      ui.button("Continue", variant: outline,
                            icon_right: arrow_right);
      ui.icon_button(copy, tooltip: "Copy",
                                    shortcut: "Ctrl C");
      ui.icon_button(share_2, tooltip: "Share");
      ui.icon_button(heart, tooltip: "Like",
                                     variant: outline);
      ui.icon_button(trash_2, tooltip: "Delete",
                                       variant: secondary);
    }
  }
  section(ui, "States",
          "Loading keeps the label so the layout does not jump.");
  ui.card ()
  ui.row (gap: 8, wrap: true) {
    if (ui.button(saving ? "Saving" : "Save changes",
          variant: primary, loading: saving))
      saving = true;
    if (ui.button("Reset##loading")) saving = false;
    ui.button("Disabled", disabled: true);
    ui.button("Selected", variant: ghost, selected: true,
                          icon: check);
  }
  section(ui, "Click timing", "Hold each button to compare when it fires.");
  ui.card ()
  ui.row (gap: 12, wrap: true) {
    static int clicks;
    ui.click_on_press (true)
      if (ui.button("On press", icon: plus)) clicks++;
    if (ui.button("On release", icon: plus)) clicks++;
    ui.text(%"$clicks clicks");
  }
  section(ui, "Groups, copy and hold to confirm",
          "Hold the button until it fills to confirm a destructive action.");
  ui.card ()
  ui.row (gap: 12, wrap: true) {
    ui.button_group () {
      ui.button("Bold##group", icon: bold);
      ui.button("Italic##group", icon: italic);
      ui.button("Underline##group", icon: underline);
    }
    ui.row (gap: 6, bg: surface_muted, radius: 18,
            pad_left: 14, pad_right: 4, pad_y: 2) {
      ui.text("npm i cui", font: mono, nowrap: true);
      ui.copy_button("install", "npm i cui");
    }
    if (ui.hold_button("Hold to delete", icon: trash_2))
      ui.toast("Deleted", tone: danger);
  }
  section(ui, "Segmented control",
          "A highlight glides to the selected option.");
  ui.card (gap: 16) {
    ui.segmented("view", %("List" "Board" "Timeline"), view,
                 icons: [list, layout_dashboard, history]);
    ui.segmented("range", %("Day" "Week" "Month" "Year"), period,
                 size: sm);
  }
  section(ui, "Dropdown menu", NULL);
  ui.card ()
  ui.row (gap: 8, wrap: true) {
    ui.menu ("Options", icon: settings) {
      ui.menu_label("Project");
      ui.menu_item("Rename", icon: pencil, shortcut: "F2");
      ui.menu_item("Duplicate", icon: copy,
                                shortcut: "Ctrl D");
      ui.menu_item("Share", icon: share_2);
      ui.menu_separator();
      if (ui.menu_item("Delete", icon: trash_2,
                                 danger: true))
        ui.toast("Project deleted", tone: danger, action: "Undo");
    }
    ui.menu ("More actions", icon_only: true,
                             icon: ellipsis) {
      ui.menu_item("Archive", icon: archive);
      ui.menu_item("Export", icon: download);
    }
  }
}
