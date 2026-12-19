// Controlling chaos. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/hencon.c
import "x2cui" with App, Ui, Vec2s;
#include <math.h>

enum { SKIP = 100, POINTS = 300 };
typedef struct {
  double on, off, again, limit;
  bool enabled;
} Control;

typedef struct { double x, y, p; } Sample;
typedef struct {
  Sample series[POINTS];
  Control control;
  int cursor;
} Trace;

// Find the fixed point and its unstable and stable directions. Project
// onto the unstable direction to calculate the OGY feedback gains.
static void Trace.sample(Trace &trace, double a, double b) {
  double fixed = 0.5 * ((b - 1) + sqrt((b - 1) * (b - 1) + 4 * a));
  double lu = -fixed - sqrt(fixed * fixed + b);
  double ls = -fixed + sqrt(fixed * fixed + b);
  double ux = lu / sqrt(lu * lu + 1), uy = 1 / sqrt(lu * lu + 1);
  double sx = ls / sqrt(ls * ls + 1), sy = 1 / sqrt(ls * ls + 1);
  double gx = 1 / (ux - sx * uy / sy), gy = -gx * sx / sy;
  double kx = gx * -lu / gx, ky = gy * -lu / gx;

  // Replay the original Mac seed 0 pair on every platform.
  double x = -0.046201629843562846, y = 0.016244090441614387;
  Control c = trace.control;
  for (int i = -SKIP; i < POINTS; i++) {
    double p = 0;
    if (c.enabled && ((i >= c.on && i < c.off) || i >= c.again)) {
      p = kx * (x - fixed) + ky * (y - fixed);
      if (fabs(p) > c.limit) p = 0;
    }
    double next = a - x * x + b * y + p;
    y = x;
    x = next;
    if (i >= 0) trace.series[i] = (Sample){x, y, p};
  }
}

static void paint(cui_ctx *ctx, cui_rect box, void *data) {
  Ui ui = ctx;
  Trace *trace = data;
  Control c = trace.control;
  ui.draw_rect(box, (cui_corners){0}, (cui_color){9, 20, 30, 255});
  float left = box.x + 8, top = box.y + 8;
  float dx = (box.w - 16) / (POINTS - 1), height = box.h - 16;
  if (c.enabled) {
    cui_color shade = {21, 66, 72, 255};
    ui.draw_rect(
      (cui_rect){left + dx * c.on, top, dx * (c.off - c.on), height},
      (cui_corners){0}, shade);
    ui.draw_rect(
      (cui_rect){left + dx * c.again, top, dx * (POINTS - c.again), height},
      (cui_corners){0}, shade);
  }
  float cursor = left + dx * trace.cursor;
  ui.draw_line(
    (cui_vec2){cursor, top}, (cui_vec2){cursor, top + height}, 1,
    (cui_color){168, 183, 210, 255});
  static Vec2s path = Vec2s.of([]);
  for (int k = 0; k < 2; k++) {
    cui_color ink = k ? (cui_color){255, 200, 85, 255}
                      : (cui_color){54, 202, 236, 255};
    path.clear();
    for (int i = 0; i < POINTS; i++) {
      Sample s = trace.series[i];
      double y = k ? 0.84 - 0.15 * s.p / c.limit : 0.33 - 0.18 * s.x;
      cui_vec2 point = {left + dx * i, top + height * y};
      if (i == trace.cursor) ui.draw_circle(point, 4, ink);
      path.push(point);
    }
    ui.draw_polyline(path, 1.5, ink, false);
  }
}

int main(void) {
  App app = auto App.open(
    title: "Henon control", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Control home = {50, 100, 200, 0.2, true}, c = home;
  Trace trace = {.control = home};
  trace.sample(1.29, 0.3);
  bool options = false;
  while (app.frame()) {
    bool changed = false;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        if (ui.button("Control", size: lg, selected: c.enabled)) {
          c.enabled = !c.enabled;
          changed = true;
        }
        if (ui.button("Step", size: lg))
          trace.cursor = (trace.cursor + 1) % POINTS;
        if (ui.button("Reset", size: lg)) {
          c = home;
          trace.cursor = 0;
          changed = true;
        }
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) ui.column (width: fill, pad: 4, gap: 4) {
        ui.row (width: fill, gap: 6) {
          if (ui.number(
            "on", c.on, 0, c.off, step: 5, label: "On", width: fill))
            changed = true;
          if (ui.number(
            "off", c.off, c.on, c.again, step: 5, label: "Off", width: fill))
            changed = true;
        }
        ui.row (width: fill, gap: 6) {
          if (ui.number(
            "again", c.again, c.off, POINTS, step: 5, label: "On again",
            width: fill)) changed = true;
          if (ui.number(
            "limit", c.limit, 0.01, 0.4, step: 0.01, decimals: 2,
            label: "Limit", width: fill)) changed = true;
        }
      }
      if (changed) {
        trace.control = c;
        trace.sample(1.29, 0.3);
      }
      cui_canvas_result hit = ui.canvas(
        "plot", fill, fill, paint, &trace, sizeof trace);
      if ((hit.pressed || hit.clicked) && hit.rect.w > 16) {
        double x = (hit.mouse.x - 8) / (hit.rect.w - 16);
        trace.cursor = fmin(1, fmax(0, x)) * (POINTS - 1) + 0.5;
        ui.request_redraw();
      }
      Sample s = trace.series[trace.cursor];
      ui.row (width: fill, pad: 4, gap: 6, align: center, wrap: true) {
        ui.textf("t %d", trace.cursor + 1);
        ui.text("x", color: 0x36caec);
        ui.textf("%.5f", s.x);
        ui.text("Force", color: 0xffc855);
        ui.textf("%.5f", s.p);
      }
    }
  }
  return 0;
}
