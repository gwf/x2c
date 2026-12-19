// Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/diffuse.c
import "x2cui" with App, Ui;
#include <math.h>
#include <string.h>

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

static void paint(
  const World &w, bool rotate, cui_color *pixels, bool violet, bool show) {
  cui_color colors[256] = {{5, 15, 31, 255}};
  for (int i = 1; i < 256; i++) {
    double t = 0.5 + 0.5 * cos(i * 0.025);
    colors[i] = violet
      ? (cui_color){95 + 156 * t, 54 + 91 * t, 250 - 93 * t, 255}
      : (cui_color){36 + 217 * t, 220 - 36 * t, 251 - 178 * t, 255};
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
  static cui_color pixels[CAPACITY * SCALE * SCALE];
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, rotated = false, options = false;
  double due = 0;
  double count = 20, speed = 360;
  bool show = true, violet = false, done = false;

  while (app.frame()) {
    bool step, reset, recolor;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad_y: 4, gap: 1, align: center, wrap: true) {
        if (ui.button(
          running ? "Pause" : "Play", variant: primary, size: lg, width: 84))
          running = !running;
        step = ui.button("Step", size: lg);
        if (step) running = false;
        reset = ui.button("Reset", size: lg) || !image;
        recolor = ui.icon_button(palette, size: lg, tooltip: "Palette");
        if (recolor) violet = !violet;
        if (done && (step || running)) reset = true;
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) {
        ui.row (width: fill, pad: 4, gap: 4) {
          if (ui.number(
            "n", count, 1, MAX_WALKERS, width: fill, label: "Walkers"))
            reset = true;
          ui.number(
            "speed", speed, 1, 600, step: 20, width: fill,
            label: "Steps / frame");
        }
        if (ui.checkbox("Show walkers", show)) recolor = true;
        Pool.open();
        defer Pool.close();
        ui.text(%"Deposits $(world.deposits)");
      }
      cui_vec2 screen = ui.viewport_size();
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 52);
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
        paint(world, rotate, pixels, violet, show);
        if (!image) image = ui.image_create(cols, rows, pixels);
        else cui_image_update(ui, image, 0, 0, cols, rows, pixels, 0);
      }
      ui.image_viewer(
        "world", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: !options);
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
