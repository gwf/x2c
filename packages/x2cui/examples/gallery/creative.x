#pragma once

/*  creative.x -- the gallery's Creative controls page: palettes,
    proportions, and export choices */

#include "state.x"
import "x2cui" with Colors;

// The status tags, in the order of CUI's `cui_tag_status`.
static List statuses = %("Pending" "In progress" "Submitted" "In review"
                         "Success" "Failed" "Expired");
static ArrayInt removed = [];  // the statuses of the small tags clicked away
static float coffee = 0.37, training = 0.8;
static float hue = 190, white_balance = 5600, alpha = 0.72;
static int variations = 3, generated, aspect = 1, format;
static Colors palette = Colors.of(
  [0xeef0f5, 0x5c6370, 0x37c6d0, 0x1f3a5f, 0xf2bd68]);
static bool locked[5];
static uint32_t palette_seed = 7, seed = 1234567890;
static bool fixed_seed, picking;

void page_creative(Ui ui) {
  section(ui, "Status tags",
          "Click a small tag to remove it. Reset restores the set.");
  status_tags(ui);
  section(ui, "Ratios",
          "Drag the split or use arrow keys. Shift moves in larger steps.");
  ui.ratio_slider("COFFEE", "MILK", coffee, tone: warning);
  ui.ratio_slider("TRAIN", "TEST", training, tone: info);
  section(ui, "Gradient and step sliders",
          "Change color, temperature and opacity, then generate a "
          "variation.");
  sliders(ui);
  section(ui, "Palette",
          "Lock swatches before shuffling the remaining colors.");
  ui.palette_strip("Color palette", palette, locked, seed: &palette_seed);
  section(ui, "Output",
          "Choose an aspect ratio, export format, and repeatable seed.");
  output(ui);
}

// A row of every status, then a row of small ones a click removes.
static void status_tags(Ui ui) {
  ui.row (gap: 8, wrap: true) {
    cui_tag_status status = 0;
    foreach (String label in statuses) ui.status_tag(label, status++);
  }
  ui.row (gap: 8, wrap: true) {
    cui_tag_status status = 0;
    foreach (String label in statuses) {
      if (!(status in removed) &&
          ui.status_tag(label, status, size: sm, removable: true))
        removed.push(status);
      status++;
    }
    if (ui.button("Reset tags", size: sm)) removed = [];
  }
}

static void sliders(Ui ui) {
  ui.gradient_slider("Hue", hue, 0, 360, swatch: true);
  int balance = ui.gradient_slider(
    "White balance", white_balance, 2500, 10000, track: temperature,
    step: 100, tool: target, tool_tooltip: "Pick from image",
    tool_on: picking);
  if (balance & CUI_WELL_ACTION) picking = !picking;
  ui.gradient_slider("Opacity", alpha, 0, 1, track: opacity,
                     color: 0x2bb8a6);
  int variation = ui.step_slider("Variations", variations, 1, 4,
    tool: refresh_cw, tool_tooltip: "Generate",
    value: %"Generated $generated times");
  if (variation & CUI_WELL_ACTION) generated++;
}

static void output(Ui ui) {
  ui.aspect_picker("Aspect ratio", aspect, custom: true);
  int saving = ui.option_action("Save as", %("PNG" "JPG" "WEBP"), format,
                                download, tooltip: "Export");
  if (saving & CUI_WELL_ACTION)
    ui.toast("Export requested",
             description: "This gallery does not write a file.");
  ui.seed_field("Seed", seed, fixed_seed,
    value: fixed_seed ? "Same image each run" : "Random each run");
}
