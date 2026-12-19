// Task assignment. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/gatask.c
import "x2cui" with App, Ui;
#include "random.x"
#include <math.h>

enum { LENGTH = 6, LIMIT = 200 };
typedef struct { int gene[LENGTH]; } DNA;
typedef struct {
  DNA pool[LIMIT];
  double score[LIMIT], chance[LIMIT], average;
  int size, generation, best;
  Random rng;
  double base;
} Population;

// From data/hop1.dat. The book program maximizes this sum.
// Change one entry. Which task attracts a different worker?
static int points[LENGTH][LENGTH] = {
  {10, 5, 4, 6, 5, 1}, {6, 4, 9, 7, 3, 2}, {1, 8, 3, 6, 4, 6},
  {5, 3, 7, 2, 1, 4}, {3, 2, 5, 6, 8, 7}, {7, 6, 4, 1, 3, 2}
};

static int score(DNA d) {
  int total = 0;
  for (int i = 0; i < LENGTH; i++) total += points[i][d.gene[i]];
  return total;
}

static void Population.evaluate(Population &p) {
  p.best = 0;
  p.average = 0;
  double worst = score(p.pool[0]);
  for (int i = 0; i < p.size; i++) {
    p.score[i] = score(p.pool[i]);
    worst = fmin(worst, p.score[i]);
    p.average += p.score[i];
    if (p.score[i] > p.score[p.best]) p.best = i;
  }
  p.average /= p.size;
  double total = 0;
  for (int i = 0; i < p.size; i++) {
    p.chance[i] = pow(p.base, p.score[i] - worst);
    total += p.chance[i];
  }
  for (int i = 0; i < p.size; i++) p.chance[i] /= total;
}

static void DNA.swap(DNA &d, int i, int j) {
  int held = d.gene[i];
  d.gene[i] = d.gene[j];
  d.gene[j] = held;
}

static void Population.reset(Population &p, int size) {
  p.rng = Random.new(0);
  p.size = size + size % 2;
  p.generation = 0;
  // Match the original sequence of 2 * LENGTH shuffles per member.
  for (int i = 0; i < p.size; i++) {
    for (int k = 0; k < 2 * LENGTH; k++) {
      for (int j = 0; j < LENGTH; j++) p.pool[i].gene[j] = j;
      for (int j = 0; j < LENGTH - 1; j++)
        p.pool[i].swap(j, j + p.rng.below(LENGTH - j));
    }
  }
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
    // Swap the same two positions in both children. This lets the
    // first child adopt one assignment without repeating any task.
    if (p.rng.double() < crossover) {
      int j = p.rng.below(LENGTH), k = 0;
      while (a.gene[k] != b.gene[j]) k++;
      a.swap(j, k);
      b.swap(j, k);
    }
    for (int j = 0; j < LENGTH; j++) {
      if (p.rng.double() < mutation) a.swap(j, p.rng.below(LENGTH));
      if (p.rng.double() < mutation) b.swap(j, p.rng.below(LENGTH));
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
  double dx = area.w / LENGTH, dy = area.h / LENGTH;
  if (dy < 3) return;
  DNA best = p.pool[p.best];
  float size = fmin(32, 0.45 * fmin(dx, dy));
  for (int i = 0; i < LENGTH; i++) {
    for (int j = 0; j < LENGTH; j++) {
      int value = points[i][j];
      double t = fmin(1, fmax(0, value / 10.0));
      cui_color color = j == best.gene[i]
        ? (cui_color){255, 198, 90, 255}
        : (cui_color){13, 30 + 83 * t, 50 + 102 * t, 255};
      cui_rect cell = {area.x + j * dx + 1, area.y + i * dy + 1,
        dx - 2, dy - 2};
      ui.draw_rect(cell, (cui_corners){4, 4, 4, 4}, color);
      if (size < 8) continue;
      String text = %"$value";
      cui_text_metrics m = ui.measure_text(mono, size, text, -1);
      cui_vec2 at = {cell.x + (cell.w - m.width) / 2,
        cell.y + (cell.h - m.height) / 2};
      ui.draw_text(mono, size, at, j == best.gene[i]
        ? (cui_color){24, 32, 46, 255} : (cui_color){245, 250, 255, 255},
        text, -1);
    }
  }
}

int main(void) {
  App app = auto App.open(
    title: "Task assignment", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static Population p = {.base = 2};
  Population *display = &p;
  double count = 10, crossover = 0.75, mutation = 0.01, due = 0;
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
            "base", p.base, 1, 3, label: "Selection base", width: 144,
            step: 0.1, decimals: 1)) reset = true;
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
      ui.textf("Generation %d     Maximize points", p.generation);
      ui.textf("Best %.0f     Mean %.2f", p.score[p.best], p.average);
      ui.text("Gold marks one task per worker.");
      ui.canvas("population", fill, fill, paint, &display, sizeof display);
    }
    if (running) ui.request_wakeup(due - ui.time());
  }
  return 0;
}
