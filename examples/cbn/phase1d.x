// Cobweb diagram. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/phase1d.c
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
  double count, dx;
} Orbit;

static cui_vec2 place(cui_rect box, double x, double y) =>
  (cui_vec2){box.x + box.w * x, box.y + box.h * (1 - y)};

// Put a small arrow in the middle of each long segment.
static void segment(Ui ui, cui_vec2 a, cui_vec2 b, cui_color color) {
  ui.draw_line(a, b, 1.5, color);
  double dx = b.x - a.x, dy = b.y - a.y;
  double length = sqrt(dx * dx + dy * dy);
  if (length < 16) return;
  dx *= 5 / length;
  dy *= 5 / length;
  double x = (a.x + b.x) / 2, y = (a.y + b.y) / 2;
  cui_vec2 tip = {x + dx, y + dy};
  ui.draw_line(tip, (cui_vec2){x - dy, y + dx}, 2, color);
  ui.draw_line(tip, (cui_vec2){x + dy, y - dx}, 2, color);
}

// Move vertically to the map, then horizontally to the diagonal.
static void trace(Ui ui, cui_rect box, Orbit orbit, double x, cui_color ink) {
  for (int i = 0; i < orbit.skip; i++) x = orbit.map.next(x, orbit.r);
  ui.draw_circle(place(box, x, x), 4, ink);
  for (int i = 0; i < orbit.count; i++) {
    double y = orbit.map.next(x, orbit.r);
    segment(ui, place(box, x, x), place(box, x, y), ink);
    segment(ui, place(box, x, y), place(box, y, y), ink);
    x = y;
  }
  ui.draw_circle(place(box, x, x), 7, ink);
}

static void paint(cui_ctx *ctx, cui_rect box, void *data) {
  Ui ui = ctx;
  Orbit *orbit = data;
  ui.draw_rect(box, (cui_corners){0}, (cui_color){9, 20, 30, 255});
  box = (cui_rect){box.x + 10, box.y + 10, box.w - 20, box.h - 20};
  static Vec2s curve = Vec2s.of([]);
  curve.clear();
  for (int i = 0; i <= 800; i++) {
    double x = i / 800.0;
    curve.push(place(box, x, orbit.map.next(x, orbit.r)));
  }
  ui.draw_polyline(curve, 3, (cui_color){157, 185, 228, 255}, false);
  ui.draw_line(
    place(box, 0, 0), place(box, 1, 1), 1, (cui_color){152, 162, 191, 255});
  trace(ui, box, *orbit, orbit.start, (cui_color){34, 212, 225, 255});
  if (orbit.dx > 0)
    trace(
      ui, box, *orbit, orbit.start + orbit.dx, (cui_color){255, 188, 69, 255});
}

int main(void) {
  App app = auto App.open(
    title: "Cobweb diagram", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Orbit home = {{0, 1}, 1, 0.123456, 0, 10}, orbit = home;
  bool options = false;
  while (app.frame()) {
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        if (ui.select(
          "map", %("Logistic" "Tent" "Sine" "Gaussian"), orbit.map.kind,
          width: 118)) orbit.map.aux = orbit.map.kind == 3 ? 30 : 1;
        if (ui.button("Step", size: lg))
          orbit.count = orbit.count >= 60 ? 1 : orbit.count + 1;
        if (ui.button("Reset", size: lg)) orbit = home;
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) ui.column (width: fill, pad: 4, gap: 4) {
        ui.row (width: fill, gap: 6) {
          ui.number(
            "r", orbit.r, 0, 1, step: 0.01, decimals: 3, label: "Rate",
            width: fill);
          ui.number(
            "start", orbit.start, 0, 0.9, step: 0.01, decimals: 6,
            label: "Start", width: fill);
        }
        ui.row (width: fill, gap: 6) {
          ui.number(
            "count", orbit.count, 1, 60, label: "Points", width: fill);
          ui.number(
            "skip", orbit.skip, 0, 2000, label: "Skip", width: fill);
        }
        if (orbit.map.kind >= 2) ui.number(
          "aux", orbit.map.aux, 0.1, 50, step: 0.1, decimals: 1, label: "Aux",
          width: fill);
        ui.number(
          "dx", orbit.dx, 0, 0.1, step: 0.001, decimals: 5,
          label: "Second orbit offset", width: fill);
      }
      ui.canvas("plot", fill, fill, paint, &orbit, sizeof orbit);
      ui.textf("Steps %d    Rate %.3f", (int)orbit.count, orbit.r);
    }
  }
  return 0;
}
