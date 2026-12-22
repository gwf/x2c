// Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/diffuse.c
import "x2cui" with App, Ui;
#include <math.h>
#include <string.h>
module { "chrome.x" }

enum { CAPACITY = 90000, MAX_WALKERS = 80 };
typedef struct { int x, y; } Point;
typedef struct {
  int width, height, count, deposits;
  int left, right, top, bottom;
  unsigned stream;
  unsigned char grid[CAPACITY];
  Point walkers[MAX_WALKERS];
} World;

// Repeat the same random stream on reset, in the browser and natively.
static inline unsigned draw(unsigned &seed) {
  seed = 1664525 * seed + 1013904223;
  return (seed >> 1) ^ (seed >> 16);
}

static inline double sample(unsigned &seed) => draw(seed) / 2147483648.0;

static bool World.touches(const World &w, Point p) {
  for (int dx = -1; dx <= 1; dx++)
    for (int dy = -1; dy <= 1; dy++) {
      if (dx == 0 && dy == 0) continue;
      int x = (p.x + dx + w.width) % w.width;
      int y = (p.y + dy + w.height) % w.height;
      if (w.grid[y * w.width + x]) return true;
    }
  return false;
}

// Keep walkers in a band five cells beyond the growing cluster.
static int bound(int n, int low, int high, int size) {
  if (n < low - 5) n = high + 5;
  else if (n > high + 5) n = low - 5;
  return n < 0 ? size - 1 : n >= size ? 0 : n;
}

// Move a walker one cell. A touching walker sticks. Launch its replacement
// from an ellipse around the cluster. Return true at the stopping edge.
static bool World.move(World &w, Point &p) {
  bool horizontal = sample(w.stream) < 0.5;
  int delta = sample(w.stream) < 0.5 ? 1 : -1;
  if (horizontal) p.x += delta;
  else p.y += delta;
  p.x = bound(p.x, w.left, w.right, w.width);
  p.y = bound(p.y, w.top, w.bottom, w.height);
  if (!w.touches(p)) return false;

  w.grid[p.y * w.width + p.x] = 1 + (w.deposits++ / 11) % 255;
  w.left = fmin(w.left, p.x);
  w.right = fmax(w.right, p.x);
  w.top = fmin(w.top, p.y);
  w.bottom = fmax(w.bottom, p.y);
  int x = w.width / 2, y = w.height / 2;
  int rx = fmax(x - w.left, w.right - x) + 5;
  int ry = fmax(y - w.top, w.bottom - y) + 5;
  do {
    double angle = sample(w.stream) * 2 * acos(-1);
    p.x = fmin(w.width - 1, fmax(0, x + rx * cos(angle)));
    p.y = fmin(w.height - 1, fmax(0, y + ry * sin(angle)));
  } while (w.grid[p.y * w.width + p.x]);
  return w.left < 5 || w.top < 5;
}

static void World.seed(World &w, int width, int height, int count) {
  w.width = width;
  w.height = height;
  w.count = count;
  w.deposits = 0;
  w.stream = 73;
  w.left = w.right = (width + 1) / 2;
  w.top = w.bottom = (height + 1) / 2;
  memset(w.grid, 0, sizeof w.grid);
  w.grid[w.top * width + w.left] = 1;
  for (int i = 0; i < count; i++) {
    w.walkers[i].x = (2 * sample(w.stream) - 1) * (width / 10) + width / 2;
    w.walkers[i].y = (2 * sample(w.stream) - 1) * (height / 10) + height / 2;
  }
}

// Enlarge the cells before filtering to keep their edges sharp.
enum { SCALE = 2 };

static inline void tile(
  cui_color *pixels, int stride, int x, int y, cui_color color) {
  int start = SCALE * (y * stride + x);
  for (int j = 0; j < SCALE; j++)
    for (int k = 0; k < SCALE; k++)
      pixels[start + j * stride + k] = color;
}

static cui_color ink(double t) {
  if (chrome_index == 1)
    return (cui_color){95 + 156 * t, 54 + 91 * t, 250 - 93 * t, 255};
  return chrome_color(t, (cui_color){36 + 217 * t, 220 - 36 * t, 251 - 178 * t, 255});
}

