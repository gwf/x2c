// Evolve strategies. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/gaipd.c
import "x2cui" with App, Ui;
module { "chrome.x" }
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
  double count = 100, crossover = 0.25, mutation = 0.001;
  bool running = true;
  chrome_generations = true;
  chrome_rate(5, 5, 1);
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool step, reset;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_play(ui, running, step, reset);
        chrome_panel(ui, "Strategies") {
          if (chrome_reset) {
            p.memory = 1;
            p.rounds = 20;
            p.noise = 0;
            count = 100;
            crossover = 0.25;
            mutation = 0.001;
            reset = true;
          }
          if (chrome_scrub(ui, "Memory", p.memory, 1, 2, 1, 0)) reset = true;
          if (chrome_scrub(ui, "Rounds", p.rounds, 1, 20, 1, 0)) reset = true;
          if (chrome_scrub(ui, "Noise", p.noise, 0, 1, 0.01, 2)) reset = true;
          if (chrome_scrub(ui, "Population", count, 2, LIMIT, 2, 0)) {
            count = 2 * ceil(count / 2);
            reset = true;
          }
          chrome_scrub(ui, "Crossover", crossover, 0, 1, 0.05, 2);
          chrome_scrub(ui, "Mutation", mutation, 0, 1, 0.001, 3);
        }
        chrome_more(ui, running, step, reset, "Each row is a strategy. Blue C cooperates and orange D defects. Try two rounds of memory.");
      }
      int steps = chrome_steps(ui, running, step);
      if (reset || !p.size) p.reset(count);
      else if (steps) p.step(crossover, mutation);
      ui.column (width: fill, height: fill, pad: 6, gap: 3) {
        char best[LENGTH + 1] = {0};
        for (int i = 0; i < p.length; i++) best[i] = 'C' + p.pool[p.best].gene[i];
        ui.textf("Best %.3f    Mean %.3f", p.score[p.best], p.average);
        ui.text(%"Best $(String.new(best))", font: mono);
        ui.text(p.length == 5 ? "Opening move, then CC, CD, DC, DD"
          : "Opening move, then two rounds of replies", size: 12);
        ui.canvas("population", fill, fill, paint, &display, sizeof display);
      }
      chrome_footer(ui, String.format("Generation %d", p.generation));
    }
  }
  return 0;
}
