// L-systems. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/lsys.c
import "x2cui" with App, TextField, Ui;
#include <math.h>
module { "chrome.x" }

// The original Java applet's presets. Each line replaces one letter.
typedef struct {
  String name, axiom, rules;
  double depth, heading, turn, scale;
} System;

static System presets[] = {
  {"Weed", "F", "F=|[-F]|[+F][-F]F", 4, 0, 20, 0.6},
  {"Bush", "F", "F=FF+[+F-F-F]-[-F+F+F]", 4, 0, 25, 1},
  {"Tree", "F", "F=|[5+F][7-F]-|[4+F][6-F]-|[3+F][5-F]-|F", 4, 0, 8, 0.4},
  {"Twig", "F", "F=|[+F][-F]", 7, 0, 20, 0.5},
  {"Big H", "[F]--F", "F=|[+F][-F]", 8, 0, 90, 0.667},
  {"Two Ys", "[F]4-F", "F=|[+F][-F]", 8, 0, 45, 0.667},
  {"Koch island", "F++F++F", "F=F-F++F-F", 4, 90, 60, 1},
  {"Carpet", "F-F-F-F", "F=F[F]-F+F[--F]+F-F", 4, 0, 90, 1},
  {"Sierpinski", "F", "F=[-G+++F][-G+F][GG--F]\nG=GG", 6, 90, 60, 1},
  {"Snowflake", "F4-F4-F4-F4-F", "F=F4-F4-F10-F++F4-F", 4, 18, 18, 1},
  {"Penrose tiles", "[X]++[X]++[X]++[X]++[X]",
   "W=YF++ZF4-XF[-YF4-WF]++\nX=+YF--ZF[3-WF--XF]+\n"
   "Y=-WF++XF[3+YF++ZF]-\nZ=--YF4+WF[+ZF4+XF]--XF\nF=", 5, 0, 36, 1},
  {"Dragon", "F", "F=[+F][+G--G4-F]\nG=-G++G-", 11, 90, 45, 1}
};

typedef struct { double x, y, angle; } Turtle;
typedef struct { Turtle from, to; double size; } Stroke;
enum { CAPACITY = 10000 };
typedef struct {
  Stroke lines[CAPACITY];
  int count;
  double left, right, bottom, top;
} Figure;
typedef struct {
  String rules[26];
  double turn, scale;
  int budget;
} Grammar;

// Expand in place. F draws, G moves, and | draws at the current scale.
// Brackets save and restore the turtle, including its heading.
static String interpret(
  Grammar &g, Figure &fig, Turtle &t, String code, int depth, double size) {
  Turtle saved[64];
  int level = 0, turns = 0;
  foreach (int c in code) {
    if (--g.budget < 0) return "Too many commands. Reduce depth.";
    if (c >= 'a' && c <= 'z' && depth > 0) {
      String error = interpret(
        g, fig, t, g.rules[c - 'a'], depth - 1, size * g.scale);
      if (error) return error;
    }
    else if (c == 'f' || c == 'g' || c == '|') {
      Turtle start = t;
      t.x += sin(t.angle) * size;
      t.y += cos(t.angle) * size;
      if (c == 'g') continue;
      if (fig.count == CAPACITY) return "Too many lines. Reduce depth.";
      fig.lines[fig.count++] = (Stroke){start, t, size};
    }
    else if (c == '+' || c == '-') {
      t.angle += (c == '+' ? 1 : -1) * (turns ? turns : 1) * g.turn;
      turns = 0;
    }
    else if (c >= '0' && c <= '9') {
      if (turns > 999) return "Use at most four digits for a turn.";
      turns = turns * 10 + c - '0';
    }
    else if (c == '[') {
      if (level == 64) return "Too many nested branches.";
      saved[level++] = t;
      turns = 0;
    }
    else if (c == ']') {
      if (!level) return "Missing opening bracket.";
      t = saved[--level];
      turns = 0;
    }
    else if (c < 'a' || c > 'z') return "Unknown drawing command.";
  }
  return level ? "Missing closing bracket." : NULL;
}

static String draw(Figure &fig, System s) {
  double rad = acos(-1) / 180;
  Grammar g = {.turn = s.turn * rad, .scale = s.scale, .budget = 150000};
  String letters = "abcdefghijklmnopqrstuvwxyz";
  for (int i = 0; i < 26; i++) g.rules[i] = letters[i:i + 1];
  foreach (String line in s.rules.lower().reject(" \t\r").lines()) {
    if (!line) continue;
    if (line[0] < 'a' || line[0] > 'z' || line[1] != '=')
      return "Write one rule per line, such as F=F-F++F-F.";
    g.rules[line[0] - 'a'] = line[2:];
  }
  Turtle t = {0, 0, s.heading * rad};
  fig.count = 0;
  String error = interpret(g, fig, t, s.axiom.lower().reject(" "), s.depth, 1);
  if (error) return error;
  if (!fig.count) return "No strokes. Add F or | to draw.";
  fig.left = fig.right = fig.lines[0].from.x;
  fig.bottom = fig.top = fig.lines[0].from.y;
  for (int i = 0; i < fig.count; i++) {
    Stroke line = fig.lines[i];
    fig.left = fmin(fig.left, fmin(line.from.x, line.to.x));
    fig.right = fmax(fig.right, fmax(line.from.x, line.to.x));
    fig.bottom = fmin(fig.bottom, fmin(line.from.y, line.to.y));
    fig.top = fmax(fig.top, fmax(line.from.y, line.to.y));
  }
  return NULL;
}

