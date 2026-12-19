// Search nine peaks. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/gasurf.c
import "x2cui" with App, Ui;
#include "random.x"
#include <math.h>

enum { LENGTH = 32, LIMIT = 200 };
typedef struct { char gene[LENGTH]; } DNA;
typedef struct {
  DNA pool[LIMIT];
  double score[LIMIT], chance[LIMIT], average;
  int size, generation, best;
  Random rng;
  cui_texture map;
} Population;

static double bump(double x, double y, double a, double b) =>
  exp(-(x - a) * (x - a) - (y - b) * (y - b));

// Try lowering the center peak from 1.5 to 0.5.
static double surface(double x, double y) =>
  (bump(x, y, 2, 2) + bump(x, y, -2, 2) + bump(x, y, -2, -2)
   + bump(x, y, 2, -2) + 1.5 * bump(x, y, 0, 0)
   + 0.5 * (bump(x, y, 0, 3) + bump(x, y, 3, 0)
            + bump(x, y, 0, -3) + bump(x, y, -3, 0))) / 1.50158867011978;

// The first half of the chromosome encodes x and the second encodes y.
static double coordinate(DNA d, int start) {
  double x = 0;
  int bits = LENGTH / 2;
  for (int i = 0; i < bits; i++) x = 2 * x + d.gene[start + i];
  return x / (1 << bits) * 8 - 4;
}

static void Population.evaluate(Population &p) {
  p.best = 0;
  double total = 0;
  for (int i = 0; i < p.size; i++) {
    DNA d = p.pool[i];
    p.score[i] = surface(coordinate(d, 0), coordinate(d, LENGTH / 2));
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

// Sample the fixed surface once. Only the candidates move every generation.
static cui_texture landscape(Ui ui) {
  enum { N = 192 };
  static cui_color pixels[N * N];
  for (int j = 0; j < N; j++) {
    for (int i = 0; i < N; i++) {
      double t = surface(8.0 * i / (N - 1) - 4, 4 - 8.0 * j / (N - 1));
      t = fmin(1, t);
      pixels[j * N + i] = (cui_color){
        9 + 244 * t * t, 22 + 202 * sqrt(t), 42 + 164 * sin(3 * t), 255
      };
    }
  }
  return ui.image_create(N, N, pixels);
}

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Population *p = *(Population **)data;
  ui.draw_image(p.map, area, (cui_rect){0, 0, 1, 1}, (cui_corners){0},
    (cui_color){255, 255, 255, 255});
  // Draw the best point last, even when candidates coincide.
  for (int i = 0; i <= p.size; i++) {
    bool best = i == p.size;
    DNA d = p.pool[best ? p.best : i];
    double x = coordinate(d, 0), y = coordinate(d, LENGTH / 2);
    cui_vec2 at = {area.x + (4 + x) * area.w / 8,
      area.y + (4 - y) * area.h / 8};
    ui.draw_circle(at, best ? 8 : 5, (cui_color){7, 19, 31, 200});
    ui.draw_circle(at, best ? 6 : 3, best
      ? (cui_color){255, 97, 101, 255} : (cui_color){240, 250, 255, 255});
  }
}

int main(void) {
  App app = auto App.open(
    title: "Search nine peaks", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static Population p = {0};
  Population *display = &p;
  double count = 10, crossover = 0.75, mutation = 0.01, due = 0;
  bool running = true, options = false;
  p.map = landscape(ui);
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
      DNA best = p.pool[p.best];
      ui.textf("Generation %d     Red marks the best", p.generation);
      ui.textf("x %.4f     y %.4f",
        coordinate(best, 0), coordinate(best, LENGTH / 2));
      ui.textf("Best %.5f     Mean %.5f", p.score[p.best], p.average);
      ui.canvas("population", fill, fill, paint, &display, sizeof display);
    }
    if (running) ui.request_wakeup(due - ui.time());
  }
  ui.image_destroy(p.map);
  return 0;
}
