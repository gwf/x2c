#pragma once

/*  smart_inputs.x -- the gallery's Smart inputs page */

#include "state.x"

static TextField title = TextField.of("Q3 roadmap", 128);
static TextField owner = TextField.of("Jonas Berg", 64);
static float opacity = 80, radius = 12, blur = 24;
static double amount = 1249.5, salary = 98000;
static TextField url = TextField.of("cui.dev", 96);
static TextField weight = TextField.of("72", 16);
static cui_key_combo palette_key = cui_key_combo.of(
  mods: CUI_MOD_PRIMARY | CUI_MOD_SHIFT, key: p);
static cui_key_combo search_key;
static TextField message = TextField.of("Release notes are up ", 160);
static int skin_tone;

// A message field with a button that opens an emoji picker beside it.
static void message_row(Ui ui) {
  ui.row (gap: 8, align: center, width: fill, max_width: 480) {
    ui.input("message", message, width: fill);
    if (ui.icon_button(smile, tooltip: "Emoji"))
      ui.popover_toggle("emoji-pop");
    ui.popover ("emoji-pop", placement: bottom_end, width: 340, pad: 0) {
      String emoji = ui.emoji_picker("emoji", tone: &skin_tone, height: 260);
      if (emoji && append(message, emoji)) ui.popover_close("emoji-pop");
    }
  }
}

// Appends `text` to `field` when it fits whole, and returns whether it did.
static bool append(TextField field, String text) {
  String joined = field.text() + text;
  if (joined.len() >= field.capacity) return false;
  field.set(joined);
  return true;
}

void page_smart_inputs(Ui ui) {
  section(ui, "Inline edit",
          "Click the text to edit it in place. Enter saves, Esc cancels.");
  ui.column (gap: 6) {
    ui.inline_edit("title", title, font: display, size: 26);
    ui.inline_edit("owner", owner, placeholder: "Add an owner");
  }
  section(ui, "Scrub fields",
          "Drag sideways to change the value, Shift for fine steps, click "
          "to type.");
  ui.row (gap: 12, wrap: true) {
    ui.scrub("Opacity", opacity, 0, 100, suffix: "%");
    ui.scrub("Radius", radius, 0, 48, step: 0.5, format: "%.1f",
             suffix: "px");
    ui.scrub("Blur", blur, 0, 80, suffix: "px", width: 140);
  }
  section(ui, "Money", "Grouped digits at rest, plain digits while typing.");
  ui.row (gap: 12, align: start, wrap: true) {
    ui.box (width: 240)
      ui.money_input("amount", amount, label: "Amount", code: "USD");
    ui.box (width: 240)
      ui.money_input("salary", salary, label: "Salary", symbol: "\xe2\x82\xac",
                     code: "EUR", decimals: -1, hint: "Gross per year");
  }
  section(ui, "Prefix and suffix",
          "Any text field can carry muted text before and after the "
          "value.");
  ui.row (gap: 12, wrap: true) {
    ui.input("url", url, prefix: "https://", width: 260);
    ui.input("weight", weight, suffix: "kg", width: 120);
  }
  section(ui, "Shortcut recorder",
          "Click, then press a combination. Backspace clears.");
  ui.row (gap: 12, wrap: true) {
    ui.shortcut_recorder("palette-key", palette_key);
    ui.shortcut_recorder("search-key", search_key,
                         placeholder: "Record shortcut");
  }
  section(ui, "Emoji picker",
          "Search by name, jump by group, pick a skin tone. Recent emoji "
          "come first.");
  message_row(ui);
}
