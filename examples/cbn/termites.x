// Termites. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/termites.c
import "x2cui" with App, Ui;
#include <math.h>

enum { CAPACITY = 10000, MAX_AGENTS = 100 };
typedef struct { int x, y, heading; } Termite;
typedef struct {
  int width, height, count;
  unsigned char grid[CAPACITY];
  Termite agents[MAX_AGENTS];
  unsigned stream;
} World;

static inline void World.walk(const World &w, Termite &a) {
  static int dx[] = {0, 1, 1, 1, 0, -1, -1, -1};
  static int dy[] = {1, 1, 0, -1, -1, -1, 0, 1};
  a.x = (a.x + dx[a.heading] + w.width) % w.width;
  a.y = (a.y + dy[a.heading] + w.height) % w.height;
}

// Repeat the same random stream on reset, in the browser and natively.
static inline unsigned draw(unsigned &seed) {
  seed = 1664525 * seed + 1013904223;
  return (seed >> 1) ^ (seed >> 16);
}

static inline double sample(unsigned &seed) => draw(seed) / 2147483648.0;

static void World.seed(
  World &w, int width, int height, int count, double density) {
  w.width = width;
  w.height = height;
  w.count = count;
  unsigned seed = 73;
  for (int i = 0; i < count; i++)
    w.agents[i] = (Termite){
      sample(seed) * width, sample(seed) * height, sample(seed) * 8
    };
  for (int x = 0; x < width; x++)
    for (int y = 0; y < height; y++)
      w.grid[y * width + x] = sample(seed) < density;
  w.stream = seed;
}

// A termite carries the chip under its feet. If two chips meet,
// leave both in place and step away in the opposite direction.
static void World.move(World &w, Termite &a) {
  a.heading = (a.heading + draw(w.stream) % 3 + 7) % 8;
  Termite next = a;
  w.walk(next);
  int here = a.y * w.width + a.x, there = next.y * w.width + next.x;
  if (w.grid[here] && w.grid[there]) {
    a.heading = (a.heading + 4) % 8;
    w.walk(a);
    return;
  }
  if (w.grid[here]) {
    w.grid[here] = 0;
    w.grid[there] = 1;
  }
  a = next;
}

// Enlarge the cells before filtering to keep their edges sharp.
enum { SCALE = 4 };

static inline void tile(
  cui_color *pixels, int stride, int x, int y, cui_color color) {
  int start = SCALE * (y * stride + x);
  for (int j = 0; j < SCALE; j++)
    for (int k = 0; k < SCALE; k++)
      pixels[start + j * stride + k] = color;
}

static void paint(
  const World &w, bool rotate, cui_color *pixels) {
  cui_color colors[] = {{11, 24, 37, 255}, {245, 197, 81, 255}};
  int width = w.width, height = w.height;
  int stride = SCALE * (rotate ? height : width);
  for (int y = 0; y < height; y++)
    for (int x = 0; x < width; x++) {
      int i = y * width + x;
      int row = rotate ? x : y, col = rotate ? height - 1 - y : x;
      tile(pixels, stride, col, row, colors[w.grid[i]]);
    }
  for (int i = 0; i < w.count; i++) {
    Termite a = w.agents[i];
    int row = rotate ? a.x : a.y, col = rotate ? height - 1 - a.y : a.x;
    tile(pixels, stride, col, row, (cui_color){255, 87, 95, 255});
  }
}

int main(void) {
  App app = auto App.open(
    title: "Termites", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static World world;
  static cui_color pixels[CAPACITY * SCALE * SCALE];
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, rotated = false, options = false;
  double due = 0;
  double count = 20, density = 0.3, speed = 100;

  while (app.frame()) {
    bool step, reset;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad_y: 4, gap: 1, align: center, wrap: true) {
        if (ui.button(
          running ? "Pause" : "Play", variant: primary, size: lg, width: 84))
          running = !running;
        step = ui.button("Step", size: lg);
        if (step) running = false;
        reset = ui.button("Reset", size: lg) || !image;
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) ui.column (width: fill, pad: 4, gap: 4) {
        ui.row (width: fill, gap: 4) {
          if (ui.number(
            "n", count, 1, MAX_AGENTS, label: "Termites", width: fill))
            reset = true;
          if (ui.number(
            "d", density, 0, 0.9, label: "Density", width: fill,
            step: 0.05, decimals: 2))
            reset = true;
        }
        ui.row (width: fill, gap: 4, align: center) {
          ui.number(
            "steps", speed, 1, 500, label: "Steps / frame", width: fill,
            step: 10);
          ui.text("Red = termite");
        }
      }
      cui_vec2 screen = ui.viewport_size();
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 52);
      bool advance = step || (running && ui.time() >= due);
      if (reset) {
        double aspect = fmin(3, fmax(1.0 / 3, w / h));
        int width = sqrt(CAPACITY * aspect);
        world.seed(width, CAPACITY / width, count, density);
      }
      else if (advance) {
        int steps = step ? 1 : speed;
        for (int i = 0; i < steps; i++)
          for (int j = 0; j < world.count; j++) world.move(world.agents[j]);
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
      if (!image || advance) {
        paint(world, rotate, pixels);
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