static void paint(
  const World &w, bool rotate, cui_color *pixels, bool show) {
  cui_color colors[256] = {{5, 15, 31, 255}};
  for (int i = 1; i < 256; i++) {
    double t = 0.5 + 0.5 * cos(i * 0.025);
    colors[i] = ink(t);
  }
  int width = w.width, height = w.height;
  int stride = SCALE * (rotate ? height : width);
  for (int y = 0; y < height; y++)
    for (int x = 0; x < width; x++) {
      int i = y * width + x;
      int row = rotate ? x : y, col = rotate ? height - 1 - y : x;
      tile(pixels, stride, col, row, colors[w.grid[i]]);
    }
  if (show)
    for (int i = 0; i < w.count; i++) {
      Point p = w.walkers[i];
      int x = rotate ? height - 1 - p.y : p.x, y = rotate ? p.x : p.y;
      tile(pixels, stride, x, y, (cui_color){251, 252, 255, 255});
    }
}

int main(void) {
  App app = auto App.open(
    title: "Diffusion-limited aggregation", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static World world;
  cui_color *pixels = xcalloc(CAPACITY * SCALE * SCALE, sizeof *pixels);
  cui_image_view view = {0};
  bool zoom_controls = false;
  cui_texture image = 0;
  bool running = true, rotated = false;
  double due = 0;
  double count = 20, speed = 360;
  bool show = true, done = false;

  chrome_colors();
  for (int i = 0; i < 100; i++) chrome_palette.colors[i] = ink(i / 99.0);
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    if (chrome_recolor && chrome_index < 2)
      for (int i = 0; i < 100; i++) chrome_palette.colors[i] = ink(i / 99.0);
    bool step, reset, recolor;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_transport(ui, running, step, reset);
        recolor = chrome_recolor;
        chrome_panel(ui, "Walkers") {
          if (chrome_reset) {
            zoom_controls = false;
            count = 20;
            speed = 360;
            show = true;
            reset = true;
          }
          if (chrome_scrub(ui, "Walkers", count, 1, MAX_WALKERS, 1, 0)) reset = true;
          chrome_scrub(ui, "Steps per frame", speed, 1, 600, 1, 0);
          if (ui.checkbox("Show walkers", show)) recolor = true;
          ui.checkbox("Show zoom controls", zoom_controls);
        }
        chrome_help(ui, "White walkers move at random and stick when they touch the cluster. "
                         "Try one walker and slow it down to follow its path.");
      }
      if (!image || (done && (step || running))) reset = true;
      cui_vec2 screen = ui.viewport_size();
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 2 * chrome_bar_height);
      bool advance = step || (running && ui.time() >= due);
      if (reset) {
        double aspect = fmin(3, fmax(1.0 / 3, w / h));
        int width = sqrt(CAPACITY * aspect);
        world.seed(width, CAPACITY / width, count);
        done = false;
      }
      else if (advance) {
        int steps = step ? 1 : speed;
        for (int i = 0; i < steps && !done; i++)
          for (int j = 0; j < world.count; j++)
            if (world.move(world.walkers[j])) done = true;
        if (done) running = false;
      }
      if (running) {
        if (reset || advance) due = fmax(due + 1.0 / 60, ui.time());
        ui.request_redraw();
      }

      // Rotate the image without changing the simulation.
      bool rotate = (w < h) != (world.width < world.height);
      if (reset || rotate != rotated) {
        rotated = rotate;
        if (image) ui.image_destroy(image);
        image = 0;
        view = (cui_image_view){0};
      }
      int cols = SCALE * (rotate ? world.height : world.width);
      int rows = SCALE * (rotate ? world.width : world.height);
      if (!image || advance || recolor) {
        paint(world, rotate, pixels, show);
        if (!image) image = ui.image_create(cols, rows, pixels);
        else cui_image_update(ui, image, 0, 0, cols, rows, pixels, 0);
      }
      ui.image_viewer(
        "world", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: !zoom_controls);
      chrome_footer(ui, String.format(chrome_width < 490 ? "%d stuck" : "%d deposits",
                                     world.deposits));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
