// Shared controls for the CBN examples.
#include <math.h>
#include <stdlib.h>
#include "random.x"

int chrome_button, chrome_bar_height;
float chrome_width;
cui_control_size chrome_size;
bool chrome_labels, chrome_touch;

// The browser reads the last completed frame before routing Escape or Tab.
enum { PANEL_OPEN = 1, LAST_CONTROL = 2 };
unsigned char x2c_embed_keys;

void chrome_begin(Ui ui) {
  chrome_touch = getenv("X2C_TOUCH") != NULL;
  chrome_button = chrome_touch ? 44 : 36;
  chrome_size = chrome_touch ? CUI_SIZE_LG : CUI_SIZE_MD;
  chrome_bar_height = chrome_button + 8;
  chrome_width = ui.viewport_size().x;
  chrome_labels = chrome_width >= (chrome_touch ? 850 : 800);
}

macro Decorator $control.chrome_bar(Stmt $body, Expr $ui) { {
  chrome_begin($ui);
  $ui.row (width: CUI_FILL, height: chrome_bar_height, pad_x: 6, pad_y: 4,
           gap: 3, align: CUI_ALIGN_CENTER, bg: CUI_COLOR_SURFACE) $body
} }
keyword chrome_bar $control.chrome_bar;

bool chrome_action(Ui ui, const char *icon, String name) {
  if (chrome_labels)
    return ui.button(name, icon: icon, size: chrome_size, variant: ghost);
  return ui.icon_button(icon, size: chrome_size, variant: ghost, tooltip: name);
}

void chrome_transport(Ui ui, bool &running, bool &step, bool &reset) {
  ui.box (width: chrome_labels ? (chrome_touch ? 106 : 92) : chrome_button) {
    if (chrome_action(ui, running ? CUI_ICON_PAUSE : CUI_ICON_PLAY,
                      running ? "Pause" : "Play"))
      running = !running;
  }
  step = chrome_action(ui, CUI_ICON_SKIP_FORWARD, "Step");
  if (step) running = false;
  reset = chrome_action(ui, CUI_ICON_ROTATE_CCW, "Restart");
}

// Schedule model work, independently of display refresh. Never accumulate
// a backlog beyond one batch if a page was suspended.
bool chrome_generations;
int chrome_speed, chrome_max, chrome_batch, chrome_hz;
double chrome_due;
void chrome_rate(int initial, int maximum, int batch) {
  chrome_speed = initial;
  chrome_max = maximum;
  chrome_batch = batch;
  chrome_hz = maximum / batch;
}

int chrome_steps(Ui ui, bool running, bool step) {
  if (!running || step) {
    chrome_due = 0;
    return step ? 1 : 0;
  }
  double now = ui.time();
  int count = 0;
  if (now >= chrome_due) {
    int batch = fmin(chrome_batch, ceil(chrome_speed / (double)chrome_hz));
    double interval = batch / (double)chrome_speed;
    if (now - chrome_due >= interval) chrome_due = now;
    chrome_due += interval;
    count = batch;
  }
  ui.request_wakeup(chrome_due - now);
  return count;
}

bool chrome_compact, chrome_overflow;

void chrome_play(Ui ui, bool &running, bool &step, bool &reset) {
  chrome_compact = chrome_width < 5 * chrome_button + 158;
  chrome_overflow = chrome_width < 4 * chrome_button + 170;
  if (chrome_compact) {
    if (chrome_action(ui, running ? CUI_ICON_PAUSE : CUI_ICON_PLAY,
                      running ? "Pause" : "Play")) running = !running;
    step = !chrome_overflow && chrome_action(ui, CUI_ICON_SKIP_FORWARD, "Step");
    if (step) running = false;
    reset = false;
  } else chrome_transport(ui, running, step, reset);
  int actions = chrome_overflow ? 3 : chrome_compact ? 4 : 5;
  float room = chrome_width - actions * (chrome_button + 3) - 78;
  // Logarithmic travel for large batches, extra space for the first ten
  // steps on ordinary controls. Arrow keys always change one step.
  bool large = chrome_max > 100;
  float pos = large ? round(log(chrome_speed) * 30)
                    : chrome_speed + 2 * fmin(chrome_speed - 1, 10);
  float end = large ? round(log(chrome_max) * 30) : chrome_max + 2 * fmin(chrome_max - 1, 10);
  if (large && chrome_speed < chrome_max) pos = fmin(pos, end - 1);
  float previous = pos;
  ui.box (width: chrome_labels ? 220 : fmin(220, room), pad_x: 3)
    if (ui.slider("##speed", pos, large ? 0 : 1, end, step: 1)) {
      if (!cui_mouse_down(ui, CUI_MOUSE_LEFT) && fabs(pos - previous) == 1)
        chrome_speed = fmin(chrome_max, fmax(1, chrome_speed + pos - previous));
      else if (large) chrome_speed = pos == end ? chrome_max : round(exp(pos / 30));
      else chrome_speed = pos <= 31 ? 1 + round((pos - 1) / 3) : pos - 20;
      chrome_due = 0;
    }
  ui.tooltip(chrome_generations ? "Generations per second" : "Steps per second");
  ui.box (width: 60, align: center)
    ui.text(String.format(chrome_generations ? "%d gen/s" : "%d/s", chrome_speed), size: 12, nowrap: true);
}

