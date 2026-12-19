// Hodgepodge machine. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/hp.c
import "x2cui" with App, Ui;
#include <stdbool.h>
#include <math.h>

enum { CAPACITY = 240000, ILL = 99 };
typedef struct { double g, k1, k2; } Rule;
typedef struct { int infected, ill, sum; } Neighbors;
typedef struct {
  int width, height;
  unsigned char *cells, *next;
} World;

// Try returning 1 instead of 0 when an ill cell recovers.
static int Rule.next(Rule rule, int cell, Neighbors n) {
  if (cell == ILL) return 0;
  int value = cell == 0
    ? (int)(n.infected / rule.k1) + (int)(n.ill / rule.k2)
    : (cell + n.sum) / (n.infected + 1) + rule.g;
  return value < ILL ? value : ILL;
}

static inline void Neighbors.add(Neighbors &n, int cell) {
  n.sum += cell;
  n.ill += cell == ILL;
  n.infected += cell > 0 && cell < ILL;
}

// All eight neighbors wrap around the edges. Read only the old generation.
static void World.step(World &world, Rule rule) {
  int w = world.width, h = world.height;
  for (int y = 0; y < h; y++) {
    unsigned char *above = world.cells + (y ? y - 1 : h - 1) * w;
    unsigned char *row = world.cells + y * w;
    unsigned char *below = world.cells + (y + 1 < h ? y + 1 : 0) * w;
    for (int x = 0; x < w; x++) {
      int left = x ? x - 1 : w - 1, right = x + 1 < w ? x + 1 : 0;
      Neighbors n = {0};
      n.add(above[left]); n.add(above[x]); n.add(above[right]);
      n.add(row[left]);                    n.add(row[right]);
      n.add(below[left]); n.add(below[x]); n.add(below[right]);
      world.next[y * w + x] = rule.next(row[x], n);
    }
  }
  unsigned char *old = world.cells;
  world.cells = world.next;
  world.next = old;
}

// Use the same initial conditions to compare different rules.
static void World.seed(World &world, int width, int height) {
  world.width = width;
  world.height = height;
  unsigned seed = 73;
  for (int i = 0; i < world.width * world.height; i++) {
    seed = 1664525 * seed + 1013904223;
    world.cells[i] = (seed >> 8) % ILL;
  }
}

static void paint(
  const World &world, bool violet, bool rotate, cui_color *pixels) {
  cui_color colors[ILL + 1];
  for (int i = 0; i <= ILL; i++) {
    float t = i / (float)ILL;
    colors[i] = violet
      ? (cui_color){12 + 240 * t, 19 + 153 * t * t, 40 + 180 * t, 255}
      : (cui_color){
          10 + 237 * t * t * t, 24 + 201 * t, 38 + 632 * t * (1 - t), 255
        };
  }
  int w = world.width, h = world.height;
  for (int y = 0; y < h; y++)
    for (int x = 0; x < w; x++) {
      int i = y * w + x;
      pixels[rotate ? x * h + h - 1 - y : i] = colors[world.cells[i]];
    }
}

int main(void) {
  App app = auto App.open(
    title: "Hodgepodge machine", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Rule rule = {34, 2, 3};
  static unsigned char cells[CAPACITY], next[CAPACITY];
  World world = {.cells = cells, .next = next};
  static cui_color pixels[CAPACITY];
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, violet = false, show_options = false, rotated = false;
  int generation = 0;
  double due = 0;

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
        if (ui.icon_button(
          settings, size: lg, selected: show_options, tooltip: "Settings"))
          show_options = !show_options;
      }
      if (show_options) {
        ui.row (width: fill, pad: 4, gap: 4, wrap: true) {
          ui.number("g", rule.g, 0, 99, label: "Growth", width: 144);
          ui.number(
            "k1", rule.k1, 0.5, 10, label: "Infected", width: 144,
            step: 0.1, decimals: 1);
          ui.number(
            "k2", rule.k2, 0.5, 10, label: "Ill", width: 144,
            step: 0.1, decimals: 1);
        }
        Pool.open();
        defer Pool.close();
        ui.text(%"Generation $generation");
      }

      // Size the world once per run. Rotating a phone only turns the image.
      cui_vec2 screen = ui.viewport_size();
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 52);
      bool advance = step || (running && ui.time() >= due);
      if (reset) {
        double scale = sqrt(CAPACITY / (w * h));
        world.seed(w * scale, h * scale);
        generation = 0;
      }
      else if (advance) {
        world.step(rule);
        generation++;
      }
      if (reset || advance) due = fmax(due + 1.0 / 60, ui.time());
      if (recolor) violet = !violet;
      bool rotate = (w < h) != (world.width < world.height);
      if (reset || rotate != rotated) {
        rotated = rotate;
        view = (cui_image_view){0};
        if (image) ui.image_destroy(image);
        image = 0;
      }
      int cols = rotate ? world.height : world.width;
      int rows = rotate ? world.width : world.height;
      if (!image || advance || recolor) {
        paint(world, violet, rotate, pixels);
        if (!image) image = ui.image_create(cols, rows, pixels);
        else cui_image_update(ui, image, 0, 0, cols, rows, pixels, 0);
      }
      ui.image_viewer(
        "world", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: !show_options);
    }
    if (running) ui.request_redraw();
  }
  if (image) ui.image_destroy(image);
  return 0;
}
