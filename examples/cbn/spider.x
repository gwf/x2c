/* Copyright (c) 1995 Gary W. Flake -- Permission granted for any use
   provided that this comment remains unaltered. No warranty is given */

// Spider fractal. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/spider.c
import "x2cui" with App, Ui;
#include "time.x"
#include <math.h>
module { "chrome.x" }

// Start both z and c at the pixel. How does a moving c change the set?
static int escape(double x, double y, int limit, double memory) {
  double a = x, b = y;
  for (int k = 1; k <= limit; k++) {
    double u = a * a, v = b * b;
    if (u + v > 16) return k;
    b = 2 * a * b + y;
    a = u - v + x;
    x = memory * x + a;
    y = memory * y + b;
  }
  return 0;
}

// span is the width of the shorter side in the complex plane.
typedef struct { double x, y, span; } View;
enum { PIXELS = 1600000, MAXIT = 640 };
typedef struct {
  int width, height, row, limit;
  double memory;
  double left, y, step;
  unsigned short *counts;
  cui_color *pixels;
} Image;

// Preview the entire view before refining it. Use square samples.
static void Image.start(Image &im, View view, int w, int h, int limit) {
  im.width = w;
  im.height = h;
  im.limit = limit;
  im.row = 0;
  im.step = view.span / (fmin(w, h) - 1);
  im.left = view.x - (w - 1) * im.step / 2;
  im.y = view.y + (h - 1) * im.step / 2;
  int block = 1 + sqrt(w * h / 2400.0);
  for (int j = 0; j < h; j += block) {
    for (int i = 0; i < w; i += block) {
      int k = escape(
        im.left + i * im.step, im.y - j * im.step, limit, im.memory);
      for (int y = j; y < j + block && y < h; y++)
        for (int x = i; x < i + block && x < w; x++) im.counts[y * w + x] = k;
    }
  }
}

// Finish whole rows for a few milliseconds, then return to the controls.
static void Image.refine(Image &im) {
  double until = Time.monotonic().total_seconds() + 0.006;
  do {
    double x = im.left;
    int row = im.row++ * im.width;
    for (int i = 0; i < im.width; i++, x += im.step)
      im.counts[row + i] = escape(x, im.y, im.limit, im.memory);
    im.y -= im.step;
  } while (im.row < im.height && Time.monotonic().total_seconds() < until);
}

// Keep both original color directions at the start of the palette sequence.
static cui_color escape_color(double k) {
  double t = (chrome_index == 1 ? -1 : 1) * (sqrt(k) - 1) * 1.2 - 0.7;
  return (cui_color){
    124 - 118 * cos(t), 128 - 113 * cos(t + 1), 142 - 100 * cos(t + 2), 255
  };
}

// Keep escape counts so palette changes need no new iterations.
static void Image.colorize(Image &im, int first, int end) {
  cui_color colors[MAXIT + 1] = {{6, 11, 24, 255}};
  for (int k = 1; k <= im.limit; k++) {
    if (chrome_index <= 1) colors[k] = escape_color(k);
    else colors[k] = chrome_color(log(k) / log(im.limit), colors[0]);
  }
  for (int i = first * im.width; i < end * im.width; i++)
    im.pixels[i] = colors[im.counts[i]];
}

typedef struct {
  cui_texture texture;
  cui_rect box;
  cui_vec2 start;
  bool dragging;
} Plot;

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Plot *plot = *(Plot **)data;
  if (!plot.texture) return;
  ui.draw_image(
    plot.texture, area, (cui_rect){0, 0, 1, 1}, (cui_corners){0},
    (cui_color){255, 255, 255, 255});
  if (plot.dragging) {
    cui_rect box = plot.box;
    box.x += area.x;
    box.y += area.y;
    ui.draw_rect_border(
      box, (cui_corners){0}, (cui_color){255, 255, 255, 36},
      (cui_color){255, 255, 255, 255}, 2);
  }
}