static cui_color ink(double t) {
  return chrome_color(t, (cui_color){44 + 190 * t * t, 151 + 88 * t, 218 - 115 * t, 255});
}

// Draw only when the rules or window change. Cache the result for pan
// and zoom. Limit total brush work even if a rule retraces a long line.
enum { PIXELS = 1600000 };

static String paint(const Figure &fig, int w, int h, cui_color *pixels) {
  double width = fig.right - fig.left, height = fig.top - fig.bottom;
  double scale = 0.93 / fmax(width / w, height / h);
  double length = 0;
  for (int i = 0; i < fig.count; i++) length += fig.lines[i].size;
  if (length * scale > PIXELS) return "Path too long. Reduce depth.";
  double x = w / 2.0 - scale * (fig.left + fig.right) / 2;
  double y = h / 2.0 + scale * (fig.bottom + fig.top) / 2;
  for (int i = 0; i < w * h; i++) pixels[i] = (cui_color){10, 25, 35, 255};
  for (int i = 0; i < fig.count; i++) {
    Stroke line = fig.lines[i];
    double t = (line.to.y - fig.bottom) / fmax(height, 1e-9);
    cui_color color = ink(t);
    int steps = ceil(line.size * scale);
    double dx = (line.to.x - line.from.x) * scale / steps;
    double dy = (line.to.y - line.from.y) * scale / steps;
    for (int j = 0; j <= steps; j++) {
      int px = x + scale * line.from.x + j * dx;
      int py = y - scale * line.from.y - j * dy;
      int index = py * w + px;
      pixels[index - 1] = pixels[index] = pixels[index + 1] = color;
      pixels[index - w] = pixels[index + w] = color;
    }
  }
  return NULL;
}

int main(void) {
  App app = auto App.open(
    title: "L-systems", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  int index = 0;
  System s = presets[index];
  TextField axiom = TextField.of(s.axiom, 256);
  TextField rules = TextField.of(s.rules, 2048);
  Figure *figure = xcalloc(1, sizeof *figure);
  cui_color *pixels = xcalloc(PIXELS, sizeof *pixels);
  cui_texture image = 0;
  cui_image_view view = {0};
  bool zoom_controls = false;
  String error = NULL;
  int cols = 0, rows = 0;
  Array labels = [];
  for (int i = 0; i < sizeof presets / sizeof presets[0]; i++)
    labels.push(presets[i].name);
  List names = labels.list_free();
  chrome_colors();
  for (int i = 0; i < 100; i++) chrome_palette.colors[i] = ink(i / 99.0);

  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    if (chrome_recolor && !chrome_index)
      for (int i = 0; i < 100; i++) chrome_palette.colors[i] = ink(i / 99.0);
    bool changed = false, restore = false;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        restore = ui.select("preset", names, index, width: 138);
        if (chrome_action(ui, CUI_ICON_HOUSE, "Fit")) view = (cui_image_view){0};
        chrome_panel(ui, "Drawing rules") {
          if (chrome_reset) {
            zoom_controls = false;
            restore = true;
          }
          if (chrome_scrub(ui, "Depth", s.depth, 0, 12, 1, 0)) changed = true;
          if (chrome_scrub(ui, "Turn", s.turn, 0, 180, 1, 0)) changed = true;
          if (chrome_scrub(ui, "Heading", s.heading, -180, 180, 1, 0)) changed = true;
          ui.checkbox("Show zoom controls", zoom_controls);
          if (ui.input("axiom", axiom, prefix: "Axiom", width: fill) & CUI_CHANGED)
            changed = true;
          ui.text("One rule per line");
          if (ui.textarea("rules", rules, height: 84, width: fill) & CUI_CHANGED)
            changed = true;
        }
        chrome_help(ui, "F draws, G moves, +/- turn, and [ ] branch. "
                         "Open Parameters to edit the axiom and replacement rules.");
      }
      if (restore) {
        s = presets[index];
        axiom.set(s.axiom);
        rules.set(s.rules);
        changed = true;
      }
      cui_vec2 screen = ui.viewport_size();
      double w = screen.x, h = fmax(1, screen.y - 2 * chrome_bar_height);
      double scale = fmin(fmax(2, ui.dpi_scale()), sqrt(PIXELS / (w * h)));
      int width = w * scale, height = h * scale;
      bool resized = width != cols || height != rows;
      // Leave the last valid picture in place during incomplete edits.
      if ((changed || ((resized || chrome_recolor) && !error)) && width >= 64 && height >= 64) {
        System drawing = s;
        drawing.axiom = axiom.text();
        drawing.rules = rules.text();
        error = draw(*figure, drawing);
        if (!error) error = paint(*figure, width, height, pixels);
        if (!error) {
          if (resized) {
            if (image) ui.image_destroy(image);
            cols = width;
            rows = height;
            image = ui.image_create(cols, rows, pixels);
          }
          else cui_image_update(ui, image, 0, 0, cols, rows, pixels, 0);
          view = (cui_image_view){0};
        }
      }
      if (error) ui.text(error, size: 12);
      if (image) ui.image_viewer(
        "figure", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: !zoom_controls);
      chrome_footer(ui, chrome_width < 490 ? String.format("Depth %.0f", s.depth) :
                    String.format("Depth %.0f    Turn %.0f    %d lines", s.depth, s.turn, figure.count));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
