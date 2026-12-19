// One-dimensional map. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/gen1d.c
import "x2cui" with App, Ui, Vec2s;
#include <math.h>

// Try changing one recurrence, then run the same starting point again.
typedef struct { int kind; double aux; } Map1D;

static double Map1D.next(Map1D map, double x, double r) {
  switch (map.kind) {
    case 1: return x <= 0.5 ? 2 * r * x : 2 * r * (1 - x);
    case 2: return sin(x * acos(-1) * map.aux * 2 * r) * 0.5 + 0.5;
    case 3: return r * exp(-map.aux * (x - 0.5) * (x - 0.5));
    default: return 4 * r * x * (1 - x);
  }
}

typedef struct {
  Map1D map;
  double r, start, skip;
  double count;
  int cursor;
  double values[400];
} Orbit;

// Store the first reported value after all skipped iterations.
static void Orbit.sample(Orbit &orbit) {
  double x = orbit.start;
  for (int i = 0; i < orbit.skip; i++) x = orbit.map.next(x, orbit.r);
  for (int i = 0; i < orbit.count; i++) {
    x = orbit.map.next(x, orbit.r);
    orbit.values[i] = x;
  }
}

static void paint(cui_ctx *ctx, cui_rect box, void *data) {
  Ui ui = ctx;
  Orbit *orbit = data;
  ui.draw_rect(box, (cui_corners){0}, (cui_color){9, 20, 30, 255});
  static Vec2s path = Vec2s.of([]);
  path.clear();
  float left = box.x + 10, top = box.y + 10;
  float width = box.w - 20, height = box.h - 20;
  for (int i = 0; i <= 4; i++) {
    float y = top + height * i / 4;
    ui.draw_line(
      (cui_vec2){left, y}, (cui_vec2){left + width, y}, 1,
      (cui_color){44, 62, 84, 255});
  }
  cui_vec2 focus = {0};
  cui_color gold = {255, 200, 85, 255};
  for (int i = 0; i < orbit.count; i++) {
    cui_vec2 point = {
      left + width * i / (orbit.count - 1),
      top + (1 - orbit.values[i]) * height
    };
    path.push(point);
    if (orbit.count <= 60)
      ui.draw_circle(point, 3, (cui_color){54, 202, 236, 255});
    if (i == orbit.cursor) focus = point;
  }
  ui.draw_polyline(path, 2, (cui_color){54, 202, 236, 255}, false);
  ui.draw_line(
    (cui_vec2){focus.x, top}, (cui_vec2){focus.x, top + height}, 1, gold);
  ui.draw_circle(focus, 6, gold);
}

int main(void) {
  App app = auto App.open(
    title: "One-dimensional map", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Orbit home = {{0, 1}, 1, 0.123456, 0, 10}, orbit = home;
  bool options = false;
  orbit.sample();
  while (app.frame()) {
    bool changed = false;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        if (ui.select(
          "map", %("Logistic" "Tent" "Sine" "Gaussian"), orbit.map.kind,
          width: 118)) {
          orbit.map.aux = orbit.map.kind == 3 ? 30 : 1;
          changed = true;
        }
        if (ui.button("Step", size: lg))
          orbit.cursor = (orbit.cursor + 1) % (int)orbit.count;
        if (ui.button("Reset", size: lg)) {
          orbit = home;
          changed = true;
        }
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) ui.column (width: fill, pad: 4, gap: 4) {
        ui.row (width: fill, gap: 6) {
          if (ui.number(
            "r", orbit.r, 0, 1, step: 0.01, decimals: 3, label: "Rate",
            width: fill)) changed = true;
          if (ui.number(
            "start", orbit.start, 0, 1, step: 0.01, decimals: 6,
            label: "Start", width: fill)) changed = true;
        }
        ui.row (width: fill, gap: 6) {
          if (ui.number(
            "count", orbit.count, 2, 400, label: "Points", width: fill))
            changed = true;
          if (ui.number(
            "skip", orbit.skip, 0, 2000, label: "Skip", width: fill))
            changed = true;
        }
        if (orbit.map.kind >= 2 && ui.number(
          "aux", orbit.map.aux, 0.1, 50, step: 0.1, decimals: 1, label: "Aux",
          width: fill)) changed = true;
      }
      if (changed) {
        orbit.cursor = 0;
        orbit.sample();
      }
      cui_canvas_result hit = ui.canvas(
        "plot", fill, fill, paint, &orbit, sizeof orbit);
      if ((hit.pressed || hit.clicked) && hit.rect.w > 20) {
        double x = (hit.mouse.x - 10) / (hit.rect.w - 20);
        orbit.cursor = fmin(1, fmax(0, x)) * (orbit.count - 1) + 0.5;
        ui.request_redraw();
      }
      ui.textf(
        "x[%d] = %.6f    Rate %.3f", (int)orbit.skip + orbit.cursor + 1,
        orbit.values[orbit.cursor], orbit.r);
    }
  }
  return 0;
}
