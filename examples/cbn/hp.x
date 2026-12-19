// Hodgepodge machine. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/hp.c
import "x2cui" with App, Ui;
#include <stdbool.h>

enum { WIDTH = 320, HEIGHT = 200, CELLS = WIDTH * HEIGHT, ILL = 99 };
typedef struct { double g, k1, k2; } Rule;
typedef struct { unsigned char cells[CELLS]; } World;

// Try returning 1 instead of 0 when an ill cell recovers.
static int Rule.next(Rule rule, int cell, int infected, int ill, int sum) {
  if (cell == ILL) return 0;
  int value = cell == 0
    ? (int)(infected / rule.k1) + (int)(ill / rule.k2)
    : (cell + sum) / (infected + 1) + rule.g;
  return value < ILL ? value : ILL;
}

// All eight neighbors wrap around the edges. Read only the old generation.
static void World.step(World &world, Rule rule) {
  World next;
  for (int y = 0; y < HEIGHT; y++) {
    for (int x = 0; x < WIDTH; x++) {
      int infected = 0, ill = 0, sum = 0;
      for (int dy = -1; dy <= 1; dy++) {
        int row = (y + dy + HEIGHT) % HEIGHT;
        for (int dx = -1; dx <= 1; dx++) {
          if (dx == 0 && dy == 0) continue;
          int col = (x + dx + WIDTH) % WIDTH;
          int cell = world.cells[row * WIDTH + col];
          sum += cell;
          if (cell == ILL) ill++;
          else if (cell > 0) infected++;
        }
      }
      int i = y * WIDTH + x;
      next.cells[i] = rule.next(world.cells[i], infected, ill, sum);
    }
  }
  world = next;
}

// Use the same initial conditions to compare different rules.
static void World.seed(World &world) {
  unsigned seed = 73;
  for (int i = 0; i < CELLS; i++) {
    seed = 1664525 * seed + 1013904223;
    world.cells[i] = (seed >> 8) % ILL;
  }
}

static void paint(const World &world, bool violet, cui_color *pixels) {
  cui_color colors[ILL + 1];
  for (int i = 0; i <= ILL; i++) {
    float t = i / (float)ILL;
    colors[i] = violet
      ? (cui_color){12 + 240 * t, 19 + 153 * t * t, 40 + 180 * t, 255}
      : (cui_color){
          10 + 237 * t * t * t, 24 + 201 * t, 38 + 632 * t * (1 - t), 255
        };
  }
  for (int i = 0; i < CELLS; i++) pixels[i] = colors[world.cells[i]];
}

int main(void) {
  App app = auto App.open(
    title: "Hodgepodge machine", width: 760, height: 600);
  Ui ui = app.ui();
  Rule rule = {34, 2, 3};
  static World world;
  static cui_color pixels[CELLS];
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, violet = false;
  int generation = 0;
  double due = 0;

  while (app.frame()) {
    bool step, restart, recolor;
    ui.column (width: fill, height: fill, pad: 12, gap: 10) {
      ui.row (gap: 8, width: fill, wrap: true, align: center) {
        if (ui.button(running ? "Pause" : "Play", variant: primary))
          running = !running;
        step = ui.button("Step");
        if (step) running = false;
        restart = ui.button("Restart") || !image;
        recolor = ui.button("Palette");
        if (ui.button("Fit")) view = (cui_image_view){0};
      }
      ui.row (gap: 10, width: fill, wrap: true, align: center) {
        ui.number("g", rule.g, 0, 99, label: "Growth (g)", width: 112);
        ui.number(
          "k1", rule.k1, 0.5, 10, label: "Infected (k1)", width: 112,
          step: 0.1, decimals: 1);
        ui.number(
          "k2", rule.k2, 0.5, 10, label: "Ill (k2)", width: 112,
          step: 0.1, decimals: 1);
      }
      // One snapshot of the controls and at most one generation per frame.
      bool advance = step || (running && ui.time() >= due);
      if (restart) {
        world.seed();
        generation = 0;
      }
      else if (advance) {
        world.step(rule);
        generation++;
      }
      if (restart || advance) due = ui.time() + 1.0 / 60;
      if (recolor) violet = !violet;
      if (restart || advance || recolor) {
        paint(world, violet, pixels);
        if (!image) image = ui.image_create(WIDTH, HEIGHT, pixels);
        else cui_image_update(ui, image, 0, 0, WIDTH, HEIGHT, pixels, 0);
      }
      ui.image_viewer(
        "world", image, WIDTH, HEIGHT, view, width: fill, height: fill,
        no_toolbar: true);
      ui.text(%"Generation $generation    Drag to pan, scroll to zoom.");
    }
    if (running) ui.request_wakeup(due - ui.time());
  }
  if (image) ui.image_destroy(image);
  return 0;
}