void chrome_info(Ui ui, bool more) {
  bool open = ui.popover_is_open("help");
  if (ui.icon_button(more ? CUI_ICON_ELLIPSIS : CUI_ICON_CIRCLE_HELP,
                     size: chrome_size, variant: ghost, selected: open))
    ui.popover_toggle("help");
  if (!open) ui.tooltip(more ? "More" : "Help");
}

void chrome_help(Ui ui, String help) {
  chrome_info(ui, false);
  ui.popover ("help", width: fmin(288, chrome_width - 16), placement: bottom_end,
              gap: 8, pad: 12)
    ui.text(help);
}

void chrome_overflow_actions(Ui ui, bool &running, bool &step, bool &reset) {
  if (chrome_compact) ui.row (gap: 6) {
    if (chrome_overflow && ui.button("Step", icon: skip_forward, size: chrome_size)) {
      step = true;
      running = false;
      ui.popover_close("help");
    }
    if (ui.button("Restart", icon: rotate_ccw, size: chrome_size)) {
      reset = true;
      ui.popover_close("help");
    }
  }
}

void chrome_more(Ui ui, bool &running, bool &step, bool &reset, String help) {
  chrome_info(ui, chrome_compact);
  ui.popover ("help", width: fmin(288, chrome_width - 16), placement: bottom_end,
              gap: 8, pad: 12) {
    chrome_overflow_actions(ui, running, step, reset);
    ui.text(help);
  }
}

void chrome_settings(Ui ui) {
  ui.spacer();
  bool open = ui.popover_is_open("parameters");
  if (ui.icon_button(sliders_horizontal, size: chrome_size, variant: ghost,
                     selected: open)) ui.popover_toggle("parameters");
  if (!open) ui.tooltip("Parameters");
}


// Keep paging and Reset visible when the controls outgrow a short pane.
bool chrome_reset;
void chrome_header(Ui ui, String title) {
  cui_rect window = ui.get_rect(ui.make_id("controls"));
  cui_rect content = ui.get_rect(ui.make_id("fields"));
  ui.row (width: fill, gap: 4, align: center) {
    if (content.h > window.h + 1) {
      float offset = window.y - content.y;
      float page = fmax(44, floor(window.h / 44) * 44);
      if (ui.icon_button(chevron_up, size: chrome_size, variant: ghost,
                         disabled: offset < 1, tooltip: "Previous parameters"))
        ui.scroll_to("controls", offset - page);
      if (ui.icon_button(chevron_down, size: chrome_size, variant: ghost,
                         disabled: offset + window.h >= content.h - 1,
                         tooltip: "More parameters"))
        ui.scroll_to("controls", offset + page);
    } else ui.text(title, size: 15, font: medium);
    ui.spacer();
    chrome_reset = ui.icon_button(rotate_ccw, size: chrome_size, variant: ghost,
                                  tooltip: "Reset all parameters");
  }
}

macro Decorator $control.chrome_panel(Stmt $body, Expr $ui, Expr $title) { {
  chrome_settings($ui);
  $ui.popover ("parameters", width: 220, placement: CUI_PLACE_BOTTOM_END, gap: 6, pad: 8) {
    chrome_header($ui, $title);
    $ui.column (id: "controls", width: CUI_FILL, scroll_y: true,
                max_height: $ui.viewport_size().y - 2 * chrome_bar_height - chrome_button - 28)
      $ui.column (id: "fields", width: CUI_FILL, gap: 8) $body
  }
} }
keyword chrome_panel $control.chrome_panel;


