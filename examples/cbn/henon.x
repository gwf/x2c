// Henon attractor. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/henon.c
import "x2cui" with App, Ui;
#include <math.h>
module { "chrome.x" }

enum { SIDE = 1200, HISTORY = 20 };
typedef struct {
  int size;
  cui_color pixels[SIDE * SIDE];
} Plot;
typedef struct { double a, b, delay; bool swap, dense; } Henon;

static cui_color point_color(double t) =>
  (cui_color){54 + 200 * t, 165 + 70 * t, 250 - 155 * t, 255};

static void Plot.mark(Plot &plot, double x, double y, double t) {
  if (fabs(x) >= 1.75 || fabs(y) >= 1.75) return;
  int n = plot.size;
  int col = (x + 1.75) * (n - 1) / 3.5 + 0.5;
  int row = (1.75 - y) * (n - 1) / 3.5 + 0.5;
  int radius = n / 400;
  cui_color ink = chrome_color(t, point_color(t));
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
  Plot *plot = xcalloc(1, sizeof *plot);
  cui_texture image = 0;
  cui_image_view view = {0};
  bool zoom_controls = false;
  chrome_colors();
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool changed = chrome_recolor;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        if (ui.button("Dense", variant: ghost, size: chrome_size, selected: map.dense)) {
          map.dense = !map.dense;
          changed = true;
        }
        if (ui.button("Swap axes", variant: ghost, size: chrome_size, selected: map.swap)) {
          map.swap = !map.swap;
          changed = true;
        }
        chrome_panel(ui, "Attractor") {
          if (chrome_reset) {
            map = home;
            zoom_controls = false;
            view = (cui_image_view){0};
            changed = true;
          }
          if (chrome_scrub(ui, "A", map.a, 1.1, 1.4, 0.01, 2)) changed = true;
          if (chrome_scrub(ui, "B", map.b, 0.1, 0.3, 0.01, 2)) changed = true;
          if (chrome_scrub(ui, "Delay", map.delay, 1, HISTORY, 1, 0)) changed = true;
          ui.checkbox("Zoom controls", zoom_controls);
        }
        chrome_help(ui, "Each point pairs x with an earlier x. Set Delay to 2. Dense shows 20,000 points instead of 1,000.");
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
        draw(*plot, map);
        if (!image) image = ui.image_create(n, n, plot.pixels);
        else cui_image_update(ui, image, 0, 0, n, n, plot.pixels, 0);
      }
      ui.image_viewer(
        "plot", image, n, n, view, width: fill, height: fill,
        no_toolbar: !zoom_controls);
      if (!chrome_index)
        for (int i = 0; i < 100; i++) chrome_palette.colors[i] = point_color(i / 99.0);
      chrome_footer(ui, String.format("Delay %.0f", map.delay));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
