// Iterated maps. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/ifs.c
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
  {4, { // fern
    {0.849, 0.037, -0.037, 0.849, 0.075, 0.175},
    {0.197, -0.226, 0.226, 0.197, 0.4, 0.049},
    {-0.15, 0.283, 0.26, 0.237, 0.575, -0.084},
    {0, 0, 0, 0.165, 0.5, 0}
  }},
  {5, { // tree
    {0.195, -0.488, 0.344, 0.443, 0.4431, 0.2453},
    {0.462, 0.414, -0.252, 0.361, 0.2511, 0.5692},
    {-0.058, -0.07, 0.453, -0.111, 0.5976, 0.0969},
    {-0.035, 0.07, -0.469, -0.022, 0.4884, 0.5069},
    {-0.637, 0, 0, 0.501, 0.8562, 0.2513}
  }},
  {3, { // twig
    {0.387, 0.43, 0.43, -0.387, 0.256, 0.522},
    {0.441, -0.091, -0.009, -0.322, 0.4219, 0.5059},
    {-0.468, 0.02, -0.113, 0.015, 0.4, 0.4}
  }},
  {4, { // weed
    {0.5, 0, 0, 0.75, 0.25, 0},
    {0.25, -0.2, 0.1, 0.3, 0.25, 0.5},
    {0.25, 0.2, -0.1, 0.3, 0.5, 0.4},
    {0.2, 0, 0, 0.3, 0.4, 0.55}
  }},
  {4, { // pine
    {0.25, 0, 0, 0.9, 0.375, 0},
    {0.65, 0, 0, 0.75, 0.175, 0.25},
    {0, -0.5, 0.25, 0, 0.5, 0.2},
    {0, 0.5, -0.25, 0, 0.5, 0.45}
  }},
  {3, { // dragon
    {0, 0.577, -0.577, 0, 0.0951, 0.5893},
    {0, 0.577, -0.577, 0, 0.4413, 0.7893},
    {0, 0.577, -0.577, 0, 0.0952, 0.9893}
  }},
  {3, { // pascal
    {0.5, 0, 0, 0.5, 0, 0},
    {0.5, 0, 0, 0.5, 0.5, 0},
    {0.5, 0, 0, 0.5, 0.25, 0.5}
  }},
  {5, { // snowflake
    {0.382, 0, 0, 0.382, 0.3072, 0.619},
    {0.382, 0, 0, 0.382, 0.6033, 0.4044},
    {0.382, 0, 0, 0.382, 0.0139, 0.4044},
    {0.382, 0, 0, 0.382, 0.1253, 0.0595},
    {0.382, 0, 0, 0.382, 0.492, 0.0595}
  }}
};

typedef struct {
  unsigned seed;
  double probability[6];
  Point p;
} Orbit;

static double Orbit.sample(Orbit &o) {
  o.seed = 1664525 * o.seed + 1013904223;
  return (o.seed >> 1) / 2147483648.0;
}

// Weight each map by the area it covers. Keep even a line in the game.
static Orbit start(const System &s) {
  Orbit o = {.seed = 73};
  double sum = 0;
  for (int i = 0; i < s.count; i++) {
    Map2 m = s.maps[i];
    o.probability[i] = fmax(0.01, fabs(m.a * m.d - m.b * m.c));
    sum += o.probability[i];
  }
  for (int i = 0; i < s.count; i++) o.probability[i] /= sum;
  o.p.x = o.sample();
  o.p.y = o.sample();
  return o;
}

static Point Orbit.step(Orbit &o, const System &s) {
  double r = o.sample(), sum = o.probability[0];
  int i = 0;
  while (sum < r && i + 1 < s.count) sum += o.probability[++i];
  o.p = s.maps[i].apply(o.p);
  return o.p;
}

typedef struct { double scale, x, y; } Frame;

// Estimate the bounds with a copy of the orbit, leaving the sequence alone.
static Frame fit(Orbit o, const System &s, int w, int h) {
  double x0 = o.p.x, x1 = x0, y0 = o.p.y, y1 = y0;
  for (int i = 0; i < 5000; i++) {
    Point p = o.step(s);
    x0 = fmin(x0, p.x);
    x1 = fmax(x1, p.x);
    y0 = fmin(y0, p.y);
    y1 = fmax(y1, p.y);
  }
  double k = 0.92 * fmin(w / (x1 - x0), h / (y1 - y0));
  return (Frame){k, (w - k * (x1 + x0)) / 2, (h + k * (y1 + y0)) / 2};
}

