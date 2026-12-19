// Henon warp. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/henwarp.c
import "x2cui" with App, Ui;
#include <math.h>

enum { SIDE = 1200, EDGE = 301 };
typedef struct {
  int size;
  cui_color pixels[SIDE * SIDE];
} Plot;
typedef struct { double a, b, length; bool swap; } Henon;
typedef struct { double x, y; } Point;
typedef struct {
  int length, count;
  Point points[EDGE * EDGE];
} Square;

// Retain the original lattice spacing regardless of screen resolution.
static void Square.start(Square &s, int length) {
  length += length % 2 == 0;
  s.length = length;
  s.count = 0;
  double spacing = 3.5 / 479;
  for (int i = 0; i < length; i++)
    for (int j = 0; j < length; j++)
      s.points[i * length + j] = (Point){
        spacing * (-0.5 * length + j), spacing * (-0.5 * length + i)
      };
}

// Apply the map once to every point. Keep the lattice order so a point
// keeps its original color through every stretch and fold.
static void Square.step(Square &s, Henon map) {
  for (int i = 0; i < s.length * s.length; i++) {
    Point p = s.points[i];
    s.points[i] = (Point){map.a - p.x * p.x + map.b * p.y, p.x};
  }
  s.count++;
}

static void Plot.mark(Plot &plot, double x, double y, cui_color ink) {
  if (fabs(x) >= 1.75 || fabs(y) >= 1.75) return;
  int n = plot.size;
  int col = (x + 1.75) * (n - 1) / 3.5 + 0.5;
  int row = (1.75 - y) * (n - 1) / 3.5 + 0.5;
  int radius = n / 560;
  for (int i = row - radius; i <= row + radius; i++)
    for (int j = col - radius; j <= col + radius; j++)
      if (i >= 0 && j >= 0 && i < n && j < n) plot.pixels[i * n + j] = ink;
}

static void draw(Plot &plot, Square &s, bool swap) {
  for (int i = 0; i < s.length; i++)
    for (int j = 0; j < s.length; j++) {
      double u = j / (double)s.length, v = i / (double)s.length;
      cui_color ink = {45 + 210 * v, 96 + 155 * u, 248 - 191 * v, 255};
      Point p = s.points[i * s.length + j];
      plot.mark(swap ? p.y : p.x, swap ? p.x : p.y, ink);
    }
}

int main(void) {
  App app = auto App.open(
    title: "Henon warp", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Henon home = {1.29, 0.3, 301, true}, map = home;
  bool options = false;
  static Plot plot;
  static Square square;
  square.start(map.length);
  square.step(map);
  cui_texture image = 0;
  cui_image_view view = {0};
  while (app.frame()) {
    bool changed = false, restart = false;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        if (ui.button("Step", size: lg, variant: primary)) {
          square.step(map);
          changed = true;
        }
        if (ui.button("Swap", size: lg)) {
          map.swap = !map.swap;
          changed = true;
        }
        if (ui.button("Reset", size: lg)) {
          map = home;
          view = (cui_image_view){0};
          restart = true;
        }
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) ui.column (width: fill, pad: 4, gap: 4) {
        ui.row (width: fill, gap: 6) {
          if (ui.number(
            "a", map.a, 1.1, 1.4, decimals: 2, step: 0.01,
            label: "A", width: fill)) restart = true;
          if (ui.number(
            "b", map.b, 0.1, 0.3, decimals: 2, step: 0.01,
            label: "B", width: fill)) restart = true;
        }
        if (ui.number(
          "length", map.length, 21, EDGE, step: 2, label: "Edge",
          width: fill)) restart = true;
      }
      if (restart) {
        square.start(map.length);
        changed = true;
      }
      ui.textf("Step %d    %d x %d lattice", square.count,
               square.length, square.length);

      // Keep the square phase space at the same scale on both axes.
      cui_vec2 size = ui.viewport_size();
      double side = fmin(size.x, size.y - 74) * ui.dpi_scale();
      int n = fmin(SIDE, fmax(480, side));
      if (plot.size != n) {
        plot.size = n;
        if (image) ui.image_destroy(image);
        image = 0;
        view = (cui_image_view){0};
      }
      if (!image || changed) {
        for (int i = 0; i < n * n; i++)
          plot.pixels[i] = (cui_color){8, 20, 35, 255};
        draw(plot, square, map.swap);
        if (!image) image = ui.image_create(n, n, plot.pixels);
        else cui_image_update(ui, image, 0, 0, n, n, plot.pixels, 0);
      }
      ui.image_viewer(
        "plot", image, n, n, view, width: fill, height: fill,
        no_toolbar: !options);
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