// Tap for a closer look or drag a box with the plot's aspect ratio.
static bool Plot.select(Plot &plot, cui_canvas_result hit, View &view) {
  if (!plot.dragging) {
    if (!hit.pressed && !hit.clicked) return false;
    plot.start = hit.mouse;
  }
  plot.dragging = hit.pressed;
  double w = hit.rect.w, h = hit.rect.h;
  double x = hit.mouse.x, y = hit.mouse.y;
  double dx = x - plot.start.x, dy = y - plot.start.y;
  double factor = fmax(fabs(dx) / w, fabs(dy) / h);
  if (factor < 0.04) factor = 0.4;
  double mx = x - dx / 2, my = y - dy / 2;
  plot.box = (cui_rect){
    mx - w * factor / 2, my - h * factor / 2, w * factor, h * factor
  };
  if (hit.pressed || view.span * factor < 1e-11) return false;
  double unit = view.span / fmin(w, h);
  view.x += (mx - w / 2) * unit;
  view.y -= (my - h / 2) * unit;
  view.span *= factor;
  return true;
}

int main(void) {
  App app = auto App.open(
    title: "Spider fractal", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  View home = {-0.75, 0, 2.5}, view = home, history[64];
  int level = 0;
  Image image = {0};
  image.counts = xcalloc(PIXELS, sizeof *image.counts);
  image.pixels = xcalloc(PIXELS, sizeof *image.pixels);
  image.memory = 0.5;
  // The canvas paints after selection updates the box and texture.
  Plot plot = {0}, *display = &plot;
  chrome_colors();
  double limit = 160;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool restart = false, recolor = chrome_recolor;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        if (ui.icon_button(arrow_left, size: chrome_size, variant: ghost,
                           disabled: !level, tooltip: "Previous view")) {
          view = history[--level];
          restart = true;
        }
        if (chrome_action(ui, CUI_ICON_HOUSE, "Home")) {
          level = 0;
          view = home;
          restart = true;
        }
        if (ui.button("Detail", size: chrome_size, variant: ghost)) {
          if (level < 64) history[level++] = view;
          view = (View){-1.255, 0.67, 0.16};
          restart = true;
        }
        chrome_panel(ui, "Escape test") {
          if (chrome_reset) {
            image.memory = 0.5;
            limit = 160;
            restart = true;
          }
          if (chrome_scrub(ui, "Memory", image.memory, 0, 1, 0.05, 2)) restart = true;
          if (chrome_scrub(ui, "Iterations", limit, 40, MAXIT, 40, 0)) restart = true;
        }
        chrome_help(ui, "Tap or drag a box to zoom. Memory controls how much of the previous constant survives each step.");
      }
      cui_canvas_result hit = ui.canvas(
        "set", fill, fill, paint, &display, sizeof display);
      double w = hit.rect.w, h = hit.rect.h;
      if (w < 2 || h < 2) {
        ui.request_redraw();
        continue;
      }
      View before = view;
      if (plot.select(hit, view)) {
        if (level < 64) history[level++] = before;
        restart = true;
      }
      // Sample at display resolution up to the working pixel budget.
      double scale = fmin(ui.dpi_scale(), sqrt(PIXELS / (w * h)));
      int cols = w * scale, rows = h * scale;
      if (cols < 2 || rows < 2) continue;
      if (cols != image.width || rows != image.height) {
        if (plot.texture) ui.image_destroy(plot.texture);
        plot.texture = 0;
        restart = true;
      }
      if (restart) image.start(view, cols, rows, limit);
      int first = image.row;
      if (image.row < rows) image.refine();
      if (restart || recolor || image.row != first) {
        if (restart || recolor) first = 0;
        int end = restart || recolor ? rows : image.row;
        image.colorize(first, end);
        if (!plot.texture)
          plot.texture = ui.image_create(cols, rows, image.pixels);
        else cui_image_update(
          ui, plot.texture, 0, first, cols, end - first,
          image.pixels + first * cols, 0);
      }
      if (image.row < rows) ui.request_redraw();
      if ((restart || recolor) && chrome_index <= 1)
        for (int i = 0; i < 100; i++)
          chrome_palette.colors[i] = escape_color(pow(limit, i / 99.0));
      chrome_footer(ui, String.format("%.0f iters", limit));
    }
  }
  if (plot.texture) ui.image_destroy(plot.texture);
  return 0;
}
