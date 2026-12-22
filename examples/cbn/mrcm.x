// MRCM. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/mrcm.c
import "x2cui" with App, Ui;
#include <math.h>
module { "chrome.x" }

typedef struct { double x, y; } Point;
typedef struct { double a, b, c, d, e, f; } Map2;

static Point Map2.apply(Map2 m, Point p) =>
  (Point){m.a * p.x + m.b * p.y + m.e, m.c * p.x + m.d * p.y + m.f};

// From data/ifscma.txt. Each row is a 2x2 matrix and a translation.
typedef struct { int count; Map2 maps[6]; } System;

static const System systems[] = {
  {3, { // crystal
    {0, -0.5, 0.5, 0, 0.5, 0},
    {0, 0.5, -0.5, 0, 0.5, 0.5},
    {0.5, 0, 0, 0.5, 0.25, 0.5}
  }},
  {3, { // pascal
    {0.5, 0, 0, 0.5, 0, 0},
    {0.5, 0, 0, 0.5, 0.5, 0},
    {0.5, 0, 0, 0.5, 0.25, 0.5}
  }},
  {3, { // carpet
    {0.5, 0, 0, 0.5, 0, 0},
    {0.5, 0, 0, 0.5, 0.5, 0},
    {0, -0.5, 0.5, 0, 1, 0.5}
  }},
  {3, { // ex4
    {0.333, 0, 0, 0.333, 0.333, 0.666},
    {0, 0.333, 1, 0, 0.666, 0},
    {0, -0.333, 1, 0, 0.333, 0}
  }},
  {3, { // island
    {0, 0.577, -0.577, 0, 0.0951, 0.5893},
    {0, 0.577, -0.577, 0, 0.4413, 0.7893},
    {0, 0.577, -0.577, 0, 0.0952, 0.9893}
  }},
  {4, { // fern
    {0.849, 0.037, -0.037, 0.849, 0.075, 0.175},
    {0.197, -0.226, 0.226, 0.197, 0.4, 0.049},
    {-0.15, 0.283, 0.26, 0.237, 0.575, -0.084},
    {0, 0, 0, 0.165, 0.5, 0}
  }},
  {3, { // twig
    {0.387, 0.43, 0.43, -0.387, 0.256, 0.522},
    {0.441, -0.091, -0.009, -0.322, 0.4219, 0.5059},
    {-0.468, 0.02, -0.113, 0.015, 0.4, 0.4}
  }},
  {4, { // pine
    {0.25, 0, 0, 0.9, 0.375, 0},
    {0.65, 0, 0, 0.75, 0.175, 0.25},
    {0, -0.5, 0.25, 0, 0.5, 0.2},
    {0, 0.5, -0.25, 0, 0.5, 0.45}
  }}
};

typedef struct { Point p[7]; } Tile;

// Four corners, then three points for the orientation mark.
static Tile seed(double w, double h) {
  double left = (1 - w) / 2, bottom = (1 - h) / 2;
  return (Tile){{
    {left + w, bottom}, {left, bottom},
    {left, bottom + h}, {left + w, bottom + h},
    {0.5, bottom + 0.1 * h}, {left + 0.1 * h, bottom + 0.1 * h},
    {left + 0.1 * h, bottom + 0.9 * h}
  }};
}

typedef struct { int side; bool mark; cui_color *pixels; } Paper;
static void outline(const Paper &paper, const Tile &tile, int branch);

// Apply every map to the entire seed. Only the leaves are drawn.
static void copy_tiles(
  const System &s, const Tile &tile, int depth, const Paper &out, int branch) {
  if (!depth) {
    outline(out, tile, branch);
    return;
  }
  for (int i = 0; i < s.count; i++) {
    Tile next;
    for (int j = 0; j < 7; j++) next.p[j] = s.maps[i].apply(tile.p[j]);
    copy_tiles(s, next, depth - 1, out, i);
  }
}

static void Paper.line(const Paper &paper, Point a, Point b, cui_color ink) {
  int n = paper.side;
  double dx = b.x - a.x, dy = b.y - a.y;
  int steps = 1 + n * fmax(fabs(dx), fabs(dy));
  for (int i = 0; i <= steps; i++) {
    double t = (double)i / steps;
    int x = n * (0.03 + 0.94 * (a.x + dx * t));
    int y = n * (0.97 - 0.94 * (a.y + dy * t));
    if (x < 1 || y < 1 || x >= n - 1 || y >= n - 1) continue;
    int k = y * n + x;
    paper.pixels[k] = paper.pixels[k - 1] = paper.pixels[k + 1] = ink;
    paper.pixels[k - n] = paper.pixels[k + n] = ink;
  }
}

static void outline(const Paper &paper, const Tile &tile, int branch) {
  cui_color inks[] = {
    {61, 209, 235, 255}, {103, 230, 167, 255},
    {249, 178, 93, 255}, {191, 149, 247, 255}
  };
  for (int i = 0; i < 4; i++)
    paper.line(tile.p[i], tile.p[(i + 1) % 4], inks[branch]);
  if (paper.mark) {
    cui_color mark = {240, 248, 254, 255};
    paper.line(tile.p[4], tile.p[5], mark);
    paper.line(tile.p[5], tile.p[6], mark);
  }
}

int main(void) {
  App app = auto App.open(
    title: "Multiple reduction copier", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  List names = %("Crystal" "Pascal" "Carpet" "Fold" "Island"
                 "Fern" "Twig" "Pine");
  int index = 0;
  double depth = 3;
  enum { MAX_SIDE = 1280 };
  cui_color *pixels = xcalloc(MAX_SIDE * MAX_SIDE, sizeof *pixels);
  Paper paper = {.mark = true, .pixels = pixels};
  cui_texture image = 0;
  cui_image_view view = {0};
  bool zoom_controls = false;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool changed;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        changed = ui.select("maps", names, index, width: 118);
        if (chrome_action(ui, CUI_ICON_HOUSE, "Fit")) view = (cui_image_view){0};
        chrome_panel(ui, "Copies") {
          if (chrome_reset) {
            zoom_controls = false;
            depth = 3;
            paper.mark = true;
            changed = true;
          }
          if (chrome_scrub(ui, "Depth", depth, 0, 6, 1, 0)) changed = true;
          if (ui.checkbox("Show orientation mark", paper.mark)) changed = true;
          ui.checkbox("Show zoom controls", zoom_controls);
        }
        chrome_help(ui, "Each step shrinks and copies the entire figure. "
                         "Increase Depth and track rotation with the white L.");
      }
      cui_vec2 size = ui.viewport_size();
      double side = fmin(size.x, size.y - 2 * chrome_bar_height);
      int n = fmin(MAX_SIDE, fmax(2, ui.dpi_scale()) * side);
      if (n <= 0) continue;
      if (changed || n != paper.side) {
        if (image) ui.image_destroy(image);
        paper.side = n;
        for (int i = 0; i < n * n; i++)
          pixels[i] = (cui_color){6, 18, 32, 255};
        Tile box = seed(1, 1);
        copy_tiles(systems[index], box, depth, paper, 0);
        image = ui.image_create(n, n, pixels);
        view = (cui_image_view){0};
      }
      ui.image_viewer("tiles", image, n, n, view, width: fill, height: fill,
                      no_toolbar: !zoom_controls);
      chrome_footer(ui, String.format("Depth %.0f    %.0f copies", depth,
                                     pow(systems[index].count, depth)));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
