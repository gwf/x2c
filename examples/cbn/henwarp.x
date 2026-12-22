// Henon warp. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/henwarp.c
import "x2cui" with App, Ui;
#include <math.h>
module { "chrome.x" }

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
  int radius = n / 480;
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
  Plot *plot = xcalloc(1, sizeof *plot);
  Square *square = xcalloc(1, sizeof *square);
  (*square).start(map.length);
  (*square).step(map);
  cui_texture image = 0;
  cui_image_view view = {0};
  bool zoom_controls = false;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool changed = false, restart = false;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        if (chrome_action(ui, CUI_ICON_SKIP_FORWARD, "Step")) {
          (*square).step(map);
          changed = true;
        }
        if (ui.button("Swap axes", variant: ghost, size: chrome_size, selected: map.swap)) {
          map.swap = !map.swap;
          changed = true;
        }
        chrome_panel(ui, "Lattice") {
          if (chrome_reset) {
            map = home;
            zoom_controls = false;
            view = (cui_image_view){0};
            restart = true;
          }
          if (chrome_scrub(ui, "A", map.a, 1.1, 1.4, 0.01, 2)) restart = true;
          if (chrome_scrub(ui, "B", map.b, 0.1, 0.3, 0.01, 2)) restart = true;
          if (chrome_scrub(ui, "Edge", map.length, 21, EDGE, 2, 0)) restart = true;
          ui.checkbox("Zoom controls", zoom_controls);
        }
        chrome_help(ui, "Step folds the lattice. Color tracks the original position. Changing A, B or Edge restarts the square.");
      }
      if (restart) {
        (*square).start(map.length);
        map.length = square.length;
        changed = true;
      }

      // Keep the square phase space at the same scale on both axes.
      cui_vec2 size = ui.viewport_size();
      double side = fmin(size.x, size.y - 2 * chrome_bar_height) * ui.dpi_scale();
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
        draw(*plot, *square, map.swap);
        if (!image) image = ui.image_create(n, n, plot.pixels);
        else cui_image_update(ui, image, 0, 0, n, n, plot.pixels, 0);
      }
      ui.image_viewer(
        "plot", image, n, n, view, width: fill, height: fill,
        no_toolbar: !zoom_controls);
      chrome_footer(ui, String.format("Step %d    %d x %d lattice",
        square.count, square.length, square.length));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
