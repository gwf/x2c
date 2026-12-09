#pragma once

/*  pickers.x -- the gallery's Pickers page */

#include "state.x"

static List languages = %("C" "C++" "Rust" "Zig" "Go" "Swift" "Kotlin" "Odin");
static bool spoken[8] = { true, false, true, false, false, true };

static cui_date_range trip = cui_date_range.of(
  start: {year: 2026, month: 11, day: 3},
  end: {year: 2026, month: 11, day: 14});
static cui_date_range stay = cui_date_range.of(
  start: {year: 2026, month: 12, day: 18},
  end: {year: 2026, month: 12, day: 27});

static int start_hour = 9, start_minute = 30;
static int end_hour = 18, end_minute = 45;

static List days = range(1, 31).map(%!(day) => %"$day");
static List months = %("January" "February" "March" "April" "May" "June"
                       "July" "August" "September" "October" "November"
                       "December");
static List years = range(2020, 2031).map(%!(year) => %"$year");
// Indices into the wheels: 14 November 2026.
static int day = 13, month = 10, year = 6;
static int alarm_hour = 7, alarm_minute = 25;

static float height = 172, temperature = 21.5;
static float lowest_price = 40, highest_price = 160;

void page_pickers(Ui ui) {
  section(ui, "Multi-select",
          "Chips for the chosen items, checkboxes in the list.");
  ui.row (gap: 12, align: start)
  ui.box (width: 320)
    ui.multi_select("languages", languages, spoken, label: "Languages",
                    searchable: true);

  section(ui, "Date range",
          "Presets on the left, two months to pick a start and an end.");
  ui.row (gap: 12, wrap: true) {
    ui.date_range_picker("trip", trip, width: 300);
    ui.date_range_picker("stay", stay, width: 300, no_presets: true);
  }
  // Two months where the column has room for them, otherwise one.
  int shown = ui.get_rect(ui.make_id("calendar")).w < 560 ? 1 : 2;
  ui.box (id: "calendar", width: fill)
  ui.row () ui.card (pad: 16)
    ui.range_calendar("inline-range", stay, shown);

  section(ui, "Time",
          "A field with hour and minute columns, 24 hour or 12 hour.");
  ui.row (gap: 12, wrap: true) {
    ui.time_picker("start", start_hour, start_minute);
    ui.time_picker("end", end_hour, end_minute, twelve_hour: true,
                   minute_step: 15);
  }

  section(ui, "Wheels and dial",
          "Drag, scroll or use the arrow keys. Several wheels make a date "
          "reel.");
  ui.row (gap: 32, align: center, wrap: true) {
    ui.card (dir: row, gap: 0, pad: 8) {
      ui.wheel_picker("day", days, day, width: 64, loop: true,
                      join_right: true);
      ui.wheel_picker("month", months, month, width: 128, loop: true,
                      join_left: true, join_right: true);
      ui.wheel_picker("year", years, year, width: 80, join_left: true);
    }
    ui.time_dial("alarm", alarm_hour, alarm_minute, 232);
  }

  section(ui, "Ruler and histogram",
          "A tape that slides under a fixed marker, and a range over its "
          "data.");
  ui.row (gap: 24, align: start) {
    ui.column (width: fill, gap: 20) {
      ui.ruler_slider("Height", height, 120, 220, unit: "cm");
      ui.ruler_slider("Temperature", temperature, 10, 30, step: 0.5,
                      major_every: 4, spacing: 14, format: "%.1f",
                      unit: "\xc2\xb0" "C");
    }
    ui.card (width: fill, gap: 6) {
      // The page ignores the result, so the method stands in for the macro.
      ui.histogram_slider("Price", [
        2, 4, 7, 12, 18, 26, 31, 29, 34, 40, 37, 30, 24, 22, 18, 15, 11, 9, 7,
        5, 4, 3, 2, 1], lowest_price, highest_price, 0, 240,
                          format: "$%.0f");
      ui.muted("1,204 listings in range");
    }
  }
}
