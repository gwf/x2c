/* Disposable IDE fixture. Uses ordinary bindings only. */
import "x2cui" with App, Ui, TextField;

int main(void) {
  App app = auto App.open(title: "Shared controls", width: 640, height: 780);
  TextField code = TextField.new(96), locked = TextField.new(32);
  TextField draft = TextField.new(72), title = TextField.new(32);
  TextField note = TextField.new(48);
  code.set("Alpha Beta");
  locked.set("Read only");
  static bool languages[4] = { true }, align[3] = { true };
  static float lo = 10, hi = 50, a = 20, b = 60;
  static int hour = 9, minute = 15, h = 14, m = 5;
  static float xy[2], xyz[3], rgba[4];
  static cui_date due = { 2026, 2, 1 }, day = { 2026, 4, 1 };
  static cui_date_range span, period;
  static cui_color tint = { 30, 45, 60, 255 };
  while (app.frame()) {
    Ui ui = app.ui();
    ui.scroll (id: "controls", width: fill, height: fill) {
      static int confirmations;
      if (ui.confirm_button("Accept sample", confirm_label: "Really accept?", timeout: 8))
        confirmations++;
      ui.label(%"Confirmed $confirmations");
      static float hue;
      static bool green;
      cui_color swatch = {0};
      if (ui.gradient_slider("Sample hue", hue, 0, 360, step: 30, color_out: &swatch) & CUI_WELL_CHANGED)
        green = swatch.g > swatch.r && swatch.g > swatch.b;
      if (green) ui.label("Green on change");
      ui.multi_select("Languages", %("C" "Rust" "Go" "Swift"), languages);
      ui.toggle_group("Align", %("Left" "Center" "Right"), align, exclusive: true);
      ui.range_slider("Bounds", lo, hi, 0, 100);
      ui.histogram_slider("Prices", [1, 3, 5, 2], a, b, 0, 100);
      ui.time_picker("Start", hour, minute, minute_step: 15);
      ui.time_dial("End", h, m, 120);
      ui.date_picker("Due", due);
      ui.calendar("Day", day);
      ui.date_range_picker("Period", period);
      ui.range_calendar("Span", span, 1);
      ui.color_picker("Tint", tint);
      ui.inspector ("Settings") {
        ui.prop_vec2("Point", xy, min: -10, max: 10);
        ui.prop_vec3("Direction", xyz);
        ui.prop_vec4("Weights", rgba, min: 0, max: 1);
        ui.prop_text("Note", note);
      }
      ui.inline_edit("Title", title);
      ui.chat_composer("Draft", draft);
      ui.code_editor("Source", code, height: 150);
      ui.code_editor("Locked", locked, read_only: true, height: 90);
    }
  }
  return 0;
}
