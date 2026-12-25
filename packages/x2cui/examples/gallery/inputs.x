#pragma once

/*  inputs.x -- the gallery's Inputs page */

#include "state.x"

static TextField name = TextField.of("Maya Okafor", 64);
static TextField email = TextField.of("maya@fieldwork.studio", 96);
static TextField password = TextField.new(64);
static TextField search = TextField.new(64);
static TextField bio = TextField.of(
  "Mathematician and writer. I like engines that compute and interfaces "
  "that stay out of the way.", 512);
static TextField tags = TextField.of("design, c99, native", 256);
static TextField code = TextField.of("418", 8);
static int country = 2, language = -1;
static cui_date due = cui_date.of(year: 2026, month: 11, day: 14);
static double seats = 3;
static cui_color brand = CUI_RGB(0x7747ff);

void page_inputs(Ui ui) {
  section(ui, "Text fields", "Labels above, hints and errors below.");
  ui.card (gap: 16) {
    ui.box (dir: grid, columns: 2, min_column_width: 260,
            gap: 16) {
      ui.input("name", name, label: "Full name",
                               placeholder: "Maya Okafor");
      ui.input("email", email, label: "Email",
                                 icon: at_sign,
                                 hint: "We never share your email.");
      bool short_password =
        !password.empty() && password.text().len() < 8;
      ui.input("password", password,
        label: "Password", password: true,
        placeholder: "At least 8 characters",
        error: short_password ? "Use 8 or more characters." : NULL);
      ui.search("search", search, label: "Search",
                placeholder: "Press / to search projects");
      // Focus on the next frame so the slash stays out of the query.
      if (!ui.wants_keyboard() && ui.key_pressed(CUI_KEY_SLASH))
        ui.focus_id(ui.make_id("search"));
    }
    ui.textarea("bio", bio, label: "About", height: 96,
                              hint: "Markdown is supported.");
  }
  section(ui, "Tags, codes and password strength", NULL);
  ui.card (gap: 16) {
    ui.tag_input("tags", tags, label: "Topics",
                                 placeholder: "Add a topic");
    ui.column (gap: 8) {
      ui.label("Verification code");
      if (ui.otp_input("otp", code, 6))
        ui.toast("Code entered", tone: success);
    }
    ui.column (gap: 8) {
      ui.input("new-pw", password,
        label: "New password", password: true,
        placeholder: "Try a long passphrase");
      ui.password_strength(password.text());
    }
  }
  section(ui, "Pickers", NULL);
  ui.card (gap: 16) {
    ui.box (dir: grid, columns: 2, min_column_width: 260,
            gap: 16) {
      ui.select("country", %("Canada" "Denmark" "Germany" "Iran" "Japan"
                             "Kenya" "Netherlands" "Portugal"
                             "United States"),
                country, label: "Country");
      ui.select("framework", %("C99" "C11" "C17" "C23" "C++17"
                               "Objective-C" "Zig" "Odin" "Rust"),
                language, label: "Language", searchable: true,
                             placeholder: "Pick a language");
      ui.date_picker("due", due, label: "Due date");
      ui.number("qty", seats, 0, 99, label: "Seats",
                                          width: fill);
    }
    ui.column (gap: 6) {
      ui.label("Brand color");
      ui.color_picker("brand", brand);
    }
  }
}
