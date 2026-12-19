// Evolve strategies. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/gaipd.c
import "x2cui" with App, Ui;
#include "random.x"
#include <math.h>

enum { LENGTH = 21, LIMIT = 100 };
typedef struct { char gene[LENGTH]; } DNA;
typedef struct {
  DNA pool[LIMIT];
  double score[LIMIT], chance[LIMIT], average;
  int size, generation, best;
  Random rng;
  int length;
  double memory, rounds, noise;
} Population;

// Cooperate (0) or defect (1). Each gene specifies the move after one
// particular history. Read from each player's own perspective.
static int next_gene(int me, int them, int older, bool two) {
  int last = 2 * me + them;
  return two ? 5 + 4 * last + older : 1 + last;
}

static void Population.bout(Population &p, int i, int j) {
  static int payoff[2][2] = {{4, 0}, {5, 1}};
  int a = 0, b = 0, olderA = 0, olderB = 0;
  for (int k = 0; k < (int)p.rounds; k++) {
    int x = p.pool[i].gene[a], y = p.pool[j].gene[b];
    if (p.rng.double() < p.noise) x = p.rng.below(2);
    if (p.rng.double() < p.noise) y = p.rng.below(2);
    p.score[i] += payoff[x][y];
    p.score[j] += payoff[y][x];

    bool two = k > 0 && p.memory == 2;
    a = next_gene(x, y, olderA, two);
    b = next_gene(y, x, olderB, two);
    olderA = 2 * x + y;
    olderB = 2 * y + x;
  }
}

static void Population.evaluate(Population &p) {
  p.best = 0;
  double total = 0;
  int played[LIMIT] = {0};
  for (int i = 0; i < p.size; i++) p.score[i] = 0;
  for (int i = 0; i < p.size; i++) {
    for (int bout = 0; bout < 50; bout++) {
      int j = p.rng.below(p.size);
      p.bout(i, j);
      played[i] += (int)p.rounds;
      played[j] += (int)p.rounds;
    }
  }
  for (int i = 0; i < p.size; i++) {
    p.score[i] /= played[i];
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
  p.length = p.memory == 2 ? 21 : 5;
  for (int i = 0; i < p.size; i++)
    for (int j = 0; j < p.length; j++) p.pool[i].gene[j] = p.rng.below(2);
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
      int cut = 1 + p.rng.below(p.length - 1);
      for (int j = cut; j < p.length; j++) {
        char held = a.gene[j];
        a.gene[j] = b.gene[j];
        b.gene[j] = held;
      }
    }
    for (int j = 0; j < p.length; j++) {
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
  double dx = area.w / p.length, dy = area.h / p.size;
  for (int i = 0; i < p.size; i++) {
    for (int j = 0; j < p.length; j++) {
      cui_color color = p.pool[i].gene[j]
        ? (cui_color){255, 140, 77, 255} : (cui_color){34, 201, 227, 255};
      ui.draw_rect((cui_rect){area.x + j * dx, area.y + i * dy,
        dx - 1, dy > 4 ? dy - 1 : dy + 0.5}, (cui_corners){0}, color);
    }
  }
}

int main(void) {
  App app = auto App.open(
    title: "Evolve strategies", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static Population p = {.memory = 1, .rounds = 20};
  Population *display = &p;
  double count = 100, crossover = 0.25, mutation = 0.001, due = 0;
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
            "history", p.memory, 1, 2, label: "Memory", width: 144))
            reset = true;
          if (ui.number(
            "rounds", p.rounds, 1, 20, label: "Rounds", width: 144))
            reset = true;
          if (ui.number(
            "noise", p.noise, 0, 1, label: "Noise", width: 144,
            step: 0.01, decimals: 2)) reset = true;
          if (ui.number(
            "n", count, 2, LIMIT, label: "Population", step: 2, width: 144))
            reset = true;
          ui.number(
            "cross", crossover, 0, 1, label: "Crossover", width: 144,
            step: 0.05, decimals: 2);
          ui.number(
            "mut", mutation, 0, 1, label: "Mutation", width: 144,
            step: 0.001, decimals: 3);
        }
      }
      if (reset) p.reset(count);
      else if (step || (running && ui.time() >= due))
        p.step(crossover, mutation);
      if (reset || ui.time() >= due) due = ui.time() + 1.0 / 5;

      // CUI copies each label. Reclaim the temporary strings every frame.
      Pool.open();
      defer Pool.close();
      char best[LENGTH + 1] = {0};
      for (int i = 0; i < p.length; i++)
        best[i] = 'C' + p.pool[p.best].gene[i];
      ui.textf("Gen %d    Best %.3f    Mean %.3f",
        p.generation, p.score[p.best], p.average);
      ui.text(%"Best $(String.new(best))", font: mono);
      ui.text("Blue C = cooperate, orange D = defect", size: 12);
      ui.text(p.length == 5 ? "Rows show opening move, then CC, CD, DC, DD"
        : "Rows show opening move and two rounds of replies", size: 12);
      ui.canvas("population", fill, fill, paint, &display, sizeof display);
    }
    if (running) ui.request_wakeup(due - ui.time());
  }
  return 0;
}
