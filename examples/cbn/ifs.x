// Iterated maps. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/ifs.c
import "x2cui" with App, Ui;
#include <math.h>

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

int main(void) {
  App app = auto App.open(
    title: "Iterated maps", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  List names = %("Fern" "Tree" "Twig" "Weed" "Pine" "Dragon" "Pascal"
                 "Snowflake");
  static cui_color pixels[PIXELS];
  cui_texture image = 0;
  cui_image_view view = {0};
  int index = 0, w = 0, h = 0, count = 0;
  bool running = true, violet = false;
  Frame frame;
  Orbit orbit;

  while (app.frame()) {
    ui.column (width: fill, height: fill) {
      bool reset;
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        reset = ui.select("maps", names, index, width: 104);
        if (ui.button(
          running ? "Pause" : "Play", size: lg, width: 84, variant: primary))
          running = !running;
        if (ui.button("Reset", size: lg)) reset = true;
        if (ui.icon_button(palette, size: lg, tooltip: "Palette")) {
          violet = !violet;
          reset = true;
        }
      }
      cui_vec2 size = ui.viewport_size();
      double height = fmax(1, size.y - 52);
      double dpi = fmin(ui.dpi_scale(), sqrt(PIXELS / (size.x * height)));
      int cols = size.x * dpi, rows = height * dpi;
      if (cols != w || rows != h) {
        if (image) ui.image_destroy(image);
        image = 0;
        w = cols;
        h = rows;
        reset = true;
      }
      const System *s = &systems[index];
      if (reset || (count == SAMPLES && running)) {
        orbit = start(*s);
        for (int i = 0; i < 50; i++) orbit.step(*s);
        frame = fit(orbit, *s, w, h);
        for (int i = 0; i < w * h; i++)
          pixels[i] = (cui_color){7, 17, 32, 255};
        view = (cui_image_view){0};
        count = 0;
        running = true;
      }
      if (running) {
        int end = count + 10000;
        for (; count < end && count < SAMPLES; count++) {
          Point p = orbit.step(*s);
          int x = frame.x + frame.scale * p.x;
          int y = frame.y - frame.scale * p.y;
          if (x < 0 || y < 0 || x >= w || y >= h) continue;
          double t = 1.0 - (double)y / h;
          pixels[y * w + x] = violet
            ? (cui_color){108 + 142 * t, 93 + 109 * t, 238 - 103 * t, 255}
            : (cui_color){35 + 199 * t * t, 152 + 100 * t, 212 - 137 * t, 255};
        }
        if (image) cui_image_update(ui, image, 0, 0, w, h, pixels, 0);
        else image = ui.image_create(w, h, pixels);
        running = count < SAMPLES;
        ui.request_redraw();
      }
      ui.image_viewer(
        "orbit", image, w, h, view, width: fill, height: fill,
        no_toolbar: true);
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
