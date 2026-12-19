// Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/gsw.c
import "x2cui" with App, Ui;
#include <math.h>
#include <string.h>

enum { EMPTY, GRASS, SHEEP, WOLF, SPROUT };
enum { CAPACITY = 10000, HISTORY = 120 };
typedef struct { int kind, energy; bool visited; } Cell;
typedef struct {
  int width, height;
  Cell cells[CAPACITY];
  unsigned stream;
  float history[4][HISTORY];
} World;

// Repeat the same random stream on reset, in the browser and natively.
static inline unsigned draw(unsigned &seed) {
  seed = 1664525 * seed + 1013904223;
  return (seed >> 1) ^ (seed >> 16);
}

static inline double sample(unsigned &seed) => draw(seed) / 2147483648.0;

static int energy[] = {0, 15, 50, 200};

static int World.random_cell(World &w) {
  int y = sample(w.stream) * w.height;
  int x = sample(w.stream) * w.width;
  return y * w.width + x;
}

static void World.seed(
  World &w, int width, int height, int grass, int sheep, int wolves) {
  w.width = width;
  w.height = height;
  w.stream = 73;
  memset(w.cells, 0, sizeof w.cells);
  memset(w.history, 0, sizeof w.history);
  int initial[] = {0, grass, sheep, wolves};
  for (int kind = GRASS; kind <= WOLF; kind++)
    for (int i = 0; i < initial[kind]; i++) {
      int j = w.random_cell();
      while (w.cells[j].kind) j = w.random_cell();
      w.cells[j] = (Cell){kind, kind == GRASS ? 0 : energy[kind]};
    }
}

// Count the square sample before anything moves. As in the book, a
// missing animal is reintroduced anywhere in the world, even on food.
static void World.census(World &w, bool rescue) {
  int side = fmin(w.width, w.height), count[4] = {0};
  for (int y = 0; y < w.height; y++)
    for (int x = 0; x < w.width; x++) {
      int i = y * w.width + x;
      w.cells[i].visited = false;
      if (x < side && y < side) count[w.cells[i].kind]++;
    }
  for (int kind = GRASS; kind <= WOLF; kind++) {
    if (rescue && kind != GRASS && !count[kind]) {
      w.cells[w.random_cell()] = (Cell){kind, energy[kind]};
      count[kind] = 1;
    }
    float *values = w.history[kind];
    memmove(values, values + 1, (HISTORY - 1) * sizeof(float));
    values[HISTORY - 1] = count[kind];
  }
}

static int World.neighbor(const World &w, int x, int y, int d) {
  static int dx[] = {-1, 0, 1, -1, 1, -1, 0, 1};
  static int dy[] = {-1, -1, -1, 0, 0, 1, 1, 1};
  int col = (x + dx[d] + w.width) % w.width;
  int row = (y + dy[d] + w.height) % w.height;
  return row * w.width + col;
}

// New grass cannot help another cell sprout until the next generation.
static void World.grow(World &w, int minimum) {
  for (int y = 0; y < w.height; y++)
    for (int x = 0; x < w.width; x++) {
      int i = y * w.width + x;
      if (w.cells[i].kind != EMPTY) continue;
      int n = 0;
      for (int d = 0; d < 8; d++)
        if (w.cells[w.neighbor(x, y, d)].kind == GRASS) n++;
      if (n >= minimum) w.cells[i].kind = SPROUT;
    }
  for (int i = 0; i < w.width * w.height; i++)
    if (w.cells[i].kind == SPROUT) w.cells[i].kind = GRASS;
}

// Scan neighbors from a random starting direction, first for food,
// then for open ground. A wolf can also move through grass.
static int World.find(World &w, int x, int y, int low, int high) {
  int start = sample(w.stream) * 8;
  for (int k = 0; k < 8; k++) {
    int i = w.neighbor(x, y, (start + k) % 8);
    if (w.cells[i].kind >= low && w.cells[i].kind <= high) return i;
  }
  return -1;
}

