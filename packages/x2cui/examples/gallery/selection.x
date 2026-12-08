#pragma once

/*  selection.x -- the gallery's Selection page */

#include "state.x"

static bool notifications = true, marketing, disabled_option;
static bool wifi = true, bluetooth, airplane;
static int save_plan = 1, place = 1;
static float volume = 64, brightness = 40, lo = 20, hi = 75;
static bool picked[6] = { true, false, true };
static int rating = 4;

void page_selection(Ui ui) {
  ui.box (dir: grid, columns: 2, min_column_width: 260,
          gap: 16) {
    ui.column (gap: 12) {
      section(ui, "Checkbox", NULL);
      ui.card (gap: 14) {
        ui.checkbox("Email notifications", notifications,
          description: "Product news, at most once a month.");
        ui.checkbox("Marketing", marketing,
          description: "Offers from our partners.");
        ui.checkbox("Disabled option", disabled_option, disabled: true);
      }
    }
    ui.column (gap: 12) {
      section(ui, "Switch", NULL);
      ui.card (gap: 14) {
        ui.switch("Wi-Fi", wifi);
        ui.switch("Bluetooth", bluetooth);
        ui.switch("Airplane mode", airplane,
          description: "Turns off all radios.");
      }
    }
  }
  section(ui, "Radio group", NULL);
  ui.card (gap: 12) {
    ui.radio("Every change", save_plan, 0,
      description: "Save as you type. Uses the most disk.");
    ui.radio("Every 5 minutes", save_plan, 1,
      description: "A good balance for most projects.");
    ui.radio("Only when I save", save_plan, 2,
      description: "Nothing is written until you press Ctrl S.");
  }
  section(ui, "Radio cards",
          "For choices that need a sentence of explanation.");
  {
    // The page ignores the result, so the method stands in for the macro.
    ui.radio_cards("places", [
      {title: "This computer",
       description: "Saved next to the project. Nothing leaves the machine.",
       icon: monitor},
      {title: "Team server",
       description: "Synced to your company server every few minutes.",
       icon: server, badge: "Default"},
      {title: "Both",
       description: "A local copy, uploaded to the server every night.",
       icon: layers}], place);
  }
  section(ui, "Sliders",
          "Drag past either end: the track stretches like rubber.");
  ui.card (gap: 20) {
    ui.slider("Volume", volume, 0, 100, show_value: true);
    ui.slider("Brightness", brightness, 0, 100,
      step: 10, show_value: true, format: "%.0f%%");
    ui.range_slider("Price range", lo, hi, 0, 100);
  }
  section(ui, "Chips and rating", NULL);
  ui.card (gap: 16) {
    ui.row (gap: 8, wrap: true) {
      List chips = %("Design" "Engineering" "Marketing" "Sales" "Support"
                     "Finance");
      int i = 0;
      foreach (String chip in chips) {
        ui.chip(chip, picked[i]);
        i++;
      }
    }
    ui.rating("rating", rating, 5);
  }
}
