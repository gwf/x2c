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
  bool hovered, pressed, focused;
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
    else {
      // Preserve the lightness sequence when a hue leaves the display gamut.
      float chroma = 0.07 + 0.5 * t * (1 - t);
      cui_color c;
      do {
        c = cui_oklch(0.2 + 0.75 * t, chroma, hue + turn * t, 1);
        chroma *= 0.9;
      } while (!c.r || !c.g || !c.b || c.r == 255 || c.g == 255 || c.b == 255);
      p.colors[i] = c;
    }
  }
}

static void ramp(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Palette *p = data;
  if (p->hovered || p->focused)
    ui.draw_rect_border(area, (cui_corners){10, 10, 10, 10},
      cui_token_color(ui, p->pressed ? CUI_TOKEN_ACTIVE : CUI_TOKEN_HOVER),
      cui_token_color(ui, CUI_TOKEN_FOCUS_RING), p->focused ? 2 : 0);
  float x = area.x + 10, y = area.y + area.h / 2, dx = (area.w - 20) / (ILL + 1);
  ui.draw_circle((cui_vec2){x, y}, 6, p->colors[0]);
  ui.draw_circle((cui_vec2){area.x + area.w - 10, y}, 6, p->colors[ILL]);
  for (int i = 0; i <= ILL; i++)
    ui.draw_rect((cui_rect){x + i * dx, y - 6, dx + 1, 12},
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
  Ui ui, String label, String id, double &value, double low, double high, int scale, bool touch) {
  if (touch) {
    // Keep the step buttons large enough to tap on either side of the slider.
    ui.id (id) ui.row (width: fill, gap: 8, align: center) {
      if (ui.icon_button(minus, size: lg, disabled: value <= low, tooltip: "Decrease"))
        value = (round(value * scale) - 1) / scale;
      float v = value;
      if (ui.slider(label, v, low, high, step: 1.0 / scale, show_value: true,
                    format: scale == 1 ? "%.0f" : "%.1f"))
        value = round(v * scale) / scale;
      if (ui.icon_button(plus, size: lg, disabled: value >= high, tooltip: "Increase"))
        value = (round(value * scale) + 1) / scale;
    }
    return;
  }
  ui.row (width: fill, gap: 12, align: center) {
    float tick = round(value * scale);
    if (ui.slider(label, tick, low * scale, high * scale, step: 1))
      value = tick / (double)scale;
    // Typing can supply more digits than the field displays.
    if (ui.number(id, value, low, high, width: 112, step: 1.0 / scale,
                  decimals: scale == 1 ? 0 : 1))
      value = round(value * scale) / scale;
  }
}

static void parameters(Ui ui, Rule &rule, Rule defaults, bool short_view, bool touch) {
  static int page;
  if (short_view) ui.row (gap: 4, align: center) {
    ui.segmented("rule", %("Growth" "Infection" "Illness"), page, size: lg);
    if (ui.button("Reset all", size: lg, width: 96)) rule = defaults;
  }
  else ui.label("Infection rule");
  if (!short_view || page == 0) parameter(ui, "Growth", "g", rule.g, 0, 99, 1, touch);
  if (!short_view || page == 1)
    parameter(ui, "Infection divisor", "k1", rule.k1, 0.5, 10, 10, touch);
  if (!short_view || page == 2)
    parameter(ui, "Illness divisor", "k2", rule.k2, 0.5, 10, 10, touch);
  if (!short_view) ui.row (gap: 10, align: center) {
    if (ui.button("Reset all three", size: touch ? CUI_SIZE_LG : CUI_SIZE_MD))
      rule = defaults;
    ui.text(String.format("%.0f / %.1f / %.1f", defaults.g, defaults.k1, defaults.k2),
            size: 12, color: text_secondary);
  }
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
    key(ui, palette.colors[ILL / 2], "Infected");
    key(ui, palette.colors[ILL], "Ill");
  }
  ui.text("Ill cells recover in one step. Set Growth to 12 and watch the waves.");
  if (!brief) ui.text("Step through Rule.next to see each change.");
}

static bool action(Ui ui, const char *icon, String name, cui_control_size size,
                   bool label, bool selected) {
  if (label) return ui.button(name, icon: icon, size: size, variant: ghost,
                              selected: selected);
  bool clicked = ui.icon_button(icon, size: size, variant: ghost, selected: selected);
  if (!selected && !clicked) ui.tooltip(name);
  return clicked;
}

