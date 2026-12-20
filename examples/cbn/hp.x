// Hodgepodge machine. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/hp.c
import "x2cui" with App, Ui;
#include <stdbool.h>
#include <stdlib.h>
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

// A position reproduces its colors without keeping the preceding palettes.
typedef struct {
  uint64_t seed, index;
  cui_color colors[ILL + 1];
} Palette;

static void Palette.choose(Palette &p) {
  Random rng = Random.new(p.seed + p.index);
  float hue = rng.below(360), turn = 80 + rng.below(160);
  if (rng.below(2)) turn = -turn;
  for (int i = 0; i <= ILL; i++) {
    float t = i / (float)ILL;
    if (!p.index)
      p.colors[i] = (cui_color){
        10 + 237 * t * t * t, 24 + 201 * t, 38 + 632 * t * (1 - t), 255};
    else if (p.index == 1)
      p.colors[i] = (cui_color){12 + 240 * t, 19 + 153 * t * t, 40 + 180 * t, 255};
    else
      p.colors[i] = cui_oklch(
        0.2 + 0.75 * t, 0.07 + 0.5 * t * (1 - t), hue + turn * t, 1);
  }
}

static void ramp(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Palette *p = data;
  float dx = area.w / (ILL + 1);
  for (int i = 0; i <= ILL; i++)
    ui.draw_rect((cui_rect){area.x + i * dx, area.y + area.h / 2 - 6, dx + 1, 12},
                 (cui_corners){0}, p->colors[i]);
}

static void paint(
  const World &world, const Palette &p, bool rotate, cui_color *pixels) {
  int w = world.width, h = world.height;
  for (int y = 0; y < h; y++)
    for (int x = 0; x < w; x++) {
      int i = y * w + x;
      pixels[rotate ? x * h + h - 1 - y : i] = p.colors[world.cells[i]];
    }
}

static void parameter(
  Ui ui, String label, String id, double &value, double low, double high, int scale) {
  ui.row (width: fill, gap: 12, align: center) {
    // Use whole slider ticks so both inputs produce the same tenths.
    float tick = round(value * scale);
    if (ui.slider(label, tick, low * scale, high * scale, step: 1))
      value = tick / (double)scale;
    ui.number(id, value, low, high, width: 104, step: 1.0 / scale,
              decimals: scale == 1 ? 0 : 1);
  }
}

static void explain(Ui ui) {
  ui.text("The ramp runs from healthy through infected to ill. "
          "Ill cells recover in one generation.");
  ui.text("Lower Growth to 12 and watch the waves. "
          "Step to see how Rule.next changes each cell.");
}

int main(void) {
  App app = auto App.open(
    title: "Hodgepodge machine", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Rule defaults = {34, 2, 3}, rule = defaults;
  static unsigned char cells[CAPACITY], next[CAPACITY];
  World world = {.cells = cells, .next = next};
  static cui_color pixels[CAPACITY];
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, rotated = false, recolor = false;
  Palette palette = {0};
  Random.secure_fill(&palette.seed, sizeof palette.seed);
  palette.choose();
  float speed = 60;
  int generation = 0;
  double due = 0;

  enum { FOOTER = 44 };
  bool touch = getenv("X2C_TOUCH") != NULL;
  int toolbar = touch ? 44 : 36;
  cui_control_size button_size = touch ? CUI_SIZE_LG : CUI_SIZE_MD;
  while (app.frame()) {
    cui_vec2 screen = ui.viewport_size();
    bool compact = screen.x < 390;
    bool inline_help = screen.x < 370;
    bool step, reset;
    ui.column (width: fill, height: fill, gap: 0) {
      ui.row (width: fill, height: toolbar, gap: 0, align: center, bg: surface) {
        if (ui.icon_button(running ? CUI_ICON_PAUSE : CUI_ICON_PLAY,
                           size: button_size, tooltip: running ? "Pause" : "Play",
                           variant: ghost, selected: running)) {
          running = !running;
          due = ui.time();
        }
        step = ui.icon_button(skip_forward, size: button_size, variant: ghost,
                              tooltip: "Step one generation");
        if (step) running = false;
        reset = ui.icon_button(rotate_ccw, size: button_size, variant: ghost,
                               tooltip: "Restart") || !image;
        ui.box (width: fill, max_width: 260)
          if (ui.slider("##speed", speed, 1, 60, step: 1))
            due = ui.time() + 1.0 / speed;
        ui.tooltip("Generations per second");
        ui.box (width: 66, align: center) ui.textf("%.0f gen/s", speed);
        if (screen.x >= 600) ui.spacer();
        if (ui.icon_button(sliders_horizontal, size: button_size, variant: ghost,
                           tooltip: "Parameters"))
          ui.popover_toggle("parameters");
        ui.popover ("parameters", width: 296, placement: bottom_end) {
          ui.label("Infection rule");
          parameter(ui, "Growth", "g", rule.g, 0, 99, 1);
          parameter(ui, "Infection divisor", "k1", rule.k1, 0.5, 10, 10);
          parameter(ui, "Illness divisor", "k2", rule.k2, 0.5, 10, 10);
          if (ui.button("Restore defaults")) rule = defaults;
          if (inline_help) explain(ui);
        }
        if (!inline_help) {
          if (ui.icon_button(circle_help, size: button_size, variant: ghost,
                             tooltip: "About Hodgepodge"))
            ui.popover_toggle("help");
          ui.popover ("help", width: 280, placement: bottom_end) {
            ui.label("Hodgepodge machine");
            explain(ui);
          }
        }
      }

      // A layout change rotates the image without restarting the world.
      double w = fmax(1, screen.x), h = fmax(1, screen.y - toolbar - FOOTER);
      bool advance = step || (running && ui.time() >= due);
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
      if (reset || advance) {
        double interval = 1.0 / speed;
        // Keep the cadence across small frame delays. Drop missed steps after a stall.
        if (reset || step || ui.time() - due >= interval) due = ui.time();
        due += interval;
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
      if (!image || advance || recolor) {
        paint(world, palette, rotate, pixels);
        if (!image) image = ui.image_create(cols, rows, pixels);
        else cui_image_update(ui, image, 0, 0, cols, rows, pixels, 0);
      }
      ui.image_viewer(
        "world", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: true);
      ui.row (width: fill, height: FOOTER, pad_x: 6, gap: 0, align: center, bg: surface) {
        ui.textf(compact ? "Gen %d" : "Generation %d", generation);
        ui.spacer();
        bool back = ui.icon_button(chevron_left, size: lg, variant: ghost,
                                   disabled: !palette.index, tooltip: "Previous palette");
        cui_canvas_result strip = ui.canvas(
          "palette", compact ? 76 : 128, FOOTER, ramp, &palette, sizeof palette);
        ui.tooltip("Next palette");
        bool forward = ui.icon_button(chevron_right, size: lg, variant: ghost,
                                      tooltip: "Next palette");
        recolor = back || forward || strip.clicked;
        if (recolor) {
          if (back) palette.index--;
          else palette.index++;
          palette.choose();
          ui.request_redraw();
        }
        ui.spacer();
        if (screen.x >= 480) ui.text(running ? "Running" : "Paused", size: 12);
        // The embedding page places its size button here.
        ui.box (width: FOOTER) {}
      }
    }
    if (running) ui.request_wakeup(fmax(0, due - ui.time()));
  }
  if (image) ui.image_destroy(image);
  return 0;
}
