// Find the peak. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/gabump.c
import "x2cui" with App, Ui, Vec2s;
#include "random.x"
#include <math.h>

enum { LENGTH = 16, LIMIT = 200 };
typedef struct { char gene[LENGTH]; } DNA;
typedef struct {
  DNA pool[LIMIT];
  double score[LIMIT], chance[LIMIT], average;
  int size, generation, best;
  Random rng;
  double target, variance;
} Population;

// The C implementation decodes a binary fraction in [0, 1).
static double coordinate(DNA d) {
  double x = 0;
  for (int i = 0; i < LENGTH; i++) x = 2 * x + d.gene[i];
  return x / (1 << LENGTH);
}

// Try a narrower peak. How often does a small population miss it?
static double bump(double x, double target, double variance) =>
  exp(-(x - target) * (x - target) / variance);

static void Population.evaluate(Population &p) {
  p.best = 0;
  double total = 0;
  for (int i = 0; i < p.size; i++) {
    p.score[i] = bump(coordinate(p.pool[i]), p.target, p.variance);
    total += p.score[i];
    if (p.score[i] > p.score[p.best]) p.best = i;
  }
  p.average = total / p.size;
  for (int i = 0; i < p.size; i++) p.chance[i] = p.score[i] / total;
}

static void Population.reset(Population &p, int size) {
  p.rng = Random.new(0);
  p.size = size + size % 2;
  p.generation = 0;
  for (int i = 0; i < p.size; i++)
    for (int j = 0; j < LENGTH; j++) p.pool[i].gene[j] = p.rng.below(2);
  p.evaluate();
}

// Roulette selection. A parent can be chosen more than once.
static DNA Population.pick(Population &p) {
  double draw = p.rng.double(), sum = 0;
  for (int i = 0; i < p.size; i++) {
    sum += p.chance[i];
    if (draw <= sum) return p.pool[i];
  }
  return p.pool[p.size - 1];
}

static void Population.step(Population &p, double crossover, double mutation) {
  DNA children[LIMIT];
  for (int i = 0; i < p.size; i += 2) {
    DNA a = p.pick(), b = p.pick();
    // Trade the tails, then mutate both children independently.
    if (p.rng.double() < crossover) {
      int cut = 1 + p.rng.below(LENGTH - 1);
      for (int j = cut; j < LENGTH; j++) {
        char held = a.gene[j];
        a.gene[j] = b.gene[j];
        b.gene[j] = held;
      }
    }
    for (int j = 0; j < LENGTH; j++) {
      if (p.rng.double() < mutation) a.gene[j] = p.rng.below(2);
      if (p.rng.double() < mutation) b.gene[j] = p.rng.below(2);
    }
    children[i] = a;
    children[i + 1] = b;
  }
  for (int i = 0; i < p.size; i++) p.pool[i] = children[i];
  p.generation++;
  p.evaluate();
}

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Population *p = *(Population **)data;
  ui.draw_rect(area, (cui_corners){0}, (cui_color){7, 19, 33, 255});
  double w = area.w - 20, h = area.h - 30;
  if (w <= 0 || h <= 0) return;
  static Vec2s curve = Vec2s.of([]);
  curve.clear();
  for (int i = 0; i <= 256; i++) {
    double x = i / 256.0, y = bump(x, p.target, p.variance);
    cui_vec2 point = {area.x + 10 + x * w, area.y + 15 + (1 - y) * h};
    curve.push(point);
    ui.draw_line(point, (cui_vec2){point.x, area.y + area.h},
      w / 256 + 1, (cui_color){13, 56, 75, 255});
  }
  ui.draw_polyline(curve, 2, (cui_color){54, 217, 239, 255}, false);
  for (int i = 0; i < p.size; i++) {
    double x = coordinate(p.pool[i]);
    cui_vec2 pos = {area.x + 10 + x * w, area.y + 15 + (1 - p.score[i]) * h};
    ui.draw_circle(pos, 5, (cui_color){243, 249, 255, 185});
  }
  double best = coordinate(p.pool[p.best]);
  cui_vec2 peak = {area.x + 10 + best * w,
    area.y + 15 + (1 - p.score[p.best]) * h};
  ui.draw_circle(peak, 7, (cui_color){255, 182, 75, 255});
}

int main(void) {
  App app = auto App.open(
    title: "Find the peak", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static Population p = {.target = 0.5, .variance = 0.05};
  Population *display = &p;
  double count = 10, crossover = 0.25, mutation = 0.01, due = 0;
  bool running = true, options = false;
  while (app.frame()) {
    bool step, reset;
    ui.column (width: fill, height: fill, pad_x: 6, gap: 3) {
      ui.row (width: fill, pad_y: 4, gap: 2, align: center, wrap: true) {
        if (ui.button(
          running ? "Pause" : "Play", variant: primary, size: lg, width: 84))
          running = !running;
        step = ui.button("Step", size: lg);
        if (step) running = false;
        reset = ui.button("Reset", size: lg) || !p.size;
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) {
        ui.row (width: fill, gap: 4, wrap: true) {
          if (ui.number(
            "x", p.target, 0, 1, step: 0.05, decimals: 2,
            label: "Target", width: 144)) reset = true;
          if (ui.number(
            "v", p.variance, 0.01, 1, step: 0.01, decimals: 2,
            label: "Variance", width: 144)) reset = true;
          if (ui.number(
            "n", count, 2, LIMIT, label: "Population", step: 2, width: 144))
            reset = true;
          ui.number(
            "cross", crossover, 0, 1, label: "Crossover", width: 144,
            step: 0.05, decimals: 2);
          ui.number(
            "mut", mutation, 0, 1, label: "Mutation", width: 144,
            step: 0.01, decimals: 2);
        }
      }
      if (reset) p.reset(count);
      else if (step || (running && ui.time() >= due))
        p.step(crossover, mutation);
      if (reset || ui.time() >= due) due = ui.time() + 1.0 / 7;

      // CUI copies each label. Reclaim the temporary strings every frame.
      Pool.open();
      defer Pool.close();
      ui.textf("Generation %d     Target %.2f", p.generation, p.target);
      ui.textf("Best x %.5f     Fitness %.5f",
        coordinate(p.pool[p.best]), p.score[p.best]);
      ui.textf("Mean %.5f     Range 0 to 1", p.average);
      ui.canvas("population", fill, fill, paint, &display, sizeof display);
    }
    if (running) ui.request_wakeup(due - ui.time());
  }
  return 0;
}
