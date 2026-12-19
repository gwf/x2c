// Totalistic automata. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/ca.c
import "x2cui" with App, Ui, TextField;
#include <math.h>
#include <string.h>

enum { CAPACITY = 90000, MAX_RULE = 22 }; // 4 states, radius 3.
typedef struct {
  int width, height, rows, radius;
  bool wrap;
  unsigned char cells[CAPACITY];
  int rule[MAX_RULE];
} World;

// Each digit gives the next state for one neighborhood sum.
// Roll the sum across the previous row, adding and removing one cell.
static void World.step(World &w) {
  int width = w.width, radius = w.radius;
  unsigned char *old = w.cells + (w.rows - 1) * width;
  unsigned char *next = old + width;
  int sum = 0;
  for (int x = -radius; x < radius; x++)
    if (w.wrap || x >= 0) sum += old[(x + width) % width];
  for (int x = 0; x < width; x++) {
    if (w.wrap || x + radius < width) sum += old[(x + radius) % width];
    next[x] = w.rule[sum];
    if (w.wrap || x >= radius) sum -= old[(x + width - radius) % width];
  }
  w.rows++;
}

// Repeat the same random stream on reset, in the browser and natively.
static inline unsigned draw(unsigned &seed) {
  seed = 1664525 * seed + 1013904223;
  return (seed >> 1) ^ (seed >> 16);
}

static void World.seed(
  World &w, int width, int height, int radius, int states,
  String digits, bool wrap, bool randomize) {
  w.width = width;
  w.height = height;
  w.radius = radius;
  w.wrap = wrap;
  w.rows = 1;
  for (int i = 0; i < digits.len(); i++) w.rule[i] = digits[i] - '0';
  memset(w.cells, 0, width * height);
  if (randomize) {
    unsigned seed = 73;
    for (int i = 0; i < width; i++)
      if (draw(seed) % 4 == 0) w.cells[i] = 1 + draw(seed) % (states - 1);
  }
  else {
    int center = (width - 2) / 2;
    w.cells[center] = w.cells[center + 1] = 1;
  }
}

static bool valid(String rule, int states, int length) {
  if (rule.len() != length) return false;
  for (int i = 0; i < length; i++)
    if (rule[i] < '0' || rule[i] >= '0' + states) return false;
  return true;
}

// Lambda is the fraction of neighborhoods with nonzero output.
// Count the ways to get each sum by adding one cell at a time.
static String generate(
  unsigned &seed, int states, int radius, double target) {
  int area = 2 * radius + 1, length = (states - 1) * area + 1;
  int count[MAX_RULE] = {1}, total = 1;
  for (int n = 0; n < area; n++) {
    for (int i = length - 1; i >= 0; i--)
      for (int j = 1; j < states && j <= i; j++)
        count[i] += count[i - j];
    total *= states;
  }

  // Preserve uniform neighborhoods. Try two random edits at a time.
  int bits[MAX_RULE];
  double weight[MAX_RULE], lambda = 0;
  for (int i = 0; i < length; i++) {
    weight[i] = count[i] / (double)total;
    bits[i] = draw(seed) % 2;
    if (i % area == 0) bits[i] = i > 0;
    lambda += bits[i] * weight[i];
  }
  for (int stale = 0; stale < 1000;) {
    int a, b;
    do a = draw(seed) % length; while (a % area == 0);
    int u = draw(seed) % 2;
    do b = draw(seed) % length; while (b % area == 0);
    int v = draw(seed) % 2;
    // As in ca.c, estimate both changes even when their indices coincide.
    double next = lambda + (u - bits[a]) * weight[a]
                         + (v - bits[b]) * weight[b];
    if (fabs(next - target) < fabs(lambda - target)) {
      lambda = next;
      bits[a] = u;
      bits[b] = v;
      stale = 0;
    }
    else stale++;
  }

  char rule[MAX_RULE + 1] = {0};
  for (int i = 0; i < length; i++) {
    rule[i] = bits[i] ? '1' + draw(seed) % (states - 1) : '0';
    if (i % area == 0) rule[i] = '0' + i / area;
  }
  return String.new(rule);
}

int main(void) {
  App app = auto App.open(
    title: "Totalistic automata", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static World world;
  static cui_color pixels[CAPACITY];
  cui_color colors[] = {
    {9, 23, 40, 255}, {70, 231, 203, 255},
    {246, 188, 78, 255}, {218, 97, 215, 255}
  };
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, options = false, wrap = true, scatter = false;
  TextField rule = TextField.of("0110", MAX_RULE + 1);
  double states = 2, radius = 1, target = 0.5;
  unsigned seed = 73;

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
      if (options) {
        bool shuffle = false;
        ui.row (width: fill, pad: 4, gap: 4, wrap: true, align: center) {
          if (ui.number("k", states, 2, 4, label: "States", width: 144))
            shuffle = true;
          if (ui.number("r", radius, 1, 3, label: "Radius", width: 144))
            shuffle = true;
          ui.number(
            "l", target, 0, 1, step: 0.05, decimals: 2, label: "Lambda",
            width: 144);
          if (ui.button("Generate") || shuffle) {
            rule.set(generate(seed, states, radius, target));
            reset = true;
          }
        }
        ui.row (width: fill, pad: 4, gap: 6, align: center) {
          ui.text("Rule");
          if (ui.input("rule", rule, width: fill)) reset = true;
        }
        ui.row (width: fill, pad: 4, gap: 6, align: center) {
          if (ui.checkbox("Wrap", wrap)) reset = true;
          if (ui.checkbox("Scatter", scatter)) reset = true;
        }
      }
      bool done = world.rows == world.height;
      if (done && (step || running)) reset = true;
      int length = ((int)states - 1) * (2 * (int)radius + 1) + 1;
      if (!valid(rule.text(), states, length)) {
        ui.text(%"Rule needs $length digits from 0 to $((int)states - 1)");
        reset = step = running = false;
      }
      if (reset) {
        cui_vec2 screen = ui.viewport_size();
        double ratio = screen.x / fmax(1, screen.y - 52);
        int width = sqrt(CAPACITY * fmin(3, fmax(1.0 / 3, ratio)));
        world.seed(width, CAPACITY / width, radius, states,
          rule.text(), wrap, scatter);
        for (int i = 0; i < CAPACITY; i++) pixels[i] = colors[0];
        if (image) ui.image_destroy(image);
        image = 0;
        view = (cui_image_view){0};
      }

      int first = reset ? 0 : world.rows;
      if (!reset && (running || step)) {
        for (int i = 0; i < (step ? 1 : 2) && world.rows < world.height; i++)
          world.step();
        if (world.rows == world.height) running = false;
      }
      if (running) ui.request_redraw();
      int cols = world.width;
      for (int i = first * cols; i < world.rows * cols; i++)
        pixels[i] = colors[world.cells[i]];
      if (!image) image = ui.image_create(cols, world.height, pixels);
      else if (first < world.rows)
        cui_image_update(ui, image, 0, first, cols, world.rows - first,
          pixels + first * cols, 0);
      ui.image_viewer(
        "rows", image, cols, world.height, view, width: fill, height: fill,
        no_toolbar: !options);
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
