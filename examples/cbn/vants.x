// Virtual ants. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/vants.c
import "x2cui" with App, Ui;
module { "chrome.x" }
#include <math.h>

enum { CAPACITY = 40000, MAX_AGENTS = 50 };
typedef struct { int x, y, heading; } Ant;
typedef struct {
  int width, height, count;
  unsigned char grid[CAPACITY];
  Ant agents[MAX_AGENTS];
  String rule;
} World;

// Move first. Change the arrival cell, then turn by its old state.
// Later ants see earlier visits, even during the same step.
static void World.move(World &w, Ant &a) {
  static int dx[] = {0, 1, 0, -1}, dy[] = {1, 0, -1, 0};
  a.x = (a.x + dx[a.heading] + w.width) % w.width;
  a.y = (a.y + dy[a.heading] + w.height) % w.height;
  int i = a.y * w.width + a.x;
  int old = w.grid[i];
  w.grid[i] = (old + 1) % w.rule.len();
  a.heading = (a.heading + (w.rule[old] == '1' ? 1 : 3)) % 4;
}

// Repeat the same random stream on reset, in the browser and natively.
static inline unsigned draw(unsigned &seed) {
  seed = 1664525 * seed + 1013904223;
  return (seed >> 1) ^ (seed >> 16);
}

static inline double sample(unsigned &seed) => draw(seed) / 2147483648.0;

static void World.seed(
  World &w, int width, int height, int count, double density,
  String rule) {
  w.width = width;
  w.height = height;
  w.count = count;
  w.rule = rule;
  unsigned seed = 73;
  for (int i = 0; i < count; i++)
    w.agents[i] = (Ant){
      sample(seed) * width, sample(seed) * height, sample(seed) * 4
    };
  for (int x = 0; x < width; x++)
    for (int y = 0; y < height; y++)
      w.grid[y * width + x] = density && sample(seed) < density
        ? draw(seed) % rule.len() : 0;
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
  const World &w, bool rotate, cui_color *pixels) {
  cui_color colors[256] = {{6, 16, 32, 255}};
  for (int i = 1; i < w.rule.len(); i++) {
    double t = (i - 1.0) / (w.rule.len() - 1);
    colors[i] = (cui_color){32 + 220 * t, 219 - 35 * t, 241 - 193 * t, 255};
  }
  int width = w.width, height = w.height;
  int stride = SCALE * (rotate ? height : width);
  for (int y = 0; y < height; y++)
    for (int x = 0; x < width; x++) {
      int i = y * width + x;
      int row = rotate ? x : y, col = rotate ? height - 1 - y : x;
      tile(pixels, stride, col, row, colors[w.grid[i]]);
    }
  for (int i = 0; i < w.count; i++) {
    Ant a = w.agents[i];
    int row = rotate ? a.x : a.y, col = rotate ? height - 1 - a.y : a.x;
    tile(pixels, stride, col, row, (cui_color){255, 87, 95, 255});
  }
}

int main(void) {
  App app = auto App.open(
    title: "Virtual ants", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static World world;
  cui_color *pixels = xcalloc(CAPACITY * SCALE * SCALE, sizeof *pixels);
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, rotated = false;
  double count = 1, density = 0;
  int index = 0;
  List turns = %("10" "1100" "111010" "1011001" "110100101");
  long long generation = 0;
  chrome_rate(6000, 30000, 500);
  bool zoom_controls = false;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool step, reset;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_play(ui, running, step, reset);
        chrome_panel(ui, "Virtual ants") {
          if (chrome_reset) {
            zoom_controls = false;
            count = 1;
            density = 0;
            index = 0;
            reset = true;
          }
          if (chrome_scrub(ui, "Ants", count, 1, MAX_AGENTS, 1, 0)) reset = true;
          if (chrome_scrub(ui, "Initial density", density, 0, 0.9, 0.05, 2)) reset = true;
          if (ui.select("rule", turns, index, width: fill, label: "Turns")) reset = true;
          ui.checkbox("Show zoom controls", zoom_controls);
        }
        chrome_more(ui, running, step, reset, "Each red ant changes a cell and turns by its old color. Try a longer turn rule.");
      }
      int steps = chrome_steps(ui, running, step);
      cui_vec2 screen = ui.viewport_size();
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 2 * chrome_bar_height);
      if (reset || !image) {
        double aspect = fmin(3, fmax(1.0 / 3, w / h));
        int width = sqrt(CAPACITY * aspect);
        generation = 0;
        world.seed(width, CAPACITY / width, count, density, turns[index]);
      }
      else if (steps) {
        generation += steps;
        for (int i = 0; i < steps; i++)
          for (int j = 0; j < world.count; j++) world.move(world.agents[j]);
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
      if (!image || steps) {
        paint(world, rotate, pixels);
        if (!image) image = ui.image_create(cols, rows, pixels);
        else cui_image_update(ui, image, 0, 0, cols, rows, pixels, 0);
      }
      ui.image_viewer(
        "world", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: !zoom_controls);
      chrome_footer(ui, String.format("Step %lld", generation));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