bool chrome_scrub(Ui ui, String label, double &value, double low, double high,
                         double step, int decimals) {
  float v = value;
  if (!ui.scrub(label, v, low, high, step: step, width: fill,
                format: String.format("%%.%df", decimals))) return false;
  double scale = pow(10, decimals);
  double before = value;
  value = fmin(high, fmax(low, roundf(v * scale) / scale));
  return value != before;
}


// A position reproduces its colors without keeping the preceding palettes.
typedef struct {
  uint64_t seed, index;
  cui_color colors[100];
  bool hovered, pressed, focused;
} Palette;

static void Palette.choose(Palette &p) {
  Random rng = Random.new(p.seed + p.index);
  float hue = rng.below(360), turn = 80 + rng.below(160);
  if (rng.below(2)) turn = -turn;
  for (int i = 0; i <= 99; i++) {
    float t = i / 99.0f;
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

void chrome_ramp(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Palette *p = data;
  if (p->hovered || p->focused)
    ui.draw_rect_border(area, (cui_corners){10, 10, 10, 10},
      cui_token_color(ui, p->pressed ? CUI_TOKEN_ACTIVE : CUI_TOKEN_HOVER),
      cui_token_color(ui, CUI_TOKEN_FOCUS_RING), p->focused ? 2 : 0);
  float x = area.x + 10, y = area.y + area.h / 2, dx = (area.w - 20) / 100;
  ui.draw_circle((cui_vec2){x, y}, 6, p->colors[0]);
  ui.draw_circle((cui_vec2){area.x + area.w - 10, y}, 6, p->colors[99]);
  for (int i = 0; i <= 99; i++)
    ui.draw_rect((cui_rect){x + i * dx, y - 6, dx + 1, 12},
                 (cui_corners){0}, p->colors[i]);
}

uint64_t chrome_index;
bool chrome_recolor, chrome_has_colors;
Palette chrome_palette;

void chrome_colors(void) {
  chrome_has_colors = true;
  Random.secure_fill(&chrome_palette.seed, sizeof chrome_palette.seed);
  chrome_palette.choose();
}

cui_color chrome_color(float fraction, cui_color original) {
  if (!chrome_index) return original;
  int i = fmin(99, fmax(0, fraction * 99));
  cui_color color = chrome_palette.colors[i];
  color.a = original.a;
  return color;
}

void chrome_footer(Ui ui, String status) {
  chrome_recolor = false;
  ui.row (width: fill, height: chrome_bar_height, pad_x: 6, pad_y: 4, gap: 4,
          align: center, bg: surface) {
    float room = chrome_width - chrome_button - 24;
    float width = fmin(128, room - 2 * chrome_button - 96);
    ui.box (width: chrome_has_colors ? room - width - 2 * chrome_button - 12 : room,
            clip: true)
      ui.text(status, size: 12, color: text_secondary, nowrap: true);
    ui.spacer();
    if (chrome_has_colors) {
      bool back = ui.icon_button(chevron_left, size: chrome_size, variant: ghost,
                                 disabled: !chrome_index, tooltip: "Previous palette");
      cui_canvas_result strip = cui_canvas_ex(
        ui, "palette", CUI_PX(width), CUI_PX(chrome_button), chrome_ramp, &chrome_palette, 0,
        &(cui_canvas_opts){.focusable = true});
      chrome_palette.hovered = strip.hovered;
      chrome_palette.pressed = strip.pressed;
      chrome_palette.focused = cui_focus_visible(ui, cui_last_id(ui));
      if (strip.hovered) cui_set_cursor(ui, CUI_CURSOR_HAND);
      ui.tooltip("Next palette");
      bool forward = ui.icon_button(chevron_right, size: chrome_size, variant: ghost,
                                    tooltip: "Next palette");
      chrome_recolor = back || forward || strip.clicked;
      if (chrome_recolor) {
        if (back) chrome_index--;
        else chrome_index++;
        chrome_palette.index = chrome_index;
        chrome_palette.choose();
        ui.request_redraw();
      }
    }
    if (getenv("X2C_EMBED")) {
      x2c_embed_keys = ui.popover_is_open("parameters") || ui.popover_is_open("help")
        ? PANEL_OPEN : cui_focus_visible(ui, cui_last_id(ui)) ? LAST_CONTROL : 0;
      cui_canvas_ex(ui, "size", CUI_PX(chrome_button), CUI_PX(chrome_button), NULL, NULL, 0,
                    &(cui_canvas_opts){.focusable = true});
    }
  }
}