// The browser reads the last completed frame before routing Escape or Tab.
enum { PANEL_OPEN = 1, LAST_CONTROL = 2 };
unsigned char x2c_embed_keys;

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

  bool embedded = getenv("X2C_EMBED") != NULL;
  bool touch = getenv("X2C_TOUCH") != NULL;
  int button = touch ? 44 : 36;
  int bar = button + 8;
  cui_control_size size = touch ? CUI_SIZE_LG : CUI_SIZE_MD;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    cui_vec2 screen = ui.viewport_size();
    bool compact = screen.x < 5 * button + 152;
    bool overflow = screen.x < 4 * button + 168;
    bool labels = screen.x >= (touch ? 850 : 800);
    bool step, reset = !image;
    ui.column (width: fill, height: fill, gap: 0) {
      ui.row (width: fill, height: bar, pad_x: 6, pad_y: 4, gap: 3,
              align: center, bg: surface) {
        ui.box (width: labels ? (touch ? 106 : 92) : button, align: center) {
          if (action(ui, running ? CUI_ICON_PAUSE : CUI_ICON_PLAY,
                     running ? "Pause" : "Play", size, labels, false)) {
            running = !running;
            due = ui.time();
          }
        }
        step = !overflow && action(ui, CUI_ICON_SKIP_FORWARD, "Step", size, labels, false);
        if (step) running = false;
        if (!compact && action(ui, CUI_ICON_ROTATE_CCW, "Restart", size, labels, false))
          reset = true;
        int actions = overflow ? 3 : compact ? 4 : 5;
        float room = screen.x - actions * (button + 3) - 78;
        float track = labels ? 240 : fmin(240, room);
        // Give 1-11 gen/s three times the travel per step. Arrow keys
        // still adjust the rate by a single generation per second.
        float pos = speed <= 11 ? (speed - 1) * 3 : speed + 19;
        float previous = pos;
        ui.box (width: track, pad_x: 3)
          if (ui.slider("##speed", pos, 0, 79, step: 1)) {
            if (!cui_mouse_down(ui, CUI_MOUSE_LEFT) && fabs(pos - previous) == 1)
              speed += pos - previous;
            else speed = pos <= 30 ? round(pos / 3) + 1 : pos - 19;
            due = ui.time() + 1.0 / speed;
          }
        ui.tooltip("Generations per second");
        ui.box (width: 60, align: center)
          ui.text(String.format("%.0f gen/s", speed), size: 12, nowrap: true);
        ui.spacer();
        if (action(ui, CUI_ICON_SLIDERS_HORIZONTAL, "Parameters", size, labels,
                   ui.popover_is_open("parameters")))
          ui.popover_toggle("parameters");
        ui.popover ("parameters", width: 304, placement: bottom_end, gap: 5, pad: 6)
          parameters(ui, rule, defaults, screen.y < 2 * bar + 268, touch);
        if (action(ui, compact ? CUI_ICON_ELLIPSIS : CUI_ICON_CIRCLE_HELP,
                   compact ? "More" : "Help", size, false, ui.popover_is_open("help")))
          ui.popover_toggle("help");
        ui.popover ("help", width: 296, placement: bottom_end, gap: 8, pad: 12) {
          if (compact) ui.row (gap: 6) {
            if (overflow && ui.button("Step", icon: skip_forward, size: size)) {
              step = true;
              running = false;
              ui.popover_close("help");
            }
            if (ui.button("Restart", icon: rotate_ccw, size: size)) {
              reset = true;
              ui.popover_close("help");
            }
          }
          explain(ui, palette, screen.y < 310);
        }
      }

      // A layout change rotates the image without restarting the world.
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 2 * bar);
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
      ui.row (width: fill, height: bar, pad_x: 6, pad_y: 4, gap: 4,
              align: center, bg: surface) {
        // Reserve both arrows, the browser button, padding and six gaps.
        float room = screen.x - 3 * button - 36;
        float width = fmin(128, room - 84);
        float counter = fmin(124, room - width);
        float status = fmin(64, room - width - counter);
        ui.box (width: counter)
          ui.text(String.format(counter < 124 ? "Gen %d" : "Generation %d", generation),
                  size: 12, color: text_secondary, nowrap: true);
        ui.spacer();
        bool back = ui.icon_button(chevron_left, size: size, variant: ghost,
                                   disabled: !palette.index, tooltip: "Previous palette");
        cui_canvas_result strip = cui_canvas_ex(
          ui, "palette", CUI_PX(width), CUI_PX(button), ramp, &palette, 0,
          &(cui_canvas_opts){.focusable = true});
        palette.hovered = strip.hovered;
        palette.pressed = strip.pressed;
        palette.focused = cui_focus_visible(ui, cui_last_id(ui));
        if (strip.hovered) cui_set_cursor(ui, CUI_CURSOR_HAND);
        ui.tooltip("Next palette");
        bool forward = ui.icon_button(chevron_right, size: size, variant: ghost,
                                      tooltip: "Next palette");
        x2c_embed_keys = ui.popover_is_open("parameters") || ui.popover_is_open("help")
          ? PANEL_OPEN : cui_focus_visible(ui, cui_last_id(ui)) ? LAST_CONTROL : 0;
        recolor = back || forward || strip.clicked;
        if (recolor) {
          if (back) palette.index--;
          else palette.index++;
          palette.choose();
          ui.request_redraw();
        }
        ui.spacer();
        ui.box (width: status, align: center) {
          if (status >= 64)
            ui.text(running ? "Running" : "Paused", size: 12, color: text_secondary);
        }
        // Match the browser button with a final Tab stop in the canvas.
        if (embedded)
          cui_canvas_ex(ui, "size", CUI_PX(button), CUI_PX(button), NULL, NULL, 0,
                        &(cui_canvas_opts){.focusable = true});
        else ui.box (width: button) {}
      }
    }
    if (running) ui.request_wakeup(fmax(0, due - ui.time()));
  }
  if (image) ui.image_destroy(image);
  return 0;
}
