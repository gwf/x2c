#pragma once

/*  overview.x -- the gallery's Overview page */

#include "state.x"

static TextField name = TextField.new(64), email = TextField.new(96);
static bool weekly;

void page_overview(Ui ui) {
  ui.column (gap: 14, pad_bottom: 8) {
    ui.heading("Components for x2c", 1);
    ui.text("Forms, tables, charts, planning boards and chat pieces that "
            "draw themselves the same way on macOS, on Linux and in the "
            "browser. Every one works from the keyboard.",
            color: text_secondary, size: 15);
    ui.row (gap: 8, pad_top: 6, wrap: true) {
      if (ui.button("Browse components",
            variant: primary,
            icon_right: arrow_right))
        show_page(PAGE_BUTTONS);
      if (ui.button("Open command palette",
            variant: outline, icon: command))
        open_palette();
    }
  }
  ui.box (dir: grid, columns: 3, min_column_width: 200,
          gap: 16) {
    ui.metric("Component scenes", "241", icon: box, color: accent);
    ui.metric("Frame time", "0.4 ms",
      delta: -18.0f, delta_label: "-18% vs v0.9",
      lower_is_better: true, spark: [9, 7, 8, 6, 5, 6, 4, 4, 3], icon: zap);
    ui.metric("Dependencies", "0", icon: package);
  }
  ui.box (dir: grid, columns: 2, min_column_width: 260,
          gap: 16) {
    ui.card (gap: 16) {
      ui.column (gap: 4) {
        ui.heading("Create a workspace", 4);
        ui.secondary("You can invite people once it exists.");
      }
      ui.input("ov-name", name, label: "Name",
                                  placeholder: "Your name");
      ui.input("ov-email", email, label: "Email",
                                    icon: mail,
                                    placeholder: "you@company.com");
      ui.checkbox("Email me a weekly summary", weekly);
      if (ui.button("Create workspace", variant: primary,
                                        full_width: true))
        ui.toast("Workspace created",
          description: "It is empty for now. Start with a project.",
          tone: success);
    }
    ui.card (gap: 12) {
      ui.row () {
        ui.column (gap: 4, width: fill) {
          ui.heading("Team", 4);
          ui.secondary("Four people, one owner.");
        }
        ui.button("Invite", icon: user_plus,
                            size: sm);
      }
      List people = %(("Jonas Berg" "jonas@northlight.io" "Owner")
                      ("Priya Nair" "priya@harbor.dev" "Admin")
                      ("Tomas Rivera" "tomas@kiln.app" "Editor")
                      ("Lena Fischer" "lena@fischer.dev" "Viewer"));
      int index = 0;
      foreach (List person in people) {
        (String name, String email, String role) = person;
        String status = index == 0 ? "online" : index == 1 ? "away" : NULL;
        index++;
        ui.row (gap: 12, pad_y: 4) {
          ui.avatar(name, size: 34, status: status);
          ui.column (width: fill, gap: 1) {
            ui.text(name, font: medium, nowrap: true);
            ui.text(email, size: 12, color: text_secondary,
                           nowrap: true);
          }
          ui.badge(role, tone: role == "Owner" ? accent
                                                 : neutral);
        }
      }
    }
  }
}
