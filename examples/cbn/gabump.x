// Find the peak. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/gabump.c
import "x2cui" with App, Ui, Vec2s;
module { "chrome.x" }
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
  double count = 10, crossover = 0.25, mutation = 0.01;
  bool running = true;
  chrome_generations = true;
  chrome_rate(7, 7, 1);
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool step, reset;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_play(ui, running, step, reset);
        chrome_panel(ui, "Fitness peak") {
          if (chrome_reset) {
            p.target = 0.5;
            p.variance = 0.05;
            count = 10;
            crossover = 0.25;
            mutation = 0.01;
            reset = true;
          }
          if (chrome_scrub(ui, "Target", p.target, 0, 1, 0.05, 2)) reset = true;
          if (chrome_scrub(ui, "Variance", p.variance, 0.01, 1, 0.01, 2)) reset = true;
          if (chrome_scrub(ui, "Population", count, 2, LIMIT, 2, 0)) {
            count = 2 * ceil(count / 2);
            reset = true;
          }
          chrome_scrub(ui, "Crossover", crossover, 0, 1, 0.05, 2);
          chrome_scrub(ui, "Mutation", mutation, 0, 1, 0.01, 2);
        }
        chrome_more(ui, running, step, reset, "Dots are candidates. Gold marks the best. Reduce variance to make the peak harder to find.");
      }
      int steps = chrome_steps(ui, running, step);
      if (reset || !p.size) p.reset(count);
      else if (steps) p.step(crossover, mutation);
      ui.column (width: fill, height: fill, pad: 6, gap: 3) {
        ui.textf("Best x %.5f    Target %.2f", coordinate(p.pool[p.best]), p.target);
        ui.textf("Fitness %.5f    Mean %.5f", p.score[p.best], p.average);
        ui.canvas("population", fill, fill, paint, &display, sizeof display);
      }
      chrome_footer(ui, String.format("Generation %d", p.generation));
    }
  }
  return 0;
}
