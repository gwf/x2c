// Henon bifurcations. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/henbif.c
import "x2cui" with App, Ui;
#include "time.x"
#include <math.h>

enum { PIXELS = 1200000 };
typedef struct {
  int width, height, column;
  double r, increment;
  cui_color pixels[PIXELS];
} Diagram;

static void Diagram.mark(Diagram &d, double x) {
  double y = (1.75 - x) / 3.5;
  if (y < 0 || y > 1) return;
  int row = y * (d.height - 1) + 0.5;
  int i = row * d.width + d.column;
  // Frequent returns move a pixel from blue to gold.
  cui_color ink = d.pixels[i];
  d.pixels[i] = ink.b < 50 ? (cui_color){68, 193, 246, 255}
    : (cui_color){fmin(255, ink.r + 42), 209, fmax(68, ink.b - 42), 255};
}

typedef struct { bool vary_b; double a, b; } Henon;

// A divergent transient ends the sweep. A later escape ends one column.
static bool sample(Diagram &d, Henon map) {
  double a = map.vary_b ? map.a : d.r;
  double b = map.vary_b ? d.r : map.b;
  double x = 0, y = 0;
  for (int i = 0; i < 500; i++) {
    double next = a - x * x + b * y;
    y = x; x = next;
    if (fabs(x) > 10) return false;
  }

  // y is part of the state. The cycle test starts with fresh history.
  double prev = 2, z = 3, w = 4;
  double tol = 0.01 / d.height;
  for (int i = 0; i < 2 * d.height; i++) {
    if (fabs(x) > 10) break;
    double next = a - x * x + b * y;
    d.mark(next);
    if (fabs(next - x) < tol || fabs(next - prev) < tol ||
        fabs(next - z) < tol || fabs(next - w) < tol) break;
    w = z; z = prev; prev = x;
    y = x; x = next;
  }
  return true;
}

int main(void) {
  App app = auto App.open(
    title: "Henon bifurcations", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Henon home = {false, 1.29, 0.3}, map = home;
  bool detail = false, options = false;
  static Diagram d;
  cui_texture image = 0;
  cui_image_view view = {0};
  while (app.frame()) {
    bool changed = false;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        if (ui.button(
          map.vary_b ? "Vary B" : "Vary A", size: lg, variant: primary)) {
          map.vary_b = !map.vary_b;
          changed = true;
        }
        if (ui.button("Detail", size: lg, selected: detail)) {
          detail = !detail;
          changed = true;
        }
        if (ui.button("Reset", size: lg)) {
          map = home;
          detail = false;
          changed = true;
        }
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      double low = detail ? (map.vary_b ? 0.2 : 1.0) : 0;
      double high = map.vary_b ? 0.4 : 1.4;
      if (options) ui.row (width: fill, pad: 4, align: center, gap: 8) {
        ui.textf("Range %.1f to %.1f", low, high);
        if (map.vary_b)
          changed = ui.number(
            "a", map.a, 1, 1.4, decimals: 2, step: 0.01,
            label: "Fixed A", width: fill) || changed;
        else
          changed = ui.number(
            "b", map.b, 0, 0.4, decimals: 2, step: 0.01,
            label: "Fixed B", width: fill) || changed;
      }
      cui_vec2 size = ui.viewport_size();
      double w = size.x, h = fmax(1, size.y - 52);
      double scale = fmin(ui.dpi_scale(), sqrt(PIXELS / (w * h)));
      int cols = w * scale, rows = h * scale;
      if (cols < 2 || rows < 2) continue;
      if (changed || d.width != cols || d.height != rows) {
        d.width = cols;
        d.height = rows;
        d.r = low;
        d.increment = (high - low) / (cols - 1);
        d.column = 0;
        for (int i = 0; i < cols * rows; i++)
          d.pixels[i] = (cui_color){8, 20, 35, 255};
        if (image) ui.image_destroy(image);
        image = ui.image_create(cols, rows, d.pixels);
        view = (cui_image_view){0};
      }

      // Publish whole columns in short batches so controls stay responsive.
      if (d.column < cols) {
        double until = Time.monotonic().total_seconds() + 0.005;
        int first = d.column;
        do {
          if (!sample(d, map)) {
            d.column = cols;
            break;
          }
          d.r += d.increment;
          d.column++;
        } while (d.column < cols && Time.monotonic().total_seconds() < until);
        cui_image_update(
          ui, image, first, 0, d.column - first, rows, d.pixels + first,
          cols * sizeof(cui_color));
      }
      ui.image_viewer(
        "plot", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: !options);
      if (d.column < cols) ui.request_redraw();
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
