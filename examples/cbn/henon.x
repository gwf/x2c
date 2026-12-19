// Henon attractor. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/henon.c
import "x2cui" with App, Ui;
#include <math.h>

enum { SIDE = 1200, HISTORY = 20 };
typedef struct {
  int size;
  cui_color pixels[SIDE * SIDE];
} Plot;
typedef struct { double a, b, delay; bool swap, dense; } Henon;

static void Plot.mark(Plot &plot, double x, double y, double t) {
  if (fabs(x) >= 1.75 || fabs(y) >= 1.75) return;
  int n = plot.size;
  int col = (x + 1.75) * (n - 1) / 3.5 + 0.5;
  int row = (1.75 - y) * (n - 1) / 3.5 + 0.5;
  int radius = n / 400;
  cui_color ink = {54 + 200 * t, 165 + 70 * t, 250 - 155 * t, 255};
  for (int i = row - radius; i <= row + radius; i++)
    for (int j = col - radius; j <= col + radius; j++)
      if (i >= 0 && j >= 0 && i < n && j < n) plot.pixels[i * n + j] = ink;
}

// Pair each new value with the oldest value in the delay line.
static void draw(Plot &plot, Henon map) {
  // Replay the original Mac starting pair, even in the browser.
  double x = 0.068037543352693325, y = -0.021123414672911164;
  double history[HISTORY];
  int delay = map.delay, head = 0, skip = 100 + delay;
  int points = map.dense ? 20000 : 1000;
  for (int i = 0; i < skip + points; i++) {
    history[head] = x;
    head = (head + 1) % delay;
    double next = map.a - x * x + map.b * y;
    y = x;
    x = next;
    if (i < skip) continue;
    double old = history[head];
    plot.mark(map.swap ? old : x, map.swap ? x : old,
              (i - skip) / (double)points);
  }
}

int main(void) {
  App app = auto App.open(
    title: "Henon attractor", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Henon home = {1.29, 0.3, 1, true, false}, map = home;
  bool options = false;
  static Plot plot;
  cui_texture image = 0;
  cui_image_view view = {0};
  while (app.frame()) {
    bool changed = false;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        if (ui.button("Dense", size: lg, selected: map.dense)) {
          map.dense = !map.dense;
          changed = true;
        }
        if (ui.button("Swap", size: lg)) {
          map.swap = !map.swap;
          changed = true;
        }
        if (ui.button("Reset", size: lg)) {
          map = home;
          view = (cui_image_view){0};
          changed = true;
        }
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) ui.column (width: fill, pad: 4, gap: 4) {
        ui.row (width: fill, gap: 6) {
          if (ui.number(
            "a", map.a, 1.1, 1.4, decimals: 2, step: 0.01,
            label: "A", width: fill)) changed = true;
          if (ui.number(
            "b", map.b, 0.1, 0.3, decimals: 2, step: 0.01,
            label: "B", width: fill)) changed = true;
        }
        if (ui.number(
          "delay", map.delay, 1, HISTORY, label: "Delay", width: fill))
          changed = true;
      }

      // Keep the square phase space at the same scale on both axes.
      cui_vec2 size = ui.viewport_size();
      double side = fmin(size.x, size.y - 52) * ui.dpi_scale();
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
        draw(plot, map);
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
