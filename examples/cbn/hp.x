// Hodgepodge machine. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/hp.c
import "x2cui" with App, Ui;
#include <stdbool.h>
#include <stdlib.h>
#include <stdio.h>
#include <math.h>
#include "random.x"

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
static void World.seed(World &world) {
  unsigned seed = 73;
  for (int i = 0; i < world.width * world.height; i++) {
    seed = 1664525 * seed + 1013904223;
    world.cells[i] = (seed >> 8) % ILL;
  }
}

module { "chrome.x" }

static void paint(
  const World &world, const Palette &p, bool rotate, cui_color *pixels) {
  int w = world.width, h = world.height;
  for (int y = 0; y < h; y++)
    for (int x = 0; x < w; x++) {
      int i = y * w + x;
      pixels[rotate ? x * h + h - 1 - y : i] = p.colors[99 * world.cells[i] / ILL];
    }
}

static void parameters(Ui ui, Rule &rule, Rule defaults, bool compact, cui_control_size size) {
  static int page;
  ui.row (width: fill, gap: 4, align: center) {
    if (compact) {
      ui.box (width: fill)
        ui.segmented("rule", %("Growth" "Infection" "Illness"), page, size: size);
    } else {
      ui.text("Infection rule", size: 15, font: medium);
      ui.spacer();
    }
    if (ui.icon_button(rotate_ccw, size: size, variant: ghost, tooltip: "Reset all parameters"))
      rule = defaults;
  }
  if (!compact) ui.separator();
  if (!compact || page == 0)
    chrome_scrub(ui, compact ? "Growth per step" : "Growth", rule.g, 0, 99, 1, 0);
  if (!compact || page == 1)
    chrome_scrub(ui, "Infection divisor", rule.k1, 0.5, 10, 0.1, 1);
  if (!compact || page == 2)
    chrome_scrub(ui, "Illness divisor", rule.k2, 0.5, 10, 0.1, 1);
}

static void key(Ui ui, cui_color color, String state) {
  ui.row (gap: 5, align: center) {
    ui.box (width: 12, height: 12, radius: 3, bg: color) {}
    ui.text(state, size: 12);
  }
}

static void explain(Ui ui, const Palette &palette, bool brief) {
  if (!brief) ui.label("Hodgepodge machine");
  ui.row (gap: 14) {
    key(ui, palette.colors[0], "Healthy");
    key(ui, palette.colors[49], "Infected");
    key(ui, palette.colors[99], "Ill");
  }
  ui.text("Ill cells recover in one step. Drag Growth sideways or click to type 12.");
  if (!brief) ui.text("Step through Rule.next to see each change.");
}

int main(void) {
  App app = auto App.open(
    title: "Hodgepodge machine", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Rule defaults = {13, 2.6, 3}, rule = defaults;
  unsigned char *cells = xcalloc(CAPACITY, sizeof *cells);
  unsigned char *next = xcalloc(CAPACITY, sizeof *next);
  World world = {.cells = cells, .next = next};
  cui_color *pixels = xcalloc(CAPACITY, sizeof *pixels);
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, rotated = false;
  chrome_colors();
  chrome_generations = true;
  chrome_rate(10, 60, 1);
  int generation = 0;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    cui_vec2 screen = ui.viewport_size();
    bool step, reset;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_play(ui, running, step, reset);
        chrome_settings(ui);
        bool short_view = screen.y < 2 * chrome_bar_height + 248;
        ui.popover ("parameters", width: short_view ? fmin(screen.x - 16, 304) : 224,
                    placement: bottom_end, gap: 8, pad: short_view ? 8 : 12)
          parameters(ui, rule, defaults, short_view, chrome_size);
        chrome_info(ui, chrome_compact);
        ui.popover ("help", width: 288, placement: bottom_end, gap: 8, pad: 12) {
          chrome_overflow_actions(ui, running, step, reset);
          explain(ui, chrome_palette, screen.y < 310);
        }
      }
      if (!image) reset = true;

      // A layout change rotates the image without restarting the world.
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 2 * chrome_bar_height);
      bool advance = chrome_steps(ui, running, step) != 0;
      if (!image) {
        double scale = sqrt(CAPACITY / (w * h));
        world.width = w * scale;
        world.height = h * scale;
      }
      if (reset) {
        world.seed();
        generation = 0;
      }
      else if (advance) {
        world.step(rule);
        generation++;
      }
      bool rotate = (w < h) != (world.width < world.height);
      if (reset || rotate != rotated) {
        rotated = rotate;
        view = (cui_image_view){0};
        if (image) ui.image_destroy(image);
        image = 0;
      }
      int cols = rotate ? world.height : world.width;
      int rows = rotate ? world.width : world.height;
      if (!image || advance || chrome_recolor) {
        paint(world, chrome_palette, rotate, pixels);
        if (!image) image = ui.image_create(cols, rows, pixels);
        else cui_image_update(ui, image, 0, 0, cols, rows, pixels, 0);
      }
      ui.image_viewer(
        "world", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: true);
      chrome_footer(ui, chrome_width < 460 ? String.format("Gen %d", generation) :
        String.format("Generation %d   %s", generation, running ? "Running" : "Paused"));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
