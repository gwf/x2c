// Bifurcation diagram. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/bifur1d.c
import "x2cui" with App, Ui;
#include "time.x"
#include <math.h>
module { "chrome.x" }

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

enum { PIXELS = 1200000 };
typedef struct {
  int width, height, column;
  double r, increment;
  cui_color pixels[PIXELS];
} Diagram;

static void Diagram.mark(Diagram &d, double x) {
  double y = 1 - x;
  if (y < 0 || y > 1) return;
  int row = y * (d.height - 1) + 0.5;
  int i = row * d.width + d.column;
  // Frequent returns move a pixel from blue to gold.
  cui_color ink = d.pixels[i];
  d.pixels[i] = ink.b < 50 ? (cui_color){68, 193, 246, 255}
    : (cui_color){fmin(255, ink.r + 42), 209, fmax(68, ink.b - 42), 255};
}

// One column follows one orbit. Stop early for periods one through four.
static void sample(Diagram &d, Map1D map) {
  double x = 0.5, r = fmin(d.r, 1);
  for (int i = 0; i < 500; i++) x = map.next(x, r);

  double y = 2, z = 3, w = 4;
  double tol = 0.01 / d.height;
  for (int i = 0; i < 2 * d.height; i++) {
    double next = map.next(x, r);
    d.mark(next);
    if (fabs(next - x) < tol || fabs(next - y) < tol ||
        fabs(next - z) < tol || fabs(next - w) < tol) break;
    w = z; z = y; y = x; x = next;
  }
}

int main(void) {
  App app = auto App.open(
    title: "One-dimensional bifurcations", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Map1D home = {0, 1}, map = home;
  bool detail = false;
  Diagram *d = xcalloc(1, sizeof *d);
  cui_texture image = 0;
  cui_image_view view = {0};
  bool zoom_controls = false;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool changed = false;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        if (ui.select("map", %("Logistic" "Tent" "Sine" "Gaussian"),
                      map.kind, width: 112)) {
          map.aux = map.kind == 3 ? 30 : 1;
          changed = true;
        }
        if (ui.button("Detail", size: chrome_size, variant: ghost, selected: detail)) {
          detail = !detail;
          changed = true;
        }
        chrome_panel(ui, "Rate sweep") {
          if (chrome_reset) {
            map = home;
            zoom_controls = false;
            detail = false;
            changed = true;
          }
          if (map.kind >= 2 &&
              chrome_scrub(ui, map.kind == 2 ? "Frequency" : "Concentration",
                           map.aux, 0.1, 50, 0.1, 1)) changed = true;
          ui.checkbox("Zoom controls", zoom_controls);
        }
        chrome_help(ui, "Each column samples one rate. Gold marks frequent returns. Detail narrows the range to the right edge.");
      }
      double low = detail ? 0.84 : 0, high = 1;
      cui_vec2 size = ui.viewport_size();
      double w = size.x, h = fmax(1, size.y - 2 * chrome_bar_height);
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
          sample(*d, map);
          d.r += d.increment;
          d.column++;
        } while (d.column < cols && Time.monotonic().total_seconds() < until);
        cui_image_update(
          ui, image, first, 0, d.column - first, rows, d.pixels + first,
          cols * sizeof(cui_color));
      }
      ui.image_viewer(
        "plot", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: !zoom_controls);
      if (d.column < cols) ui.request_redraw();
      chrome_footer(ui, String.format("Rate %.2f to %.2f", low, high));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
