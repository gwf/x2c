/* Copyright (c) 1995 Gary W. Flake -- Permission granted for any use
   provided that this comment remains unaltered. No warranty is given */

// Lotka-Volterra. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/lotka.c
import "x2cui" with App, Ui, Vec2s;
#include <math.h>

class Population { double fish, sharks; };
typedef struct { double a, b, c, d; } Rates;

// Each encounter costs the fish population and feeds the sharks.
static Population Rates.slope(Rates p, Population v) =>
  Population.new(v.fish * (p.a - p.b * v.sharks),
                 v.sharks * (p.c * v.fish - p.d));

// Take a trial step, then use the average of the two slopes.
static void Rates.step(Rates p, Population &v, double dt) {
  Population first = p.slope(v);
  Population trial = Population.new(
    v.fish + dt * first.fish, v.sharks + dt * first.sharks);
  Population second = p.slope(trial);
  v.fish += 0.5 * dt * (first.fish + second.fish);
  v.sharks += 0.5 * dt * (first.sharks + second.sharks);
}

enum { POINTS = 2500 };
typedef struct {
  Population series[POINTS];
  int count, cursor;
  double peak;
} Trace;

static void Trace.sample(Trace &trace, Rates p) {
  Population v = Population.new(1, 0.2);
  trace.peak = 1;
  for (int i = 0; i < trace.count; i++) {
    p.step(v, 0.1);
    trace.series[i] = v;
    trace.peak = fmax(trace.peak, fmax(v.fish, v.sharks));
    if (v.fish < 0) v.fish = 0;
    if (v.sharks < 0) v.sharks = 0;
  }
}

static void paint(cui_ctx *ctx, cui_rect box, void *data) {
  Ui ui = ctx;
  Trace *trace = *(Trace **)data;
  ui.draw_rect(box, (cui_corners){0}, (cui_color){9, 20, 30, 255});
  float left = box.x + 10, top = box.y + 10;
  float width = box.w - 20, height = box.h - 20;
  float dx = width / (trace.count - 1);
  float cursor = left + trace.cursor * dx;
  ui.draw_line(
    (cui_vec2){cursor, top}, (cui_vec2){cursor, top + height}, 1,
    (cui_color){168, 183, 210, 255});

  static Vec2s path = Vec2s.of([]);
  for (int k = 0; k < 2; k++) {
    cui_color ink = k ? (cui_color){255, 200, 85, 255}
                      : (cui_color){54, 202, 236, 255};
    path.clear();
    for (int i = 0; i < trace.count; i++) {
      Population v = trace.series[i];
      double value = k ? v.sharks : v.fish;
      cui_vec2 point = {
        left + i * dx, top + height * (1 - value / trace.peak)
      };
      path.push(point);
      if (i == trace.cursor) ui.draw_circle(point, 5, ink);
    }
    ui.draw_polyline(path, 2, ink, false);
  }
}

int main(void) {
  App app = auto App.open(
    title: "Lotka-Volterra", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Rates home = {1.5, 1.5, 0.5, 1.5}, p = home;
  static Trace trace;
  Trace *display = &trace;
  bool options = false;
  int span = 0;
  trace.count = 250;
  trace.sample(p);
  while (app.frame()) {
    bool changed = false;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        if (ui.select(
          "span", %("First 250" "All 2500"), span, width: 114))
          changed = true;
        if (ui.button("Step", size: lg))
          trace.cursor = (trace.cursor + 1) % trace.count;
        if (ui.button("Reset", size: lg)) {
          p = home;
          span = 0;
          changed = true;
        }
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) ui.row (width: fill, pad: 4, gap: 6, wrap: true) {
        if (ui.number(
          "a", p.a, 1, 2, decimals: 2, step: 0.05,
          label: "Growth", width: 148)) changed = true;
        if (ui.number(
          "b", p.b, 1, 2, decimals: 2, step: 0.05,
          label: "Feeding", width: 148)) changed = true;
        if (ui.number(
          "c", p.c, 0.25, 1, decimals: 2, step: 0.05,
          label: "Nutrition", width: 148)) changed = true;
        if (ui.number(
          "d", p.d, 1, 2, decimals: 2, step: 0.05,
          label: "Death", width: 148)) changed = true;
      }
      if (changed) {
        trace.count = span ? POINTS : 250;
        trace.cursor = 0;
        trace.sample(p);
      }
      cui_canvas_result hit = ui.canvas(
        "plot", fill, fill, paint, &display, sizeof display);
      if ((hit.pressed || hit.clicked) && hit.rect.w > 20) {
        double x = (hit.mouse.x - 10) / (hit.rect.w - 20);
        trace.cursor = fmin(1, fmax(0, x)) * (trace.count - 1) + 0.5;
        ui.request_redraw();
      }
      Population v = trace.series[trace.cursor];
      ui.row (width: fill, pad: 4, gap: 6, align: center, wrap: true) {
        ui.textf("t %.1f", (trace.cursor + 1) * 0.1);
        ui.text("Fish", color: 0x36caec);
        ui.textf("%.4f", v.fish);
        ui.text("Sharks", color: 0xffc855);
        ui.textf("%.4f", v.sharks);
      }
    }
  }
  return 0;
}
