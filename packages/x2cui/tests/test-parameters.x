import "x2cui" with Offscreen, Ui;
#include "test-support.x"
#include "../../../unittest/test-macros.x"

typedef struct Settings { bool trails; float speed; int mode; cui_color tint; } Settings;

static bool edit(Offscreen screen, Settings &settings) {
  screen.begin();
  Ui ui = screen.ui();
  bool changed = ui.parameters("test", settings,
    speed: {label: "Speed", min: 0, max: 10, step: 0.1f, suffix: "px"},
    mode: {items: %("One" "Two")}, tint: {visible: settings.trails});
  screen.end();
  return changed;
}

static void live_parameters(void) {
  Offscreen screen = auto Offscreen.open(480, 220);
  Settings settings = {};
  Ui ui = screen.ui();
  EXPECT_FALSE(edit(screen, settings));
  // At 480 points the inspector uses side-by-side labels and editors.
  ui.input_mouse_move(210, 18);
  edit(screen, settings);
  ui.input_mouse_button(left, true);
  bool changed = edit(screen, settings);
  ui.input_mouse_button(left, false);
  changed |= edit(screen, settings);
  EXPECT_TRUE(changed);
  EXPECT_TRUE(settings.trails);
  EXPECT_FALSE(edit(screen, settings));
  ui.input_mouse_move(48, 54);
  edit(screen, settings);
  ui.input_mouse_button(left, true);
  edit(screen, settings);
  ui.input_mouse_move(80, 54);
  edit(screen, settings);
  ui.input_mouse_move(210, 54);
  EXPECT_TRUE(edit(screen, settings));
  ui.input_mouse_button(left, false);
  edit(screen, settings);
  EXPECT_TRUE(settings.speed > 0 && settings.speed <= 10);
  EXPECT_TRUE(settings.trails);
  EXPECT_INT_EQ(settings.mode, 0);
}

static void separate_records(void) {
  Offscreen screen = auto Offscreen.open(480, 400);
  Ui ui = screen.ui();
  Settings records[2] = {};
  int next = 0;
  screen.begin();
  EXPECT_FALSE(ui.parameters("first", records[next++]));
  EXPECT_FALSE(ui.parameters("second", records[next++]));
  screen.end();
  EXPECT_INT_EQ(next, 2);
}

int main(void) {
  TestHarness_begin();
  $test.run(live_parameters);
  $test.run(separate_records);
  return TestHarness_finish();
}