static void World.move(World &w, int kind) {
  for (int y = 0; y < w.height; y++)
    for (int x = 0; x < w.width; x++) {
      int i = y * w.width + x;
      Cell a = w.cells[i];
      if (a.kind != kind || a.visited) continue;
      a.visited = true;
      a.energy -= 5;
      if (a.energy <= 0) {
        w.cells[i] = (Cell){EMPTY};
        break; // A death ends this row in the original model.
      }
      int j = w.find(x, y, kind - 1, kind - 1);
      if (j >= 0) {
        // Sheep test reproduction before eating. Wolves test after.
        bool reproduce = a.energy > energy[kind];
        a.energy += energy[kind - 1];
        if (kind == WOLF) reproduce = a.energy > energy[WOLF];
        if (reproduce) a.energy /= 2;
        w.cells[i] = reproduce ? a : (Cell){EMPTY};
        w.cells[j] = a;
      }
      else {
        j = w.find(x, y, EMPTY, kind == WOLF ? GRASS : EMPTY);
        if (j < 0) w.cells[i] = a;
        else {
          w.cells[i] = w.cells[j];
          w.cells[j] = a;
        }
      }
    }
}

static cui_color colors[] = {
  {8, 19, 32, 255}, {39, 177, 134, 255}, {250, 219, 109, 255},
  {254, 76, 108, 255}
};

// Enlarge the cells before filtering to keep their edges sharp.
enum { SCALE = 4 };

static void paint(
  const World &w, bool rotate, cui_color *pixels) {
  int width = w.width, height = w.height;
  int stride = SCALE * (rotate ? height : width);
  for (int y = 0; y < height; y++)
    for (int x = 0; x < width; x++) {
      int i = y * width + x;
      int row = rotate ? x : y, col = rotate ? height - 1 - y : x;
      int p = SCALE * (row * stride + col);
      for (int j = 0; j < SCALE; j++)
        for (int k = 0; k < SCALE; k++)
          pixels[p + j * stride + k] = colors[w.cells[i].kind];
    }
}

int main(void) {
  App app = auto App.open(
    title: "Grass, sheep and wolves", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static World world;
  static cui_color pixels[CAPACITY * SCALE * SCALE];
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, rotated = false, options = false;
  double due = 0;
  double grass = 5000, sheep = 500, wolves = 50, minimum = 3;
  bool rescue = true, chart = false;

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
      if (options) ui.row (width: fill, pad: 4, gap: 5, wrap: true) {
        if (ui.number(
          "g", grass, 0, 7000, label: "Grass", width: 132, step: 500))
          reset = true;
        if (ui.number(
          "s", sheep, 0, 1500, label: "Sheep", width: 132, step: 100))
          reset = true;
        if (ui.number(
          "w", wolves, 0, 500, label: "Wolves", width: 132, step: 10))
          reset = true;
        ui.number("m", minimum, 1, 8, label: "Sprout", width: 132);
      }
      if (options) ui.row (width: fill, pad: 4, gap: 8) {
        ui.checkbox("Rescue", rescue);
        ui.checkbox("Chart", chart);
      }
      cui_vec2 screen = ui.viewport_size();
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 52);
      bool advance = step || (running && ui.time() >= due);
      if (reset) {
        double aspect = fmin(3, fmax(1.0 / 3, w / h));
        int width = sqrt(CAPACITY * aspect);
        world.seed(width, CAPACITY / width, grass, sheep, wolves);
      }
      else if (advance) {
        world.census(rescue);
        world.grow(minimum);
        world.move(SHEEP);
        world.move(WOLF);
      }
      if (running) {
        if (reset || advance) due = fmax(due + 1.0 / 20, ui.time());
        ui.request_wakeup(due - ui.time());
      }
      if (chart) {
        cui_series series[] = {
          {"Grass", world.history[GRASS], HISTORY, colors[GRASS]},
          {"Sheep", world.history[SHEEP], HISTORY, colors[SHEEP]},
          {"Wolves", world.history[WOLF], HISTORY, colors[WOLF]}
        };
        cui_chart_opts style = {.height = fmin(112, h / 4), .width = CUI_FILL};
        cui_line_chart_ex(ui, "Census", series, 3, &style);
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
