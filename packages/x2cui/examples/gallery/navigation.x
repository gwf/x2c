#pragma once

/*  navigation.x -- the gallery's Navigation page */

#include "state.x"

static int tab, account_tab, page_index;
static int step = 1;

void page_navigation(Ui ui) {
  section(ui, "Tabs", "The indicator slides to the active tab.");
  ui.card (gap: 16) {
    List tabs = %("Overview" "Analytics" "Reports" "Settings");
    ui.tabs("tabs", tabs, tab, size: lg, badges: ["", "", "3", ""]);
    ui.column (gap: 6, pad_y: 4) {
      String current = tabs[tab];
      ui.label(current);
      ui.secondary("Tabs switch between views of the same thing. Content "
                   "changes in place.");
    }
    ui.tabs("tabs2", %("Account" "Password" "Billing"), account_tab,
            variant: pill, icons: [user, lock, credit_card]);
  }
  section(ui, "Breadcrumb and pagination", NULL);
  ui.card (gap: 18) {
    List crumbs = %("Home" "Projects" "CUI" "Settings");
    int c = ui.breadcrumb(crumbs);
    if (c >= 0) {
      String crumb = crumbs[c];
      ui.toast(crumb);
    }
    ui.pagination("pages", page_index, 12);
  }
  section(ui, "Stepper", NULL);
  ui.card (gap: 18) {
    ui.stepper(%("Account" "Workspace" "Invite team" "Done"), step);
    ui.row (gap: 8, wrap: true) {
      if (ui.button("Back", disabled: step == 0)) step--;
      if (ui.button(step >= 3 ? "Finish###next" : "Next###next",
            variant: primary,
            icon_right: arrow_right)) {
        if (step < 3) step++;
        else ui.toast("All set", tone: success);
      }
    }
  }
}