enum { PIXELS = 1200000, SAMPLES = 800000 };

static cui_color ink(double t) {
  if (chrome_index == 1)
    return (cui_color){108 + 142 * t, 93 + 109 * t, 238 - 103 * t, 255};
  return chrome_color(t, (cui_color){35 + 199 * t * t, 152 + 100 * t, 212 - 137 * t, 255});
}

int main(void) {
  App app = auto App.open(
    title: "Iterated maps", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  List names = %("Fern" "Tree" "Twig" "Weed" "Pine" "Dragon" "Pascal"
                 "Snowflake");
  cui_color *pixels = xcalloc(PIXELS, sizeof *pixels);
  cui_texture image = 0;
  cui_image_view view = {0};
  int index = 0, w = 0, h = 0, count = 0;
  bool running = true;
  double batch = 10000;
  chrome_colors();
  for (int i = 0; i < 100; i++) chrome_palette.colors[i] = ink(i / 99.0);
  Frame frame;
  Orbit orbit;

  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    if (chrome_recolor && chrome_index < 2)
      for (int i = 0; i < 100; i++) chrome_palette.colors[i] = ink(i / 99.0);
    bool step, reset;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_transport(ui, running, step, reset);
        chrome_panel(ui, "Iterated maps") {
          if (chrome_reset) {
            index = 0;
            batch = 10000;
            reset = true;
          }
          if (ui.select("maps", names, index, width: fill)) reset = true;
          chrome_scrub(ui, "Points per frame", batch, 1, 10000, 100, 0);
        }
        chrome_help(ui, "Switch maps in Parameters. Each point comes from a random "
                         "transformation of the previous one. Step adds one point.");
      }
      cui_vec2 size = ui.viewport_size();
      double height = fmax(1, size.y - 2 * chrome_bar_height);
      double dpi = fmin(ui.dpi_scale(), sqrt(PIXELS / (size.x * height)));
      int cols = size.x * dpi, rows = height * dpi;
      if (reset || (count == SAMPLES && (running || step))) {
        count = 0;
        view = (cui_image_view){0};
        running = !step;
        reset = true;
      }
      int end = count + (step ? 1 : running ? (int)batch : 0);
      if (end > SAMPLES) end = SAMPLES;
      const System *s = &systems[index];
      if (cols != w || rows != h) {
        if (image) ui.image_destroy(image);
        image = 0;
        w = cols;
        h = rows;
      }
      // Reproject exactly the same prefix on resize, even while paused.
      if (reset || !image) {
        orbit = start(*s);
        for (int i = 0; i < 50; i++) orbit.step(*s);
        frame = fit(orbit, *s, w, h);
        for (int i = 0; i < w * h; i++) pixels[i] = (cui_color){7, 17, 32, 255};
        count = 0;
      }
      if (chrome_recolor) {
        for (int y = 0; y < h; y++) {
          cui_color color = ink(1.0 - (double)y / h);
          for (int x = 0; x < w; x++) {
            cui_color *pixel = &pixels[y * w + x];
            if (pixel->r != 7 || pixel->g != 17 || pixel->b != 32) *pixel = color;
          }
        }
      }
      if (!image || reset || chrome_recolor || count < end) {
        for (; count < end; count++) {
          Point p = orbit.step(*s);
          int x = frame.x + frame.scale * p.x;
          int y = frame.y - frame.scale * p.y;
          if (x < 0 || y < 0 || x >= w || y >= h) continue;
          pixels[y * w + x] = ink(1.0 - (double)y / h);
        }
        if (image) cui_image_update(ui, image, 0, 0, w, h, pixels, 0);
        else image = ui.image_create(w, h, pixels);
      }
      if (count == SAMPLES) running = false;
      if (running) ui.request_redraw();
      ui.image_viewer(
        "orbit", image, w, h, view, width: fill, height: fill,
        no_toolbar: true);
      chrome_footer(ui, String.format(chrome_width < 500 ? "%d pts" : "%d points", count));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
